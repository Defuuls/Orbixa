import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'encrypted_dns.dart';

/// Shared User-Agent header sent by Orbixa HTTP and download clients.
const String kOrbixaUserAgent = 'Orbixa/20.5 (Read-Only Imageboard Browser)';

/// Cached HTTP GET response retained for `If-Modified-Since` / `ETag`
/// conditional revalidation (`304 Not Modified`).
class ConditionalCacheEntry {
  const ConditionalCacheEntry({
    required this.bytes,
    required this.headers,
    this.lastModified,
    this.etag,
    this.finalUrl,
  });

  final Uint8List bytes;
  final Map<String, String> headers;
  final String? lastModified;
  final String? etag;
  final String? finalUrl;
}

/// Pooled DNS-pinned Dio instance cached per `(scheme, host, port)` for a
/// bounded TTL so repeated requests reuse TCP/TLS connections while preserving
/// DNS-rebinding protection.
class PinnedHostClient {
  const PinnedHostClient({
    required this.dio,
    required this.pinnedAddresses,
    required this.expiresAt,
  });

  final Dio dio;
  final List<InternetAddress> pinnedAddresses;
  final DateTime expiresAt;
}

typedef _Waiting = ({Completer<void> turn, Duration interval});

/// Requests to one host that wait for their turn.
class _WaitingLine {
  final Queue<_Waiting> foreground = Queue<_Waiting>();
  final Queue<_Waiting> background = Queue<_Waiting>();
  bool isMoving = false;

  bool get isNotEmpty => foreground.isNotEmpty || background.isNotEmpty;

  _Waiting takeFirst() =>
      (foreground.isNotEmpty ? foreground : background).removeFirst();
}

/// Process-wide (or test-isolated) networking coordinator shared across
/// [AppPluginHttpClient] instances.
///
/// Centralizes:
/// 1. Per-host API rate limiting (default 1 req/s for 4chan API hosts,
///    250 ms for other hosts, honoring HTTP `Retry-After` headers).
/// 2. Bounded LRU `If-Modified-Since` / `ETag` response cache for transparent
///    `304 Not Modified` handling.
/// 3. 60-second TTL DNS-pinned [Dio] connection pool per `(scheme, host, port)`
///    with graceful eviction on expiry or socket error.
class OrbixaHttpCoordinator {
  OrbixaHttpCoordinator({
    DateTime Function()? clock,
    Future<void> Function(Duration)? delay,
    EncryptedDnsResolver? dnsResolver,
    this.defaultApiInterval = const Duration(milliseconds: 250),
    this.dnsPoolTtl = const Duration(seconds: 60),
    this.maxConditionalCacheEntries = 128,
    this.maxConditionalCacheEntryBytes = 2 * 1024 * 1024,
    this.maxPooledHosts = 32,
    Map<String, Duration>? hostIntervals,
  }) : _clock = clock ?? DateTime.now,
       _delay = delay ?? Future<void>.delayed,
       dnsResolver = dnsResolver ?? EncryptedDnsResolver.shared,
       _hostIntervals = <String, Duration>{
         // 4chan API guidelines: <= 1 request per second.
         'a.4cdn.org': fourChanApiMinInterval,
         'boards.4chan.org': fourChanApiMinInterval,
         '4chan.org': fourChanApiMinInterval,
         // Static media CDNs should not be throttled at 1 req/s.
         'i.4cdn.org': Duration.zero,
         'is2.4chan.org': Duration.zero,
         's.4cdn.org': Duration.zero,
         ...?hostIntervals,
       };

  /// 4chan API hosts stay at one request per second, including catalog prefetch.
  static const Duration fourChanApiMinInterval = Duration(seconds: 1);

  /// True for 4chan JSON API hosts that catalog prefetch must not burst.
  static bool isFourChanApiHost(String host) {
    switch (host.toLowerCase()) {
      case 'a.4cdn.org':
      case 'boards.4chan.org':
      case '4chan.org':
        return true;
      default:
        return false;
    }
  }

  /// Default shared coordinator used by all production [AppPluginHttpClient]
  /// instances so per-call clients still share rate limits, 304 cache, and
  /// keep-alive connection pools.
  static final OrbixaHttpCoordinator shared = OrbixaHttpCoordinator();

