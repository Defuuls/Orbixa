import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import '../../core/networking/app_http_client.dart';
import '../../plugins/built_in/html_utils.dart';
import '../../plugins/registry/plugin_registry.dart';

/// Built-in directory and manual URL discovery/registration service.
class DiscoveryService {
  DiscoveryService({
    required OrbixaDatabase database,
    required PluginRegistry registry,
    PluginSecurityGuard securityGuard = const PluginSecurityGuard(),
    PluginHttpClient Function(Plugin plugin, String baseUrl)? clientFactory,
  }) : _db = database,
       _registry = registry,
       _guard = securityGuard,
       _clientFactory =
           clientFactory ??
           ((plugin, baseUrl) =>
               AppPluginHttpClient(plugin: plugin, sourceBaseUrl: baseUrl));

  final OrbixaDatabase _db;
  final PluginRegistry _registry;
  final PluginSecurityGuard _guard;
  final PluginHttpClient Function(Plugin plugin, String baseUrl) _clientFactory;

  static final List<ImageboardSource> builtInDirectory = [
    const ImageboardSource(
      id: 'fourchan',
      name: '4chan (Read-Only)',
      baseUrl: 'https://a.4cdn.org',
      softwareType: SourceSoftwareType.fourChan,
      pluginId: 'builtin.fourchan',
      capabilities: {
        PluginCapability.boardDiscovery,
        PluginCapability.catalogRetrieval,
        PluginCapability.threadRetrieval,
        PluginCapability.postParsing,
        PluginCapability.attachmentResolution,
        PluginCapability.pagination,
        PluginCapability.mediaMetadata,
      },
      healthState: SourceHealthState.unknown,
      supportsArchives: true,
    ),
    const ImageboardSource(
      id: '420chan',
      name: '420chan',
      baseUrl: 'https://420chan.org',
      softwareType: SourceSoftwareType.vichan,
      pluginId: 'builtin.vichan',
      capabilities: {
        PluginCapability.boardDiscovery,
        PluginCapability.catalogRetrieval,
        PluginCapability.threadRetrieval,
        PluginCapability.postParsing,
        PluginCapability.attachmentResolution,
        PluginCapability.pagination,
      },
      healthState: SourceHealthState.unknown,
      supportsArchives: false,
    ),
    const ImageboardSource(
      id: '8kun',
      name: '8kun (Vichan)',
      baseUrl: 'https://8kun.top',
      softwareType: SourceSoftwareType.vichan,
      pluginId: 'builtin.vichan',
      capabilities: {
        PluginCapability.boardDiscovery,
        PluginCapability.catalogRetrieval,
        PluginCapability.threadRetrieval,
        PluginCapability.postParsing,
        PluginCapability.attachmentResolution,
        PluginCapability.pagination,
      },
      healthState: SourceHealthState.unknown,
      supportsArchives: false,
    ),
    const ImageboardSource(
      id: 'endchan',
      name: 'Endchan (Lynxchan)',
      baseUrl: 'https://endchan.net',
      softwareType: SourceSoftwareType.lynxchan,
      pluginId: 'builtin.lynxchan',
      capabilities: {
        PluginCapability.boardDiscovery,
        PluginCapability.catalogRetrieval,
        PluginCapability.threadRetrieval,
        PluginCapability.postParsing,
        PluginCapability.attachmentResolution,
        PluginCapability.pagination,
      },
      healthState: SourceHealthState.unknown,
      supportsArchives: false,
    ),
    const ImageboardSource(
      id: 'kohlchan',
      name: 'Kohlchan (Lynxchan)',
      baseUrl: 'https://kohlchan.net',
      softwareType: SourceSoftwareType.lynxchan,
      pluginId: 'builtin.lynxchan',
      capabilities: {
        PluginCapability.boardDiscovery,
        PluginCapability.catalogRetrieval,
        PluginCapability.threadRetrieval,
        PluginCapability.postParsing,
        PluginCapability.attachmentResolution,
        PluginCapability.pagination,
      },
      healthState: SourceHealthState.unknown,
      supportsArchives: false,
    ),
    const ImageboardSource(
      id: 'bbwchan',
      name: 'BBW-chan (Lynxchan)',
      baseUrl: 'https://bbw-chan.link',
      softwareType: SourceSoftwareType.lynxchan,
      pluginId: 'builtin.lynxchan',
      capabilities: {
        PluginCapability.boardDiscovery,
        PluginCapability.catalogRetrieval,
        PluginCapability.threadRetrieval,
        PluginCapability.postParsing,
        PluginCapability.attachmentResolution,
        PluginCapability.pagination,
      },
      healthState: SourceHealthState.unknown,
      supportsArchives: false,
    ),
    const ImageboardSource(
      id: 'futaba_2chan',
      name: '2chan / Futaba',
      baseUrl: 'https://may.2chan.net',
      softwareType: SourceSoftwareType.futaba,
      pluginId: 'builtin.futaba',
      capabilities: {
        PluginCapability.boardDiscovery,
        PluginCapability.catalogRetrieval,
        PluginCapability.threadRetrieval,
        PluginCapability.postParsing,
        PluginCapability.attachmentResolution,
      },
      healthState: SourceHealthState.unknown,
      supportsArchives: false,
    ),
  ];

