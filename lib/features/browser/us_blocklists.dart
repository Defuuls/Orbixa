import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import '../../core/networking/http_coordinator.dart';

/// One US-focused blocklist. Seeds stay active offline. The updater replaces
/// them with the downloaded copy when a fetch succeeds.
class UsBlocklistSource {
  const UsBlocklistSource({
    required this.id,
    required this.name,
    required this.url,
    required this.seedDomains,
  });

  final String id;
  final String name;
  final String url;
  final Set<String> seedDomains;

  Uri get uri => Uri.parse(url);
}

/// The lists Orbixa uses for the United States: the English ad list, the
/// matching privacy list, and three hosts files that are common in the US.
class UsBlocklistCatalog {
  static const sources = <UsBlocklistSource>[
    UsBlocklistSource(
      id: 'easylist',
      name: 'EasyList',
      url: 'https://easylist-downloads.adblockplus.org/easylist.txt',
      seedDomains: {
        'doubleclick.net',
        'googlesyndication.com',
        'googleadservices.com',
        'adservice.google.com',
        'googletagservices.com',
        'adnxs.com',
        'adsrvr.org',
        'criteo.com',
        'criteo.net',
        'outbrain.com',
        'taboola.com',
        'amazon-adsystem.com',
        'popads.net',
        'popcash.net',
        'propellerads.com',
        'juicyads.com',
        'exoclick.com',
        'trafficjunky.com',
        'trafficstars.com',
        'adsterra.com',
        'a-ads.com',
        'coinhive.com',
        'coin-hive.com',
        'mediavine.com',
        'adthrive.com',
        'revcontent.com',
        'mgid.com',
        'zemanta.com',
        'adroll.com',
        'disqusads.com',
      },
    ),
    UsBlocklistSource(
      id: 'easyprivacy',
      name: 'EasyPrivacy',
      url: 'https://easylist-downloads.adblockplus.org/easyprivacy.txt',
      seedDomains: {
        'google-analytics.com',
        'googletagmanager.com',
        'connect.facebook.net',
        'analytics.twitter.com',
        'ads-twitter.com',
        'hotjar.com',
        'mixpanel.com',
        'segment.io',
        'segment.com',
        'amplitude.com',
        'scorecardresearch.com',
        'quantserve.com',
        'moatads.com',
        'adsafeprotected.com',
        'doubleverify.com',
        'iasds01.com',
        'omtrdc.net',
        '2o7.net',
        'demdex.net',
      },
    ),
    UsBlocklistSource(
      id: 'peter-lowe',
      name: 'Peter Lowe',
      url:
          'https://pgl.yoyo.org/adservers/serverlist.php?hostformat=hosts&showintro=0&mimetype=plaintext',
      seedDomains: {
        'pubmatic.com',
        'rubiconproject.com',
        'openx.net',
        'casalemedia.com',
        'advertising.com',
        'bidswitch.net',
        'sharethrough.com',
        'triplelift.com',
        'indexexchange.com',
        'smartadserver.com',
        'adform.net',
        'yieldmo.com',
        'gumgum.com',
        'teads.tv',
        'spotxchange.com',
        '33across.com',
        'sonobi.com',
        'sovrn.com',
        'lijit.com',
        'rhythmone.com',
      },
    ),
    UsBlocklistSource(
      id: 'adguard-dns',
      name: 'AdGuard DNS',
      url:
          'https://adguardteam.github.io/HostlistsRegistry/assets/filter_1.txt',
      seedDomains: {
        'unityads.unity3d.com',
        'applovin.com',
        'vungle.com',
        'ironsrc.com',
        'chartboost.com',
        'inmobi.com',
        'tapjoy.com',
        'adjust.com',
        'appsflyer.com',
        'branch.io',
        'kochava.com',
        'addthis.com',
        'sharethis.com',
      },
    ),
    UsBlocklistSource(
      id: 'dan-pollock',
      name: 'Dan Pollock',
      url: 'https://someonewhocares.org/hosts/zero/hosts',
      seedDomains: {
        'krxd.net',
        'bluekai.com',
        'rlcdn.com',
        'agkn.com',
        'exelator.com',
        'eyeota.net',
        'lotame.com',
      },
    ),
  ];