  final DateTime Function() _clock;
  final Future<void> Function(Duration) _delay;
  final Duration defaultApiInterval;
  final Duration dnsPoolTtl;
  final int maxConditionalCacheEntries;
  final int maxConditionalCacheEntryBytes;
  final int maxPooledHosts;
  final Map<String, Duration> _hostIntervals;

  /// Encrypted (DoH) or system DNS resolver used before IP pinning.
  EncryptedDnsResolver dnsResolver;

  /// Resolves [host] through [dnsResolver] for SSRF validation + pinning.
  Future<List<InternetAddress>> resolveHost(String host) =>
      dnsResolver.lookup(host);

  final Map<String, DateTime> _nextSlotByHost = <String, DateTime>{};
  final Map<String, _WaitingLine> _waitingByHost = <String, _WaitingLine>{};
  final LinkedHashMap<String, ConditionalCacheEntry> _conditionalCache =
      LinkedHashMap<String, ConditionalCacheEntry>();
  final LinkedHashMap<String, PinnedHostClient> _pinnedPool =
      LinkedHashMap<String, PinnedHostClient>();

  // --- Rate Limiting (A3) ---

  /// Configures the minimum spacing between API requests for [host].
  void setHostMinInterval(String host, Duration interval) {
    _hostIntervals[host.toLowerCase()] = interval;
  }

  /// Returns the effective minimum interval for [host].
  Duration minIntervalForHost(String host) {
    final normalized = host.toLowerCase();
    final exact = _hostIntervals[normalized];
    if (exact != null) return exact;
    return defaultApiInterval;
  }

  /// Waits until a request to [host] may be sent, one at a time and at least
  /// its minimum interval apart.
  ///
  /// Requests that a reader waits for go before [background] ones, such as
  /// the boards of the Home feed, also when those asked first.
  Future<void> acquireRateLimitSlot(
    String host, {
    Duration? minInterval,
    bool background = false,
  }) async {
    final normalized = host.toLowerCase();
    final interval = minInterval ?? minIntervalForHost(normalized);

    if (interval <= Duration.zero) {
      // Still respect any active Retry-After backoff window even on CDNs.
      final now = _clock();
      final earliest = _nextSlotByHost[normalized];
      if (earliest != null && earliest.isAfter(now)) {
        await _delay(earliest.difference(now));
      }
      return;
    }

    final line = _waitingByHost.putIfAbsent(normalized, _WaitingLine.new);
    final turn = Completer<void>();
    (background ? line.background : line.foreground).add((
      turn: turn,
      interval: interval,
    ));
    if (!line.isMoving) unawaited(_serveLine(normalized, line));
    await turn.future;
  }

  /// Lets the requests in [line] go, each when its time has come. Who goes is
  /// decided then, not when the wait starts.
  Future<void> _serveLine(String host, _WaitingLine line) async {
    line.isMoving = true;
    try {
      while (line.isNotEmpty) {
        var now = _clock();
        var due = _nextSlotByHost[host];
        // A Retry-After that comes in during the wait moves the slot again.
        while (due != null && due.isAfter(now)) {
          final waitedFor = due;
          await _delay(waitedFor.difference(now));
          now = _clock();
          due = _nextSlotByHost[host];
          if (due == null || !due.isAfter(waitedFor)) break;
        }
        final next = line.takeFirst();
        final start = due == null || due.isBefore(now) ? now : due;
        _nextSlotByHost[host] = start.add(next.interval);
        next.turn.complete();
      }
    } finally {
      line.isMoving = false;
      if (line.isNotEmpty) {
        unawaited(_serveLine(host, line));
      } else {
        _waitingByHost.remove(host);
      }
    }
  }

  /// Pushes [host]'s next allowed request slot forward based on a server
  /// `Retry-After` header (seconds or HTTP-date, clamped to 60 s).
  void recordRetryAfter(String host, String? retryAfterHeader) {
    if (retryAfterHeader == null || retryAfterHeader.trim().isEmpty) return;
    final duration = parseRetryAfter(retryAfterHeader, now: _clock());
    if (duration == null || duration <= Duration.zero) return;
    final clamped = duration > const Duration(seconds: 60)
        ? const Duration(seconds: 60)
        : duration;
    final normalized = host.toLowerCase();
    final candidate = _clock().add(clamped);
    final existing = _nextSlotByHost[normalized];
    if (existing == null || candidate.isAfter(existing)) {
      _nextSlotByHost[normalized] = candidate;
    }
  }