  /// Ensures built-in directory entries exist in the database.
  List<ImageboardSource> loadOrSeedSources() {
    var existing = _db.getSources();
    var changed = false;
    if (existing.any((s) => s.id == 'lainchan')) {
      _db.deleteSource('lainchan');
      changed = true;
    }
    final existingIds = {for (final s in existing) s.id};
    for (final source in builtInDirectory) {
      if (!existingIds.contains(source.id)) {
        _db.upsertSource(source);
        changed = true;
      }
    }
    return changed ? _db.getSources() : existing;
  }

  /// Archive sites that use an adapter but are not browsable board sources.
  static const List<ImageboardSource> knownArchiveSites = [
    ImageboardSource(
      id: 'desuarchive',
      name: 'desuarchive.org',
      baseUrl: 'https://desuarchive.org',
      softwareType: SourceSoftwareType.archive,
      pluginId: 'builtin.foolfuuka',
      capabilities: {
        PluginCapability.archiveLookup,
        PluginCapability.threadRetrieval,
        PluginCapability.postParsing,
        PluginCapability.attachmentResolution,
      },
    ),
    ImageboardSource(
      id: 'archived_moe',
      name: 'archived.moe',
      baseUrl: 'https://archived.moe',
      softwareType: SourceSoftwareType.archive,
      pluginId: 'builtin.foolfuuka',
      capabilities: {
        PluginCapability.archiveLookup,
        PluginCapability.threadRetrieval,
      },
    ),
    ImageboardSource(
      id: 'fireden',
      name: 'fireden.net',
      baseUrl: 'https://fireden.net',
      softwareType: SourceSoftwareType.archive,
      pluginId: 'builtin.foolfuuka',
      capabilities: {
        PluginCapability.archiveLookup,
        PluginCapability.threadRetrieval,
      },
    ),
  ];

  /// Sites that use [pluginId], combining saved sources with the known catalog.
  static List<ImageboardSource> conformingSources({
    required String pluginId,
    required List<ImageboardSource> registered,
  }) {
    final byHost = <String, ImageboardSource>{};
    void add(ImageboardSource source) {
      if (source.pluginId != pluginId) return;
      final host = Uri.tryParse(source.baseUrl)?.host.toLowerCase();
      if (host == null || host.isEmpty) return;
      byHost[host] = source;
    }

    for (final source in builtInDirectory) {
      add(source);
    }
    for (final source in knownArchiveSites) {
      add(source);
    }
    for (final source in registered) {
      add(source);
    }
    final sites = byHost.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return sites;
  }

  static const String imageboardsNetUrl = 'https://imageboards.net/';

  /// Fetches the live directory from `https://imageboards.net/` via
  /// [AppPluginHttpClient] (with HTTPS + SSRF validation), imports compatible
  /// HTTPS imageboards, and returns the updated source list.
  Future<({List<ImageboardSource> sources, int addedCount})>
  syncFromImageboardsNet({PluginHttpClient? client}) async {
    final directoryPlugin = const Plugin(
      id: 'discovery.imageboards_net',
      name: 'ImageBoards.net Directory',
      version: '1.0.0',
      description: 'Reads the public directory from imageboards.net.',
      softwareType: SourceSoftwareType.unknown,
      capabilities: {PluginCapability.boardDiscovery},
      supportedDomains: ['imageboards.net'],
    );
    final http =
        client ?? _clientFactory(directoryPlugin, 'https://imageboards.net');
    final response = await http.get(Uri.parse(imageboardsNetUrl));
    if (response.statusCode != 200) {
      throw PluginException(
        'Failed to fetch imageboards.net directory',
        statusCode: response.statusCode,
      );
    }

    final parsed = parseImageboardsNetDirectory(response.body);
    final existingIds = {for (final s in _db.getSources()) s.id};
    var addedCount = 0;
    for (final source in parsed) {
      if (!existingIds.contains(source.id)) {
        _db.upsertSource(source);
        existingIds.add(source.id);
        addedCount++;
      }
    }
    return (sources: _db.getSources(), addedCount: addedCount);
  }