  static const allowedHosts = <String>{
    'easylist-downloads.adblockplus.org',
    'pgl.yoyo.org',
    'adguardteam.github.io',
    'someonewhocares.org',
  };

  static Set<String> get seedDomains => {
    for (final source in sources) ...source.seedDomains,
  };

  static String get summary => sources.map((source) => source.name).join(', ');
}

class ParsedBlocklist {
  const ParsedBlocklist(this.blocked);

  final Set<String> blocked;
}

/// Reads hosts lines, plain domains, and `||domain^` network rules.
ParsedBlocklist parseBlocklist(String body) {
  final blocked = <String>{};
  final allowed = <String>{};
  for (final rawLine in const LineSplitter().convert(body)) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('!') || line.startsWith('[')) continue;
    if (line.contains('##') || line.contains('#@#') || line.contains('#?#')) {
      continue;
    }
    final withoutComment = line.split('#').first.trim();
    if (withoutComment.isEmpty) continue;

    if (withoutComment.startsWith('@@')) {
      final domain = _abpDomain(withoutComment.substring(2));
      if (domain != null) allowed.add(domain);
      continue;
    }

    final abp = _abpDomain(withoutComment);
    if (abp != null) {
      blocked.add(abp);
      continue;
    }

    final hostLine = _hostsDomain(withoutComment);
    if (hostLine != null) {
      blocked.add(hostLine);
      continue;
    }

    final plain = _usableDomain(withoutComment.split(r'$').first.trim());
    if (plain != null && !plain.contains(' ') && !plain.contains('/')) {
      blocked.add(plain);
    }
  }
  blocked.removeAll(allowed);
  return ParsedBlocklist(blocked);
}

String? _abpDomain(String line) {
  if (!line.startsWith('||')) return null;
  final rest = line.substring(2);
  final end = rest.indexOf('^');
  if (end <= 0) return null;
  final host = rest.substring(0, end);
  if (host.contains('/') || host.contains('*')) return null;
  return _usableDomain(host);
}

String? _hostsDomain(String line) {
  final parts = line.split(RegExp(r'\s+'));
  if (parts.length < 2) return null;
  const sinkholes = {'0.0.0.0', '127.0.0.1', '::', '::1', '255.255.255.255'};
  if (!sinkholes.contains(parts.first)) return null;
  const ignored = {
    'localhost',
    'localhost.localdomain',
    'local',
    'broadcasthost',
    'ip6-localhost',
    'ip6-loopback',
    '0.0.0.0',
  };
  final host = parts[1].toLowerCase();
  if (ignored.contains(host)) return null;
  return _usableDomain(host);
}

String? _usableDomain(String raw) {
  final host = raw.toLowerCase().replaceAll(RegExp(r'\.$'), '');
  if (host.length < 4 || host.length > 253) return null;
  if (!RegExp(r'^[a-z0-9.-]+$').hasMatch(host)) return null;
  if (host.contains('..') || host.startsWith('.') || host.startsWith('-')) {
    return null;
  }
  final labels = host.split('.');
  if (labels.length < 2) return null;
  for (final label in labels) {
    if (label.isEmpty || label.length > 63) return null;
    if (label.startsWith('-') || label.endsWith('-')) return null;
  }
  const publicSuffixes = {
    'co.uk',
    'com.au',
    'co.nz',
    'com.br',
    'co.jp',
    'com.mx',
    'co.za',
    'com.tr',
  };
  if (publicSuffixes.contains(host)) return null;
  return host;
}

typedef BlocklistFetcher = Future<String> Function(Uri url);

/// Downloads the US lists, caches the parsed domains, and keeps the last
/// good copy when a list fails.
class AdblockListUpdater {
  AdblockListUpdater({
    this.fetcher,
    this.cacheFile,
    DateTime Function()? now,
    this.maxAge = const Duration(hours: 24),
  }) : _now = now ?? DateTime.now;

