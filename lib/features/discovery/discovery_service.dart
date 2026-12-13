import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import '../../core/networking/app_http_client.dart';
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
      id: 'lainchan',
      name: 'Lainchan (Vichan)',
      baseUrl: 'https://lainchan.org',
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
    final existing = _db.getSources();
    final existingIds = {for (final s in existing) s.id};
    var added = false;
    for (final source in builtInDirectory) {
      if (!existingIds.contains(source.id)) {
        _db.upsertSource(source);
        added = true;
      }
    }
    return added ? _db.getSources() : existing;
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

    final adapter = matchedAdapter ?? _registry.allAdapters.first;
    final id = normalized.host.toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]'),
      '_',
    );
    final source = ImageboardSource(
      id: id,
      name: (customName != null && customName.trim().isNotEmpty)
          ? customName.trim()
          : (probe?.detectedTitle ?? normalized.host),
      baseUrl: baseUrl,
      softwareType: probe?.detectedSoftware ?? adapter.metadata.softwareType,
      pluginId: adapter.metadata.id,
      capabilities: adapter.metadata.capabilities,
      healthState: probe?.healthState ?? SourceHealthState.unknown,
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
