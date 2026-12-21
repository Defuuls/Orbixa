import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:collection';

import 'http_coordinator.dart';

/// DNS lookup function used by SSRF validation and DNS pinning.
typedef HostLookup = Future<List<InternetAddress>> Function(String host);

/// Built-in DNS-over-HTTPS providers. Endpoint IPs are hardcoded so the first
/// query does not leak to plaintext system DNS.
enum EncryptedDnsProvider {
  cloudflare,
  quad9,
  google;

  String get id => name;

  String get label => switch (this) {
    EncryptedDnsProvider.cloudflare => 'Cloudflare (1.1.1.1)',
    EncryptedDnsProvider.quad9 => 'Quad9 (9.9.9.9)',
    EncryptedDnsProvider.google => 'Google (8.8.8.8)',
  };

  /// Public IPv4 anycast address used for the DoH HTTPS endpoint.
  String get endpointIp => switch (this) {
    EncryptedDnsProvider.cloudflare => '1.1.1.1',
    EncryptedDnsProvider.quad9 => '9.9.9.9',
    EncryptedDnsProvider.google => '8.8.8.8',
  };

  /// TLS server name for certificate verification / SNI.
  String get tlsHost => switch (this) {
    EncryptedDnsProvider.cloudflare => 'cloudflare-dns.com',
    EncryptedDnsProvider.quad9 => 'dns.quad9.net',
    EncryptedDnsProvider.google => 'dns.google',
  };

  static EncryptedDnsProvider? tryParse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    for (final value in EncryptedDnsProvider.values) {
      if (value.id == raw || value.name == raw) return value;
    }
    return null;
  }
}

class _CachedLookup {
  const _CachedLookup({required this.addresses, required this.expiresAt});

  final List<InternetAddress> addresses;
  final DateTime expiresAt;
}

/// Resolves hostnames over DNS-over-HTTPS (JSON API), with optional fallback
/// to the OS resolver. Results feed the existing SSRF IP checks and DNS pin
/// pool — encrypted DNS replaces plaintext lookup only, not pinning.
class EncryptedDnsResolver {
  EncryptedDnsResolver({
    this.enabled = true,
    this.provider = EncryptedDnsProvider.cloudflare,
    this.fallbackToSystem = true,
    this.maxCacheEntries = 256,
    DateTime Function()? clock,
    HostLookup? systemLookup,
    Future<String> Function(
      EncryptedDnsProvider provider,
      String host,
      int type,
    )?
    dohFetch,
  }) : _clock = clock ?? DateTime.now,
       _systemLookup = systemLookup ?? InternetAddress.lookup,
       _dohFetch = dohFetch;

  /// Process-wide resolver used by HTTP, downloads, and video preflight.
  static final EncryptedDnsResolver shared = EncryptedDnsResolver();

  bool enabled;
  EncryptedDnsProvider provider;
  bool fallbackToSystem;
  final int maxCacheEntries;
  final DateTime Function() _clock;
  final HostLookup _systemLookup;
  final Future<String> Function(
    EncryptedDnsProvider provider,
    String host,
    int type,
  )?
  _dohFetch;

  final LinkedHashMap<String, _CachedLookup> _cache =
      LinkedHashMap<String, _CachedLookup>();

  void configure({
    bool? enabled,
    EncryptedDnsProvider? provider,
    bool? fallbackToSystem,
  }) {
    var changed = false;
    if (enabled != null && enabled != this.enabled) {
      this.enabled = enabled;
      changed = true;
    }
    if (provider != null && provider != this.provider) {
      this.provider = provider;
      changed = true;
    }
    if (fallbackToSystem != null && fallbackToSystem != this.fallbackToSystem) {
      this.fallbackToSystem = fallbackToSystem;
      changed = true;
    }
    if (changed) {
      clearCache();
    }
  }

  void clearCache() => _cache.clear();

  int get cacheLength => _cache.length;