  /// Parses directory cards from `https://imageboards.net/` HTML into
  /// compatible, HTTPS-only [ImageboardSource] entries.
  List<ImageboardSource> parseImageboardsNetDirectory(String html) {
    final cardRegex = RegExp(
      r'<h5 class="card-title mb-0">(.*?)</h5>.*?<a href="(https?://[^"]+)"[^>]*class="link-light.*?<i class="bi bi-cpu"></i>\s*([^<\n]+)',
      dotAll: true,
    );
    final results = <ImageboardSource>[];
    final seenIds = <String>{};

    for (final match in cardRegex.allMatches(html)) {
      final rawName = PostHtmlUtils.htmlToPlainText(match.group(1) ?? '');
      final rawUrl = (match.group(2) ?? '').trim();
      final rawSoftware = PostHtmlUtils.htmlToPlainText(match.group(3) ?? '');

      if (rawName.isEmpty || rawUrl.isEmpty) continue;
      final uri = Uri.tryParse(rawUrl);
      if (uri == null) continue;
      try {
        _guard.validateRemoteUri(uri);
      } on PluginSecurityException {
        continue;
      }

      final mapped = _mapSoftwareToPlugin(rawSoftware);
      if (mapped == null) continue;

      final adapter = _registry.getAdapter(mapped.pluginId);
      if (adapter == null) continue;
      final cleanPath = uri.path == '/' || uri.path.endsWith('/index.html')
          ? ''
          : uri.path.replaceAll(RegExp(r'/+$'), '');
      final normalizedUrl = uri
          .replace(
            scheme: 'https',
            host: uri.host.toLowerCase(),
            path: cleanPath,
            query: null,
            fragment: null,
          )
          .toString();
      final id = uri.host.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_');
      if (id.isEmpty || !seenIds.add(id)) continue;

      results.add(
        ImageboardSource(
          id: id,
          name: '$rawName ($rawSoftware)',
          baseUrl: normalizedUrl,
          softwareType: mapped.softwareType,
          pluginId: mapped.pluginId,
          capabilities: adapter.metadata.capabilities,
          healthState: SourceHealthState.unknown,
          supportsArchives: mapped.softwareType == SourceSoftwareType.archive,
        ),
      );
    }
    return results;
  }

  ({SourceSoftwareType softwareType, String pluginId})? _mapSoftwareToPlugin(
    String rawSoftware,
  ) {
    final lower = rawSoftware.toLowerCase();
    if (lower.contains('lynxchan')) {
      return (
        softwareType: SourceSoftwareType.lynxchan,
        pluginId: 'builtin.lynxchan',
      );
    }
    if (lower.contains('vichan') ||
        lower.contains('tinyboard') ||
        lower.contains('tinyib')) {
      return (
        softwareType: SourceSoftwareType.vichan,
        pluginId: 'builtin.vichan',
      );
    }
    if (lower.contains('futaba') ||
        lower.contains('futallaby') ||
        lower.contains('mitsuba')) {
      return (
        softwareType: SourceSoftwareType.futaba,
        pluginId: 'builtin.futaba',
      );
    }
    if (lower.contains('foolfuuka')) {
      return (
        softwareType: SourceSoftwareType.archive,
        pluginId: 'builtin.foolfuuka',
      );
    }
    return null;
  }

  /// Normalizes a user-supplied URL, enforces security policy, probes plugins,
  /// and persists the newly registered source.
  Future<ImageboardSource> registerManualSource(
    String rawUrl, {
    String? customName,
    String? preferredPluginId,
  }) async {
    final normalized = normalizeSourceUrl(rawUrl);
    _guard.validateRemoteUri(normalized);

    final baseUrl = normalized.toString().replaceAll(RegExp(r'/+$'), '');
    ImageboardAdapter? matchedAdapter;
    SourceProbeResult? probe;

    if (preferredPluginId != null) {
      final preferred = _registry.getAdapter(preferredPluginId);
      if (preferred != null) {
        matchedAdapter = preferred;
        probe = await preferred.probeSource(
          normalized,
          _clientFactory(preferred.metadata, baseUrl),
        );
      }
    } else {
      for (final adapter in _registry.allAdapters) {
        final result = await adapter.probeSource(
          normalized,
          _clientFactory(adapter.metadata, baseUrl),
        );
        if (result.isCompatible) {
          matchedAdapter = adapter;
          probe = result;
          break;
        }
      }
    }

    if (matchedAdapter == null || probe == null || !probe.isCompatible) {
      throw PluginException(
        'No compatible imageboard adapter found for $baseUrl.',
      );
    }
    final adapter = matchedAdapter;
    final id = normalized.host.toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]'),
      '_',
    );
    final source = ImageboardSource(
      id: id,
      name: (customName != null && customName.trim().isNotEmpty)
          ? customName.trim()
          : (probe.detectedTitle ?? normalized.host),
      baseUrl: baseUrl,
      softwareType: probe.detectedSoftware ?? adapter.metadata.softwareType,
      pluginId: adapter.metadata.id,
      capabilities: adapter.metadata.capabilities,
      healthState: probe.healthState,
      lastVerifiedAt: DateTime.now(),
    );
    _db.upsertSource(source);
    return source;
  }

  /// Normalizes user input into an HTTPS [Uri] with no trailing slash.
  Uri normalizeSourceUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const PluginSecurityException('Source URL cannot be empty.');
    }
    final withScheme = trimmed.contains('://') ? trimmed : 'https://$trimmed';
    final parsed = Uri.tryParse(withScheme);
    if (parsed == null || parsed.host.isEmpty) {
      throw PluginSecurityException('Invalid URL: "$raw"');
    }
    return parsed.replace(
      scheme: parsed.scheme.toLowerCase(),
      host: parsed.host.toLowerCase(),
      path: parsed.path == '/'
          ? ''
          : parsed.path.replaceAll(RegExp(r'/+$'), ''),
      query: null,
      fragment: null,
    );
  }
}