  final BlocklistFetcher? fetcher;
  final File? cacheFile;
  final DateTime Function() _now;
  final Duration maxAge;

  Future<bool> ensureLoaded(AdblockerLists target) async {
    final cached = await _readCache();
    var changed = false;
    if (cached != null && cached.lists.isNotEmpty) {
      target.applyRemoteLists(cached.lists);
      changed = true;
    }
    final fresh =
        cached != null && _now().difference(cached.fetchedAt) < maxAge;
    if (fresh) return changed;
    final refreshed = await refresh(target);
    return changed || refreshed;
  }

  Future<bool> refresh(AdblockerLists target) async {
    final previous = await _readCache();
    final merged = <String, Set<String>>{
      if (previous != null) ...previous.lists,
    };
    var updated = false;
    for (final source in UsBlocklistCatalog.sources) {
      try {
        final body = await _fetch(source.uri);
        final parsed = parseBlocklist(body);
        if (parsed.blocked.isEmpty) continue;
        merged[source.id] = parsed.blocked;
        updated = true;
      } catch (_) {
        // Keep the cached copy or the built-in seeds for this list.
      }
    }
    if (!updated) return false;
    target.applyRemoteLists(merged);
    await _writeCache(merged);
    return true;
  }

  Future<String> _fetch(Uri url) {
    final fetch = fetcher ?? _defaultFetch;
    return fetch(url);
  }

  Future<_BlocklistCache?> _readCache() async {
    final file = cacheFile;
    if (file == null || !await file.exists()) return null;
    try {
      final json = jsonDecode(await file.readAsString());
      if (json is! Map) return null;
      final fetchedAt = DateTime.tryParse('${json['fetchedAt']}');
      final rawLists = json['lists'];
      if (fetchedAt == null || rawLists is! Map) return null;
      final lists = <String, Set<String>>{};
      for (final entry in rawLists.entries) {
        final domains = entry.value;
        if (domains is! List) continue;
        lists['${entry.key}'] = domains.map((domain) => '$domain').toSet();
      }
      return _BlocklistCache(fetchedAt: fetchedAt, lists: lists);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(Map<String, Set<String>> lists) async {
    final file = cacheFile;
    if (file == null) return;
    await file.parent.create(recursive: true);
    final payload = <String, Object>{
      'fetchedAt': _now().toIso8601String(),
      'lists': {
        for (final entry in lists.entries) entry.key: entry.value.toList(),
      },
    };
    await file.writeAsString(jsonEncode(payload));
  }
}

class _BlocklistCache {
  const _BlocklistCache({required this.fetchedAt, required this.lists});

  final DateTime fetchedAt;
  final Map<String, Set<String>> lists;
}

/// Implemented by [AdblockerEngine] so the updater does not depend on WebView.
abstract class AdblockerLists {
  void applyRemoteLists(Map<String, Set<String>> lists);
}

Future<String> _defaultFetch(Uri url) async {
  if (url.scheme != 'https' ||
      !UsBlocklistCatalog.allowedHosts.contains(url.host)) {
    throw StateError('Refusing blocklist URL ${url.host}');
  }
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 30),
      // Do not follow redirects: the initial host is allowlisted, but a
      // redirected hop could leave that set and become an SSRF vector.
      followRedirects: false,
      maxRedirects: 0,
      responseType: ResponseType.plain,
      headers: const {
        'User-Agent': kOrbixaUserAgent,
        'Accept': 'text/plain, */*',
      },
      validateStatus: (status) => status != null && status < 400,
    ),
  );
  try {
    final response = await dio.getUri<String>(url);
    final body = response.data;
    if (response.statusCode != 200 || body == null || body.isEmpty) {
      throw StateError('Blocklist ${url.host} returned ${response.statusCode}');
    }
    if (body.length > 8 * 1024 * 1024) {
      throw StateError('Blocklist ${url.host} is too large');
    }
    return body;
  } finally {
    dio.close();
  }
}