  /// Resolves [host] to public-facing addresses. IP literals are returned as-is
  /// (callers still run SSRF validation). When DoH is disabled, uses the OS
  /// resolver. On DoH failure with [fallbackToSystem], falls back to OS DNS.
  Future<List<InternetAddress>> lookup(String host) async {
    final normalized = host.trim().toLowerCase();
    if (normalized.isEmpty) {
      throw const SocketException('DNS host must not be empty.');
    }

    final literal = InternetAddress.tryParse(normalized);
    if (literal != null) {
      return <InternetAddress>[literal];
    }

    if (!enabled) {
      return _systemLookup(normalized);
    }

    final cacheKey = '${provider.id}|$normalized';
    final cached = _cache[cacheKey];
    if (cached != null && !_clock().isAfter(cached.expiresAt)) {
      _cache.remove(cacheKey);
      _cache[cacheKey] = cached;
      return List<InternetAddress>.from(cached.addresses);
    }

    try {
      final resolved = await _lookupDoh(normalized);
      if (resolved.addresses.isEmpty) {
        throw SocketException('DoH returned no addresses for "$normalized".');
      }
      _putCache(cacheKey, resolved);
      return List<InternetAddress>.from(resolved.addresses);
    } catch (_) {
      if (!fallbackToSystem) rethrow;
      return _systemLookup(normalized);
    }
  }

  Future<_CachedLookup> _lookupDoh(String host) async {
    final aBody = await _fetchJson(provider, host, 1);
    final aaaaBody = await _fetchJson(provider, host, 28);
    final addresses = <InternetAddress>[
      ..._parseAnswers(aBody, type: 1),
      ..._parseAnswers(aaaaBody, type: 28),
    ];
    final ttls = <int>[?_minTtl(aBody), ?_minTtl(aaaaBody)];
    final ttlSeconds = ttls.isEmpty ? 60 : ttls.reduce((a, b) => a < b ? a : b);
    final boundedTtl = ttlSeconds.clamp(30, 300);
    return _CachedLookup(
      addresses: addresses,
      expiresAt: _clock().add(Duration(seconds: boundedTtl)),
    );
  }

  Future<String> _fetchJson(
    EncryptedDnsProvider provider,
    String host,
    int type,
  ) async {
    final fetch = _dohFetch;
    if (fetch != null) {
      return fetch(provider, host, type);
    }
    return _httpGetDnsJson(provider, host, type);
  }

  /// Direct HTTPS GET to the provider's IP with SNI for the DoH hostname.
  static Future<String> _httpGetDnsJson(
    EncryptedDnsProvider provider,
    String host,
    int type,
  ) async {
    final endpoint = InternetAddress(provider.endpointIp);
    final query = Uri.https(provider.endpointIp, '/dns-query', {
      'name': host,
      'type': '$type',
    });

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..idleTimeout = const Duration(seconds: 15);
    client.userAgent = kOrbixaUserAgent;
    client.connectionFactory = (uri, proxyHost, proxyPort) async {
      final socket = await Socket.connect(
        endpoint,
        443,
        timeout: const Duration(seconds: 6),
      );
      return ConnectionTask.fromSocket(
        SecureSocket.secure(socket, host: provider.tlsHost),
        () => socket.destroy(),
      );
    };

    try {
      final request = await client.getUrl(query);
      request.headers.set(HttpHeaders.hostHeader, provider.tlsHost);
      request.headers.set(HttpHeaders.acceptHeader, 'application/dns-json');
      final response = await request.close().timeout(
        const Duration(seconds: 10),
      );
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != 200) {
        throw SocketException(
          'DoH ${provider.id} returned HTTP ${response.statusCode}.',
        );
      }
      if (body.length > 64 * 1024) {
        throw const SocketException('DoH response too large.');
      }
      return body;
    } finally {
      client.close(force: true);
    }
  }

  static List<InternetAddress> _parseAnswers(String body, {required int type}) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) return const <InternetAddress>[];
    final status = decoded['Status'];
    if (status is! int || status != 0) return const <InternetAddress>[];
    final answer = decoded['Answer'];
    if (answer is! List) return const <InternetAddress>[];

    final out = <InternetAddress>[];
    for (final raw in answer) {
      if (raw is! Map) continue;
      final answerType = raw['type'];
      if (answerType != type) continue;
      final data = raw['data']?.toString();
      if (data == null || data.isEmpty) continue;
      final parsed = InternetAddress.tryParse(data);
      if (parsed != null) {
        out.add(parsed);
      }
    }
    return out;
  }

  static int? _minTtl(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) return null;
    final answer = decoded['Answer'];
    if (answer is! List || answer.isEmpty) return null;
    int? min;
    for (final raw in answer) {
      if (raw is! Map) continue;
      final ttl = raw['TTL'];
      if (ttl is int && ttl > 0) {
        min = min == null ? ttl : (ttl < min ? ttl : min);
      }
    }
    return min;
  }

  void _putCache(String key, _CachedLookup entry) {
    _cache.remove(key);
    _cache[key] = entry;
    while (_cache.length > maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
  }
}