  /// Parses an HTTP `Retry-After` header value (integer seconds or HTTP-date).
  static Duration? parseRetryAfter(String raw, {DateTime? now}) {
    final trimmed = raw.trim();
    final seconds = int.tryParse(trimmed);
    if (seconds != null) {
      return seconds > 0 ? Duration(seconds: seconds) : Duration.zero;
    }
    try {
      final date = HttpDate.parse(trimmed);
      final diff = date.difference(now ?? DateTime.now().toUtc());
      return diff.isNegative ? Duration.zero : diff;
    } catch (_) {
      return null;
    }
  }

  // --- Conditional GET / 304 Cache (A3) ---

  ConditionalCacheEntry? getConditionalEntry(String url) {
    final entry = _conditionalCache.remove(url);
    if (entry != null) {
      // Touch for LRU ordering.
      _conditionalCache[url] = entry;
    }
    return entry;
  }

  void putConditionalEntry(String url, ConditionalCacheEntry entry) {
    if (maxConditionalCacheEntries <= 0) return;
    if (entry.bytes.length > maxConditionalCacheEntryBytes) return;
    if ((entry.lastModified == null || entry.lastModified!.isEmpty) &&
        (entry.etag == null || entry.etag!.isEmpty)) {
      return;
    }
    _conditionalCache.remove(url);
    _conditionalCache[url] = entry;
    while (_conditionalCache.length > maxConditionalCacheEntries) {
      _conditionalCache.remove(_conditionalCache.keys.first);
    }
  }

  int get conditionalCacheLength => _conditionalCache.length;

  // --- Pinned-DNS Connection Pool (P3) ---

  static String poolKeyForUri(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    final port = uri.hasPort ? uri.port : (scheme == 'https' ? 443 : 80);
    return '$scheme://$host:$port';
  }

  /// Returns an unexpired pooled pinned-DNS client for [uri], or `null` if
  /// missing/expired (closing and evicting any expired entry).
  PinnedHostClient? getPinnedClient(Uri uri) {
    final key = poolKeyForUri(uri);
    final entry = _pinnedPool.remove(key);
    if (entry == null) return null;
    if (_clock().isAfter(entry.expiresAt)) {
      entry.dio.close(force: false);
      return null;
    }
    // Refresh LRU position.
    _pinnedPool[key] = entry;
    return entry;
  }

  /// Stores a newly DNS-validated pinned [Dio] client for [uri] for [dnsPoolTtl].
  void putPinnedClient(
    Uri uri, {
    required Dio dio,
    required List<InternetAddress> pinnedAddresses,
  }) {
    final key = poolKeyForUri(uri);
    final previous = _pinnedPool.remove(key);
    if (previous != null && !identical(previous.dio, dio)) {
      previous.dio.close(force: false);
    }
    _pinnedPool[key] = PinnedHostClient(
      dio: dio,
      pinnedAddresses: List<InternetAddress>.unmodifiable(pinnedAddresses),
      expiresAt: _clock().add(dnsPoolTtl),
    );
    while (_pinnedPool.length > maxPooledHosts) {
      final oldestKey = _pinnedPool.keys.first;
      final evicted = _pinnedPool.remove(oldestKey);
      evicted?.dio.close(force: false);
    }
  }

  /// Evicts and gracefully closes the pooled client for [uri] (for example,
  /// after a socket/TLS error so the next request re-resolves DNS).
  void evictPinnedClient(Uri uri) {
    final key = poolKeyForUri(uri);
    final evicted = _pinnedPool.remove(key);
    evicted?.dio.close(force: false);
  }

  int get pinnedPoolLength => _pinnedPool.length;

  /// Clears all pooled clients, caches, and rate-limit timestamps.
  void clear() {
    for (final entry in _pinnedPool.values) {
      entry.dio.close(force: false);
    }
    _pinnedPool.clear();
    _conditionalCache.clear();
    _nextSlotByHost.clear();
    dnsResolver.clearCache();
  }
}
