import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_riverpod/misc.dart' show KeepAliveLink;
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../platform/pencil_bridge.dart';
import '../core/networking/app_http_client.dart';
import '../core/networking/encrypted_dns.dart';
import '../core/networking/http_coordinator.dart';
import '../core/networking/proxy_config.dart';
import '../features/discovery/discovery_service.dart';
import '../features/media/hover_scrub_frame_cache.dart';
import '../features/media/video_playback_controller.dart';
import '../features/onboarding/onboarding_controller.dart';
import '../core/errors/orbixa_error.dart';
import '../platform/platform_bridge.dart';
import '../plugins/built_in/foolfuuka_archive_adapter.dart';
import '../plugins/built_in/fourchan_adapter.dart';
import '../plugins/built_in/futaba_adapter.dart';
import '../plugins/built_in/lynxchan_adapter.dart';
import '../plugins/built_in/textboard_adapter.dart';
import '../plugins/built_in/vichan_adapter.dart';
import '../plugins/registry/plugin_registry.dart';
import '../services/archive_service.dart';
import '../services/board_thread_service.dart';
import '../services/download_service.dart';
import 'theme.dart';
import 'widgets/orbixa_splash.dart';

/// Root database provider (overridden in main.dart with persistent file DB,
/// or in-memory DB for tests).
final databaseProvider = Provider<OrbixaDatabase>((ref) {
  final db = OrbixaDatabase.openInMemory();
  ref.onDispose(db.close);
  return db;
});

final downloadsDirectoryProvider = Provider<String>(
  (ref) => '/tmp/orbixa_downloads',
);
final cacheDirectoryProvider = Provider<String>((ref) => '/tmp/orbixa_cache');
final databaseFilePathProvider = Provider<String>((ref) => '');

final diskMediaCacheProvider = Provider<DiskMediaCache>((ref) {
  return DiskMediaCache(cacheDirectory: ref.watch(cacheDirectoryProvider));
});

/// Bumped when the disk media cache is cleared so visible thumbnails drop.
final mediaCacheGenerationProvider = StateProvider<int>((ref) => 0);

final videoPlaybackRegistryProvider = Provider<VideoPlaybackRegistry>((ref) {
  return VideoPlaybackRegistry();
});

/// Shared hover-scrub keyframe strips for catalog / Reels video thumbs.
final hoverScrubFrameCacheProvider =
    ChangeNotifierProvider<HoverScrubFrameCache>((ref) {
      return HoverScrubFrameCache(diskCache: ref.watch(diskMediaCacheProvider));
    });

final videoMutedProvider = _persistedBoolProvider('orbixa_video_muted', false);

final disabledPluginIdsProvider =
    NotifierProvider<_PersistedValueNotifier<List<String>>, List<String>>(
      () => _PersistedValueNotifier<List<String>>(
        key: 'orbixa_disabled_plugin_ids',
        defaultValue: const [],
        read: (prefs, k) => prefs.getStringList(k),
        write: (prefs, k, v) => prefs.setStringList(k, v),
      ),
    );

final pluginRegistryProvider = Provider<PluginRegistry>((ref) {
  final registry = PluginRegistry();
  registry.registerAdapter(FourChanAdapter());
  registry.registerAdapter(VichanAdapter());
  registry.registerAdapter(LynxchanAdapter());
  registry.registerAdapter(FutabaAdapter());
  registry.registerAdapter(TextboardAdapter());
  registry.registerArchiveAdapter(FoolFuukaArchiveAdapter());
  for (final id in ref.watch(disabledPluginIdsProvider)) {
    registry.setEnabled(id, false);
  }
  return registry;
});

final discoveryServiceProvider = Provider<DiscoveryService>((ref) {
  return DiscoveryService(
    database: ref.watch(databaseProvider),
    registry: ref.watch(pluginRegistryProvider),
  );
});

final boardThreadServiceProvider = Provider<BoardThreadService>((ref) {
  final proxyEnabled = ref.watch(proxyEnabledProvider);
  final proxyType = ref.watch(proxyTypeProvider);
  final proxyHost = ref.watch(proxyHostProvider);
  final proxyPort = ref.watch(proxyPortProvider);
  return BoardThreadService(
    database: ref.watch(databaseProvider),
    registry: ref.watch(pluginRegistryProvider),
    isEphemeral: () => ref.read(ephemeralModeProvider),
    onHistoryRecorded: () => ref.invalidate(historyProvider),
    archiveFallbackUrls: () => ref.read(archiveFallbackChainProvider),
    clientFactory: proxyEnabled
        ? (plugin, baseUrl) {
            final dio = Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 20),
                followRedirects: false,
                validateStatus: (status) => status != null && status < 600,
              ),
            );
            configureDioProxy(
              dio,
              enabled: proxyEnabled,
              type: proxyType,
              host: proxyHost,
              port: proxyPort,
            );
            return AppPluginHttpClient(
              dio: dio,
              // A proxy changes the route, not how often a site may be asked.
              coordinator: OrbixaHttpCoordinator.shared,
              plugin: plugin,
              sourceBaseUrl: baseUrl,
            );
          }
        : null,
  );
});

const String downloadLocationUriKey = 'orbixa_download_location_uri';
const String downloadLocationLabelKey = 'orbixa_download_location_label';

final platformBridgeProvider = Provider<PlatformBridge>((ref) {
  return const PlatformBridge();
});

class DownloadLocationController extends Notifier<DownloadLocation?> {
  @override
  DownloadLocation? build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final uri = prefs?.getString(downloadLocationUriKey);
    if (uri == null || uri.isEmpty) return null;
    final label = prefs?.getString(downloadLocationLabelKey);
    return DownloadLocation(
      uri: uri,
      label: (label != null && label.isNotEmpty) ? label : uri,
    );
  }

  Future<DownloadLocation?> pickLocation() async {
    final picked = await ref
        .read(platformBridgeProvider)
        .pickDownloadLocation();
    if (picked == null) return null;
    await setLocation(picked);
    return picked;
  }

  Future<void> setLocation(DownloadLocation? location) async {
    state = location;
    final prefs = ref.read(sharedPreferencesProvider);
    if (prefs == null) return;
    if (location == null) {
      await prefs.remove(downloadLocationUriKey);
      await prefs.remove(downloadLocationLabelKey);
    } else {
      await prefs.setString(downloadLocationUriKey, location.uri);
      await prefs.setString(downloadLocationLabelKey, location.label);
    }
  }

  Future<void> resetToDefault() => setLocation(null);

  /// Copies one in-app file into the designated device folder.
  ///
  /// Downloads themselves stay in app storage. This runs only when the user
  /// asks for a copy. If no folder is set yet, the picker opens first.
  Future<DeviceFolderCopy> copyToDeviceFolder({
    required String localPath,
    required String filename,
    required String mimeType,
  }) async {
    var location = state;
    if (location == null) {
      location = await pickLocation();
      if (location == null) return DeviceFolderCopy.cancelled;
    }
    final saved = await ref
        .read(platformBridgeProvider)
        .saveToCustomLocation(
          localPath: localPath,
          filename: filename,
          mimeType: mimeType,
          destinationUri: location.uri,
        );
    return saved ? DeviceFolderCopy.saved : DeviceFolderCopy.failed;
  }
}

enum DeviceFolderCopy { saved, cancelled, failed }

final downloadLocationProvider =
    NotifierProvider<DownloadLocationController, DownloadLocation?>(
      DownloadLocationController.new,
    );

final downloadServiceProvider = Provider<DownloadService>((ref) {
  final proxyEnabled = ref.watch(proxyEnabledProvider);
  final proxyType = ref.watch(proxyTypeProvider);
  final proxyHost = ref.watch(proxyHostProvider);
  final proxyPort = ref.watch(proxyPortProvider);
  final maxConcurrent = ref.watch(maxConcurrentDownloadsProvider);
  final dio = Dio();
  configureDioProxy(
    dio,
    enabled: proxyEnabled,
    type: proxyType,
    host: proxyHost,
    port: proxyPort,
  );
  return DownloadService(
    database: ref.watch(databaseProvider),
    downloadsDirectory: ref.watch(downloadsDirectoryProvider),
    dio: dio,
    maxConcurrentDownloads: maxConcurrent.clamp(1, 6),
  );
});

final archiveServiceProvider = Provider<ArchiveService>((ref) {
  return ArchiveService(
    database: ref.watch(databaseProvider),
    registry: ref.watch(pluginRegistryProvider),
    downloadService: ref.watch(downloadServiceProvider),
  );
});

/// Active browsing state.
final sourcesProvider = StateProvider<List<ImageboardSource>>((ref) {
  return ref.read(discoveryServiceProvider).loadOrSeedSources();
});

const String _prefSelectedSourceKey = 'orbixa_selected_source_id';
const String _prefShowNsfwKey = 'orbixa_show_nsfw_boards';
const String _prefArchivesEnabledKey = 'orbixa_archives_enabled';
const String _prefMutedKeywordsKey = 'orbixa_muted_keywords';
const String _prefHighlightedKeywordsKey = 'orbixa_highlighted_keywords';
const String _prefCatalogCardStyleKey = 'orbixa_catalog_card_style';
const String _prefHiddenThreadsKey = 'orbixa_hidden_threads';

class _PersistedSourceNotifier extends Notifier<ImageboardSource?> {
  @override
  ImageboardSource? build() {
    final sources = ref.watch(sourcesProvider);
    final registry = ref.watch(pluginRegistryProvider);
    final enabled = sources
        .where((s) => s.isEnabled && registry.isEnabled(s.pluginId))
        .toList();
    if (enabled.isEmpty) return null;
    final savedId = ref
        .watch(sharedPreferencesProvider)
        ?.getString(_prefSelectedSourceKey);
    return enabled.firstWhere(
      (s) => s.id == (savedId ?? 'fourchan'),
      orElse: () => enabled.firstWhere(
        (s) => s.id == 'fourchan',
        orElse: () => enabled.first,
      ),
    );
  }

  @override
  set state(ImageboardSource? value) {
    super.state = value;
    if (value != null) {
      ref
          .read(sharedPreferencesProvider)
          ?.setString(_prefSelectedSourceKey, value.id);
    }
  }
}

final selectedSourceProvider =
    NotifierProvider<_PersistedSourceNotifier, ImageboardSource?>(
      _PersistedSourceNotifier.new,
    );

const String _prefSelectedBoardKey = 'orbixa_selected_board';
const String _prefSelectedThreadKey = 'orbixa_selected_thread';
const String _prefThreadScrollOffsetsKey = 'orbixa_thread_scroll_offsets';

class _PersistedBoardNotifier extends Notifier<Board?> {
  @override
  Board? build() {
    final raw = ref
        .watch(sharedPreferencesProvider)
        ?.getString(_prefSelectedBoardKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return Board(
        sourceId: map['sourceId'] as String,
        boardId: map['boardId'] as String,
        title: map['title'] as String? ?? map['boardId'] as String,
        isNsfw: map['isNsfw'] as bool? ?? false,
        supportsCatalog: map['supportsCatalog'] as bool? ?? true,
        supportsArchive: map['supportsArchive'] as bool? ?? false,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  set state(Board? value) {
    super.state = value;
    final prefs = ref.read(sharedPreferencesProvider);
    if (prefs == null) return;
    if (value == null) {
      prefs.remove(_prefSelectedBoardKey);
    } else {
      prefs.setString(
        _prefSelectedBoardKey,
        jsonEncode({
          'sourceId': value.sourceId,
          'boardId': value.boardId,
          'title': value.title,
          'isNsfw': value.isNsfw,
          'supportsCatalog': value.supportsCatalog,
          'supportsArchive': value.supportsArchive,
        }),
      );
    }
  }
}

final selectedBoardProvider = NotifierProvider<_PersistedBoardNotifier, Board?>(
  _PersistedBoardNotifier.new,
);

class _PersistedThreadNotifier extends Notifier<Thread?> {
  @override
  Thread? build() {
    final raw = ref
        .watch(sharedPreferencesProvider)
        ?.getString(_prefSelectedThreadKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final sourceId = map['sourceId'] as String;
      final boardId = map['boardId'] as String;
      final threadId = map['threadId'] as String;
      return Thread(
        sourceId: sourceId,
        boardId: boardId,
        threadId: threadId,
        subject: map['subject'] as String?,
        replyCount: map['replyCount'] as int? ?? 0,
        imageCount: map['imageCount'] as int? ?? 0,
        opPost: Post(
          sourceId: sourceId,
          boardId: boardId,
          threadId: threadId,
          postId: threadId,
          timestamp: DateTime.fromMillisecondsSinceEpoch(
            map['opTimestamp'] as int? ?? 0,
          ),
          subject: map['subject'] as String?,
          commentText: map['opComment'] as String? ?? '',
          isOp: true,
        ),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  set state(Thread? value) {
    super.state = value;
    final prefs = ref.read(sharedPreferencesProvider);
    if (prefs == null) return;
    if (value == null) {
      prefs.remove(_prefSelectedThreadKey);
    } else {
      prefs.setString(
        _prefSelectedThreadKey,
        jsonEncode({
          'sourceId': value.sourceId,
          'boardId': value.boardId,
          'threadId': value.threadId,
          'subject': value.subject,
          'replyCount': value.replyCount,
          'imageCount': value.imageCount,
          'opComment': value.opPost.commentText,
          'opTimestamp': value.opPost.timestamp.millisecondsSinceEpoch,
        }),
      );
    }
  }
}

final selectedThreadSummaryProvider =
    NotifierProvider<_PersistedThreadNotifier, Thread?>(
      _PersistedThreadNotifier.new,
    );

/// Generic SharedPreferences-backed notifier replacing repeated typed boilerplate.
class _PersistedValueNotifier<T> extends Notifier<T> {
  _PersistedValueNotifier({
    required this.key,
    required this.defaultValue,
    required this.read,
    required this.write,
  });

  final String key;
  final T defaultValue;
  final T? Function(SharedPreferences prefs, String key) read;
  final void Function(SharedPreferences prefs, String key, T value) write;

  @override
  T build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    if (prefs == null) return defaultValue;
    return read(prefs, key) ?? defaultValue;
  }

  @override
  set state(T value) {
    super.state = value;
    final prefs = ref.read(sharedPreferencesProvider);
    if (prefs == null) return;
    write(prefs, key, value);
  }
}

/// Shared bounded JSON-encoded map persisted in SharedPreferences (LRU order).
abstract class _BoundedPrefsMapNotifier<V> extends Notifier<Map<String, V>> {
  _BoundedPrefsMapNotifier(this._key, {this.maxEntries = 200});

  final String _key;
  final int maxEntries;

  V decodeValue(dynamic raw);

  @override
  Map<String, V> build() {
    final raw = ref.watch(sharedPreferencesProvider)?.getString(_key);
    if (raw == null || raw.isEmpty) return Map<String, V>.unmodifiable({});
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return Map<String, V>.unmodifiable(
        decoded.map((key, value) => MapEntry(key, decodeValue(value))),
      );
    } catch (e, st) {
      logOrbixaError('BoundedPrefsMap($_key)', e, st);
      return Map<String, V>.unmodifiable({});
    }
  }

  void putEntry(String entryKey, V value) {
    final updated = Map<String, V>.from(state);
    updated.remove(entryKey);
    updated[entryKey] = value;
    while (updated.length > maxEntries) {
      updated.remove(updated.keys.first);
    }
    state = Map<String, V>.unmodifiable(updated);
    ref.read(sharedPreferencesProvider)?.setString(_key, jsonEncode(updated));
  }

  void clear() {
    state = Map<String, V>.unmodifiable({});
    ref.read(sharedPreferencesProvider)?.remove(_key);
  }
}

class ThreadScrollPositionsNotifier extends _BoundedPrefsMapNotifier<double> {
  ThreadScrollPositionsNotifier() : super(_prefThreadScrollOffsetsKey);

  @override
  double decodeValue(dynamic raw) => (raw as num).toDouble();

  double getOffset(String scopedId) => state[scopedId] ?? 0.0;

  void saveOffset(String scopedId, double offset) {
    // A page can save just after the app closed.
    if (!ref.mounted) return;
    putEntry(scopedId, offset < 0 ? 0.0 : offset);
  }
}

final threadScrollPositionsProvider =
    NotifierProvider<ThreadScrollPositionsNotifier, Map<String, double>>(
      ThreadScrollPositionsNotifier.new,
    );

/// What is typed in the filter of a feed. Null is the feed of all starred
/// boards.
final catalogFilterProvider = StateProvider.family<String, BoardKey?>(
  (ref, feed) => '',
);

NotifierProvider<_PersistedValueNotifier<bool>, bool> _persistedBoolProvider(
  String key,
  bool defaultValue,
) => NotifierProvider<_PersistedValueNotifier<bool>, bool>(
  () => _PersistedValueNotifier<bool>(
    key: key,
    defaultValue: defaultValue,
    read: (prefs, k) => prefs.getBool(k),
    write: (prefs, k, v) => prefs.setBool(k, v),
  ),
);

NotifierProvider<_PersistedValueNotifier<double>, double>
_persistedDoubleProvider(String key, double defaultValue) =>
    NotifierProvider<_PersistedValueNotifier<double>, double>(
      () => _PersistedValueNotifier<double>(
        key: key,
        defaultValue: defaultValue,
        read: (prefs, k) => prefs.getDouble(k),
        write: (prefs, k, v) => prefs.setDouble(k, v),
      ),
    );

NotifierProvider<_PersistedValueNotifier<int>, int> _persistedIntProvider(
  String key,
  int defaultValue,
) => NotifierProvider<_PersistedValueNotifier<int>, int>(
  () => _PersistedValueNotifier<int>(
    key: key,
    defaultValue: defaultValue,
    read: (prefs, k) => prefs.getInt(k),
    write: (prefs, k, v) => prefs.setInt(k, v),
  ),
);

const String kCacheRetentionDaysPrefKey = 'orbixa_cache_retention_days';

final cacheRetentionDaysProvider = _persistedIntProvider(
  kCacheRetentionDaysPrefKey,
  30,
);

final showNsfwBoardsProvider = _persistedBoolProvider(_prefShowNsfwKey, true);

final archivesEnabledProvider = _persistedBoolProvider(
  _prefArchivesEnabledKey,
  false,
);

const String _prefBrowserAdblockKey = 'orbixa_browser_adblock_enabled';
const String _prefBrowserLastUrlKey = 'orbixa_browser_last_url';
const String _prefBrowserScrollOffsetsKey = 'orbixa_browser_scroll_offsets';
const String _prefBrowserBookmarksKey = 'orbixa_browser_bookmarks';
const String _prefBrowserHistoryKey = 'orbixa_browser_history';

final browserAdblockEnabledProvider = _persistedBoolProvider(
  _prefBrowserAdblockKey,
  true,
);

final browserLastUrlProvider =
    NotifierProvider<_PersistedValueNotifier<String?>, String?>(
      () => _PersistedValueNotifier<String?>(
        key: _prefBrowserLastUrlKey,
        defaultValue: null,
        read: (prefs, k) => prefs.getString(k),
        write: (prefs, k, v) {
          if (v == null || v.isEmpty) {
            prefs.remove(k);
          } else {
            prefs.setString(k, v);
          }
        },
      ),
    );

class BrowserScrollPositionsNotifier extends _BoundedPrefsMapNotifier<int> {
  BrowserScrollPositionsNotifier() : super(_prefBrowserScrollOffsetsKey);

  @override
  int decodeValue(dynamic raw) => (raw as num).toInt();

  int getScrollY(String url) => state[url] ?? 0;

  void saveScrollY(String url, int scrollY) =>
      putEntry(url, scrollY < 0 ? 0 : scrollY);
}

final browserScrollPositionsProvider =
    NotifierProvider<BrowserScrollPositionsNotifier, Map<String, int>>(
      BrowserScrollPositionsNotifier.new,
    );

class BrowserHistoryEntry {
  const BrowserHistoryEntry({
    required this.url,
    required this.title,
    required this.visitedAtMs,
  });

  final String url;
  final String title;
  final int visitedAtMs;
}

class BrowserHistoryNotifier extends Notifier<List<BrowserHistoryEntry>> {
  static const int _maxEntries = 100;

  @override
  List<BrowserHistoryEntry> build() {
    final raw = ref
        .watch(sharedPreferencesProvider)
        ?.getString(_prefBrowserHistoryKey);
    if (raw == null || raw.isEmpty) return const <BrowserHistoryEntry>[];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(
            (m) => BrowserHistoryEntry(
              url: m['url'] as String,
              title: (m['title'] as String?) ?? (m['url'] as String),
              visitedAtMs: (m['visitedAtMs'] as num?)?.toInt() ?? 0,
            ),
          )
          .toList(growable: false);
    } catch (_) {
      return const <BrowserHistoryEntry>[];
    }
  }

  void recordVisit(String url, {String? title}) {
    final trimmedUrl = url.trim();
    if (trimmedUrl.isEmpty) return;
    final displayTitle = (title != null && title.trim().isNotEmpty)
        ? title.trim()
        : trimmedUrl;
    final updated = [
      BrowserHistoryEntry(
        url: trimmedUrl,
        title: displayTitle,
        visitedAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
      ...state.where((e) => e.url != trimmedUrl),
    ];
    final bounded = updated.length > _maxEntries
        ? updated.sublist(0, _maxEntries)
        : updated;
    state = List.unmodifiable(bounded);
    ref
        .read(sharedPreferencesProvider)
        ?.setString(
          _prefBrowserHistoryKey,
          jsonEncode(
            bounded
                .map(
                  (e) => {
                    'url': e.url,
                    'title': e.title,
                    'visitedAtMs': e.visitedAtMs,
                  },
                )
                .toList(),
          ),
        );
  }

  void clear() {
    state = const <BrowserHistoryEntry>[];
    ref.read(sharedPreferencesProvider)?.remove(_prefBrowserHistoryKey);
  }
}

final browserHistoryProvider =
    NotifierProvider<BrowserHistoryNotifier, List<BrowserHistoryEntry>>(
      BrowserHistoryNotifier.new,
    );

final browserBookmarksProvider =
    NotifierProvider<_PersistedStringListNotifier, List<String>>(
      () => _PersistedStringListNotifier(_prefBrowserBookmarksKey),
    );

final usePagedBoardViewProvider = _persistedBoolProvider(
  'orbixa_use_paged_board_view',
  false,
);

/// The open page of a board that is read page by page.
final boardPageNumberProvider = StateProvider.family<int, BoardKey>(
  (ref, board) => 1,
);

class _PersistedStringListNotifier extends Notifier<List<String>> {
  _PersistedStringListNotifier(this._key);

  final String _key;

  @override
  List<String> build() =>
      ref.watch(sharedPreferencesProvider)?.getStringList(_key) ??
      const <String>[];

  @override
  set state(List<String> value) {
    super.state = value;
    ref.read(sharedPreferencesProvider)?.setStringList(_key, value);
  }

  void add(String value) {
    if (state.contains(value)) return;
    state = [...state, value];
  }

  void remove(String value) {
    if (!state.contains(value)) return;
    state = state.where((item) => item != value).toList();
  }
}

final mutedKeywordsProvider =
    NotifierProvider<_PersistedStringListNotifier, List<String>>(
      () => _PersistedStringListNotifier(_prefMutedKeywordsKey),
    );

final highlightedKeywordsProvider =
    NotifierProvider<_PersistedStringListNotifier, List<String>>(
      () => _PersistedStringListNotifier(_prefHighlightedKeywordsKey),
    );

final hiddenThreadIdsProvider =
    NotifierProvider<_PersistedStringListNotifier, List<String>>(
      () => _PersistedStringListNotifier(_prefHiddenThreadsKey),
    );

/// When true, ThreadPane revalidates the open thread every 45s and holds newly
/// fetched replies until the reader taps the existing "N new replies" pill.
final threadAutoRefreshProvider = _persistedBoolProvider(
  'orbixa_thread_auto_refresh',
  false,
);

final tabletLeftPanelWidthProvider = _persistedDoubleProvider(
  'orbixa_tablet_left_width',
  280.0,
);

final tabletCenterPanelWidthProvider = _persistedDoubleProvider(
  'orbixa_tablet_center_width',
  360.0,
);

final tabletLeftCollapsedProvider = _persistedBoolProvider(
  'orbixa_tablet_left_collapsed',
  false,
);

final tabletCatalogCollapsedProvider = _persistedBoolProvider(
  'orbixa_tablet_catalog_collapsed',
  false,
);

enum CatalogCardStyle { compact, fullHeightMedia }

final catalogCardStyleProvider =
    NotifierProvider<
      _PersistedValueNotifier<CatalogCardStyle>,
      CatalogCardStyle
    >(
      () => _PersistedValueNotifier<CatalogCardStyle>(
        key: _prefCatalogCardStyleKey,
        defaultValue: CatalogCardStyle.compact,
        read: (prefs, k) =>
            prefs.getString(k) == CatalogCardStyle.fullHeightMedia.name
            ? CatalogCardStyle.fullHeightMedia
            : CatalogCardStyle.compact,
        write: (prefs, k, v) => prefs.setString(k, v.name),
      ),
    );

const String _prefCatalogViewModeKey = 'orbixa_catalog_view_mode';

enum CatalogViewMode { masonryGrid, compactList }

final catalogViewModeProvider =
    NotifierProvider<_PersistedValueNotifier<CatalogViewMode>, CatalogViewMode>(
      () => _PersistedValueNotifier<CatalogViewMode>(
        key: _prefCatalogViewModeKey,
        defaultValue: CatalogViewMode.compactList,
        read: (prefs, k) =>
            prefs.getString(k) == CatalogViewMode.masonryGrid.name
            ? CatalogViewMode.masonryGrid
            : CatalogViewMode.compactList,
        write: (prefs, k, v) => prefs.setString(k, v.name),
      ),
    );

const String _prefThemeModeKey = 'orbixa_theme_mode';

final themeModeProvider =
    NotifierProvider<_PersistedValueNotifier<OrbixaThemeMode>, OrbixaThemeMode>(
      () => _PersistedValueNotifier<OrbixaThemeMode>(
        key: _prefThemeModeKey,
        defaultValue: OrbixaThemeMode.dark,
        read: (prefs, k) {
          final raw = prefs.getString(k);
          if (raw == 'sepia') return OrbixaThemeMode.light;
          return OrbixaThemeMode.values.asNameMap()[raw] ??
              OrbixaThemeMode.dark;
        },
        write: (prefs, k, v) => prefs.setString(k, v.name),
      ),
    );

/// How the opening splash draws its glow. Applies the next time the app starts.
final splashGlowProvider =
    NotifierProvider<_PersistedValueNotifier<SplashGlow>, SplashGlow>(
      () => _PersistedValueNotifier<SplashGlow>(
        key: 'orbixa_splash_glow',
        defaultValue: SplashGlow.full,
        read: (prefs, k) => SplashGlow.values.asNameMap()[prefs.getString(k)],
        write: (prefs, k, v) => prefs.setString(k, v.name),
      ),
    );

/// Metadata indicating that a view is currently displaying SQLite cached data
/// while a live fetch is in flight, after Offline Mode, or after a live failure.
class CacheNotice {
  const CacheNotice({
    required this.cachedAt,
    required this.liveError,
    this.isRevalidating = false,
  });

  final DateTime cachedAt;
  final OrbixaUserError liveError;
  final bool isRevalidating;
}

String boardsCacheKey(String sourceId) => 'boards:$sourceId';
String catalogCacheKey(String sourceId, String boardId) =>
    'catalog:$sourceId:$boardId';
String threadCacheKey(String sourceId, String boardId, String threadId) =>
    'thread:$sourceId:$boardId:$threadId';
String boardPageCacheKey(String sourceId, String boardId, int page) =>
    'boardpage:$sourceId:$boardId:$page';

const OrbixaUserError _checkingForUpdates = OrbixaUserError(
  kind: OrbixaErrorKind.unknown,
  title: 'Checking for updates',
  message: 'Showing the last saved copy while Orbixa reloads this view.',
);

/// Tracks active offline/stale-cache notices keyed by resource identifier.
final cacheNoticesProvider = StateProvider<Map<String, CacheNotice>>(
  (ref) => const <String, CacheNotice>{},
);

void _updateCacheNotice(
  Ref ref,
  String key,
  CachedFetchResult<Object?> result,
  String resource,
) {
  final current = ref.read(cacheNoticesProvider);
  if (result.isFromCache) {
    final notice = CacheNotice(
      cachedAt: result.fetchedAt,
      liveError: result.isRevalidating
          ? _checkingForUpdates
          : describeOrbixaError(
              result.liveError ?? StateError('Offline'),
              resource: resource,
            ),
      isRevalidating: result.isRevalidating,
    );
    ref.read(cacheNoticesProvider.notifier).state = {...current, key: notice};
  } else if (current.containsKey(key)) {
    final updated = Map<String, CacheNotice>.from(current)..remove(key);
    ref.read(cacheNoticesProvider.notifier).state = updated;
  }
}

/// Keep showing cached rows while a provider is still waiting on the adapter.
/// A settled error, including a pruned 404, is left unchanged so recovery UI
/// can replace any earlier cached paint.
AsyncValue<T> paintCachedWhileLoading<T>(AsyncValue<T> live, T? cached) {
  // Keep pruned/404 and security-block errors visible, including while
  // Riverpod retries the same request. A dependency reload may paint cache.
  if (live.hasError && (live.retrying || !live.isReloading)) return live;
  if (cached == null) return live;
  if (live.isRefreshing) return live;
  if (live.hasValue && !live.isLoading) return live;
  return AsyncData<T>(cached);
}

Future<T> _awaitSettledCacheFirst<T>(
  Ref ref,
  Stream<CachedFetchResult<T>> events, {
  required String cacheKey,
  required String resource,
}) async {
  CachedFetchResult<T>? settled;
  await for (final event in events) {
    _updateCacheNotice(ref, cacheKey, event, resource);
    if (!event.isRevalidating) {
      settled = event;
    }
  }
  if (settled == null) {
    throw StateError('Cache-first $resource load produced no settled result.');
  }
  return settled.data;
}

final offlineOnlyProvider = _persistedBoolProvider(
  'orbixa_offline_only',
  false,
);

/// Set to true to put the cursor in the feed's filter. The feed clears it, also
/// when it opens a moment later.
final catalogFilterFocusRequestProvider = StateProvider<bool>((ref) => false);

final boardsProvider = FutureProvider<List<Board>>((ref) async {
  final source = ref.watch(selectedSourceProvider);
  final offlineOnly = ref.watch(offlineOnlyProvider);
  if (source == null) return const <Board>[];
  return _awaitSettledCacheFirst(
    ref,
    ref
        .read(boardThreadServiceProvider)
        .watchBoardsWithMeta(source, offlineOnly: offlineOnly),
    cacheKey: boardsCacheKey(source.id),
    resource: 'boards',
  );
});

final starredBoardsProvider = Provider<List<Favorite>>((ref) {
  final favorites = ref.watch(favoritesListProvider);
  return favorites.where((f) => f.kind == FavoriteKind.board).toList();
});

/// Names one board. Records compare by value, so each board gets its own data.
typedef BoardKey = ({String sourceId, String boardId});

/// Names one thread. Records compare by value, so each thread gets its own
/// data.
typedef ThreadKey = ({String sourceId, String boardId, String threadId});

BoardKey boardKeyOf(Board board) =>
    (sourceId: board.sourceId, boardId: board.boardId);

ThreadKey threadKeyOf(Thread thread) => (
  sourceId: thread.sourceId,
  boardId: thread.boardId,
  threadId: thread.threadId,
);

/// Keeps the data of the last few pages loaded after they close, so going back
/// to one doesn't ask the site again. Pages that are open are always kept.
class _RecentPages {
  static const _limit = 4;
  final Map<Object, KeepAliveLink> _links = {};

  void keep(Ref ref, Object key) {
    _links
      ..remove(key)
      ..[key] = ref.keepAlive();
    while (_links.length > _limit) {
      _links.remove(_links.keys.first)?.close();
    }
  }
}

final _recentFeedsProvider = Provider<_RecentPages>((_) => _RecentPages());
final _recentThreadsProvider = Provider<_RecentPages>((_) => _RecentPages());

/// The site [sourceId] belongs to, or the picked one when it isn't configured.
ImageboardSource? _sourceFor(Ref ref, String sourceId) =>
    ref.watch(
      sourcesProvider.select(
        (sources) => sources.where((s) => s.id == sourceId).firstOrNull,
      ),
    ) ??
    ref.watch(selectedSourceProvider);

/// Everything known about a board: from the site's list of boards, else from
/// when it was picked. A board from a link may be only its ids at first.
final boardInfoProvider = Provider.autoDispose.family<Board, BoardKey>((
  ref,
  key,
) {
  bool matches(Board board) => boardKeyOf(board) == key;
  final listed = (ref.watch(boardsProvider).value ?? const <Board>[])
      .where(matches)
      .firstOrNull;
  if (listed != null) return listed;
  final selected = ref.watch(selectedBoardProvider);
  if (selected != null && matches(selected)) return selected;
  return Board(
    sourceId: key.sourceId,
    boardId: key.boardId,
    title: key.boardId,
  );
});

/// Live catalog of one board. CatalogPane holds the on-screen order after a
/// user refresh until the reader applies the pending payload.
final catalogProvider = FutureProvider.autoDispose
    .family<List<Thread>, BoardKey>((ref, key) async {
      ref.read(_recentFeedsProvider).keep(ref, key);
      final source = _sourceFor(ref, key.sourceId);
      final offlineOnly = ref.watch(offlineOnlyProvider);
      if (source == null) return const <Thread>[];
      return _awaitSettledCacheFirst(
        ref,
        ref
            .read(boardThreadServiceProvider)
            .watchCatalogWithMeta(
              source,
              ref.read(boardInfoProvider(key)),
              offlineOnly: offlineOnly,
            ),
        cacheKey: catalogCacheKey(source.id, key.boardId),
        resource: 'catalog',
      );
    });

/// Describes a single starred board that failed to load in the combined feed.
class StarredBoardFailure {
  const StarredBoardFailure({
    required this.sourceId,
    required this.boardId,
    required this.title,
    required this.error,
  });

  final String sourceId;
  final String boardId;
  final String title;
  final Object error;
}

/// Combined catalog result for all starred boards, preserving any per-board
/// failures so the UI can report incomplete loads honestly.
class StarredCatalogResult {
  const StarredCatalogResult({
    required this.threads,
    this.failures = const <StarredBoardFailure>[],
    this.totalBoards = 0,
    this.waitingBoards = 0,
    this.startedEmpty = false,
  });

  final List<Thread> threads;
  final List<StarredBoardFailure> failures;
  final int totalBoards;

  /// Boards that haven't answered yet. Their last known threads are included.
  final int waitingBoards;

  /// Whether nothing was known about any board before this load.
  final bool startedEmpty;

  bool get isComplete => waitingBoards == 0;
  bool get hasFailures => failures.isNotEmpty;
  bool get allFailed => totalBoards > 0 && failures.length >= totalBoards;
}

/// How long a board of the Home feed counts as up to date.
const starredBoardFreshFor = Duration(minutes: 1);

/// Threads of every starred board, newest first.
///
/// Gives what is known at once, then again each time a board answers. A board
/// that was loaded less than [starredBoardFreshFor] ago isn't asked again. The
/// requests let the ones that a reader waits for go first. CatalogPane holds
/// changes back until the reader asks for them.
final starredCatalogProvider = StreamProvider<StarredCatalogResult>((
  ref,
) async* {
  final starred = ref.watch(starredBoardsProvider);
  if (starred.isEmpty) {
    yield const StarredCatalogResult(threads: <Thread>[]);
    return;
  }
  final sourcesById = {for (final s in ref.watch(sourcesProvider)) s.id: s};
  final offlineOnly = ref.watch(offlineOnlyProvider);
  final service = ref.watch(boardThreadServiceProvider);

  final threadsByBoard = <String, List<Thread>>{};
  final failures = <StarredBoardFailure>[];
  StarredBoardFailure failure(Favorite board, Object error) =>
      StarredBoardFailure(
        sourceId: board.sourceId,
        boardId: board.boardId,
        title: board.title,
        error: error,
      );

  final toAsk = <({Favorite favorite, ImageboardSource source, Board board})>[];
  for (final favorite in starred) {
    final source = sourcesById[favorite.sourceId];
    if (source == null) {
      failures.add(
        failure(
          favorite,
          StateError('Source "${favorite.sourceId}" is not configured.'),
        ),
      );
      continue;
    }
    final board = Board(
      sourceId: favorite.sourceId,
      boardId: favorite.boardId,
      title: favorite.title,
    );
    final known = service.lastKnownCatalog(source, board);
    threadsByBoard[favorite.id] = known?.data ?? const <Thread>[];
    final isFresh =
        known != null &&
        !known.isFromCache &&
        DateTime.now().difference(known.fetchedAt) < starredBoardFreshFor;
    if (!offlineOnly && !isFresh) {
      toAsk.add((favorite: favorite, source: source, board: board));
    }
  }
  final startedEmpty = threadsByBoard.values.every((t) => t.isEmpty);
  var waiting = toAsk.length;

  StarredCatalogResult result() => StarredCatalogResult(
    threads: _newestFirst(threadsByBoard.values),
    failures: List.of(failures),
    totalBoards: starred.length,
    waitingBoards: waiting,
    startedEmpty: startedEmpty,
  );

  yield result();

  final answers = Stream.fromFutures([
    for (final ask in toAsk)
      () async {
        try {
          final answer = await service.refreshCatalog(
            ask.source,
            ask.board,
            background: true,
          );
          return (
            favorite: ask.favorite,
            threads: answer.data,
            error: answer.liveError,
          );
        } catch (e) {
          return (
            favorite: ask.favorite,
            threads: null as List<Thread>?,
            error: e,
          );
        }
      }(),
  ]);
  await for (final answer in answers) {
    waiting -= 1;
    final error = answer.error;
    if (error != null) {
      failures.add(failure(answer.favorite, error));
    } else {
      threadsByBoard[answer.favorite.id] = answer.threads!;
    }
    yield result();
  }
});

/// All threads once, by their last post.
List<Thread> _newestFirst(Iterable<List<Thread>> boards) {
  final byId = <String, Thread>{};
  for (final thread in boards.expand((threads) => threads)) {
    byId.putIfAbsent(thread.scopedId, () => thread);
  }
  DateTime lastPost(Thread t) => t.lastModified ?? t.opPost.timestamp;
  return byId.values.toList()
    ..sort((a, b) => lastPost(b).compareTo(lastPost(a)));
}

/// The Home feed as the reader last saw it. It outlives the page, so coming
/// back from a thread doesn't bring in threads that still wait behind the pill.
class StarredFeedOnScreen {
  List<Thread>? threads;
}

final starredFeedOnScreenProvider = Provider<StarredFeedOnScreen>(
  (_) => StarredFeedOnScreen(),
);

/// One page of a board that is read page by page.
typedef BoardPageKey = ({BoardKey board, int page});

/// Paginated board page. CatalogPane holds the on-screen order after refresh
/// until the reader applies the pending page.
final boardPageProvider = FutureProvider.autoDispose
    .family<BoardPage?, BoardPageKey>((ref, key) async {
      ref.read(_recentFeedsProvider).keep(ref, key);
      final source = _sourceFor(ref, key.board.sourceId);
      final offlineOnly = ref.watch(offlineOnlyProvider);
      if (source == null) return null;
      return _awaitSettledCacheFirst(
        ref,
        ref
            .read(boardThreadServiceProvider)
            .watchBoardPageWithMeta(
              source,
              ref.read(boardInfoProvider(key.board)),
              key.page,
              offlineOnly: offlineOnly,
            ),
        cacheKey: boardPageCacheKey(source.id, key.board.boardId, key.page),
        resource: 'catalog',
      );
    });

/// Live posts of one thread. ThreadPane holds newly fetched replies after
/// auto-refresh or manual refresh until the reader applies the pending posts.
final threadProvider = FutureProvider.autoDispose.family<Thread?, ThreadKey>((
  ref,
  key,
) async {
  ref.read(_recentThreadsProvider).keep(ref, key);
  final source = _sourceFor(ref, key.sourceId);
  final offlineOnly = ref.watch(offlineOnlyProvider);
  if (source == null) return null;
  return _awaitSettledCacheFirst(
    ref,
    ref
        .read(boardThreadServiceProvider)
        .watchThreadWithMeta(
          source,
          ref.read(
            boardInfoProvider((sourceId: key.sourceId, boardId: key.boardId)),
          ),
          key.threadId,
          offlineOnly: offlineOnly,
        ),
    cacheKey: threadCacheKey(source.id, key.boardId, key.threadId),
    resource: 'thread',
  );
});

final downloadsListProvider = StateProvider<List<Download>>((ref) {
  return ref.read(downloadServiceProvider).getQueue();
});

final archiveSnapshotsProvider = StateProvider<List<ArchiveSnapshot>>((ref) {
  return ref.read(archiveServiceProvider).getLocalSnapshots();
});

/// Threads that were read, newest first.
final historyProvider = Provider<List<BrowsingHistory>>(
  (ref) => ref.watch(databaseProvider).getHistory(limit: 100),
);

final favoritesListProvider = StateProvider<List<Favorite>>((ref) {
  return ref.read(databaseProvider).getFavorites();
});

final mediaFilesProvider = StateProvider<List<MediaFile>>((ref) {
  return ref.read(databaseProvider).getMediaFiles();
});

class ArchiveProgressState {
  const ArchiveProgressState({
    required this.threadScopedId,
    required this.title,
    this.completed = 0,
    this.total = 0,
    this.isRunning = false,
    this.isCollapsed = false,
    this.errorMessage,
  });

  final String threadScopedId;
  final String title;
  final int completed;
  final int total;
  final bool isRunning;
  final bool isCollapsed;
  final String? errorMessage;

  double? get fraction =>
      total > 0 ? (completed / total).clamp(0.0, 1.0) : null;

  ArchiveProgressState copyWith({
    int? completed,
    int? total,
    bool? isRunning,
    bool? isCollapsed,
    String? errorMessage,
  }) {
    return ArchiveProgressState(
      threadScopedId: threadScopedId,
      title: title,
      completed: completed ?? this.completed,
      total: total ?? this.total,
      isRunning: isRunning ?? this.isRunning,
      isCollapsed: isCollapsed ?? this.isCollapsed,
      errorMessage: errorMessage,
    );
  }
}

class ArchiveProgressNotifier extends Notifier<ArchiveProgressState?> {
  @override
  ArchiveProgressState? build() => null;

  Future<void> archiveThread(
    Thread thread, {
    ArchivePreservationMode mode = ArchivePreservationMode.completeLocalArchive,
  }) async {
    if (state?.isRunning == true) return;
    final posts = thread.posts.isNotEmpty ? thread.posts : [thread.opPost];
    final total = posts.fold<int>(0, (sum, p) => sum + p.attachments.length);
    state = ArchiveProgressState(
      threadScopedId: thread.scopedId,
      title: thread.displayTitle,
      completed: 0,
      total: total,
      isRunning: true,
      isCollapsed: false,
    );

    try {
      final svc = ref.read(archiveServiceProvider);
      final skipHeavyVideos = ref.read(archiveSkipHeavyVideosProvider);
      final template = ref.read(archiveFilenameTemplateProvider);
      final customRoot = ref.read(archiveRootPathProvider);
      await svc.preserveThread(
        thread,
        mode: mode,
        skipHeavyVideos: skipHeavyVideos,
        filenameTemplate: template,
        customRoot: customRoot,
        onProgress: (done, totalCount) {
          final current = state;
          if (current == null) return;
          state = current.copyWith(
            completed: done,
            total: totalCount,
            isRunning: true,
          );
        },
      );
      final quotaMb = ref.read(storageQuotaMbProvider);
      if (quotaMb > 0) {
        ref
            .read(databaseProvider)
            .enforceStorageQuotaLru(maxBytes: quotaMb * 1024 * 1024);
      }
      ref.read(archiveSnapshotsProvider.notifier).state = svc
          .getLocalSnapshots();
      ref.read(mediaFilesProvider.notifier).state = ref
          .read(databaseProvider)
          .getMediaFiles();
      final current = state;
      if (current != null) {
        state = current.copyWith(
          completed: total,
          total: total,
          isRunning: false,
        );
      }
    } catch (e) {
      final current = state;
      if (current != null) {
        state = current.copyWith(
          isRunning: false,
          errorMessage: describeOrbixaError(e, resource: 'archive').message,
        );
      }
    }
  }

  void toggleCollapsed() {
    final current = state;
    if (current == null) return;
    state = current.copyWith(isCollapsed: !current.isCollapsed);
  }

  void dismiss() {
    state = null;
  }
}

final archiveProgressProvider =
    NotifierProvider<ArchiveProgressNotifier, ArchiveProgressState?>(
      ArchiveProgressNotifier.new,
    );

/// Pinned reference media shown in floating PiP (mobile) or locked side-pane (desktop).
final pinnedMediaProvider = StateProvider<Attachment?>((ref) => null);

/// Rule-based auto-archiving & storage automation preferences.
final autoArchiveWatchedProvider = _persistedBoolProvider(
  'orbixa_auto_archive_watched',
  false,
);

final archiveSkipHeavyVideosProvider = _persistedBoolProvider(
  'orbixa_archive_skip_heavy_videos',
  false,
);

final archiveRootPathProvider =
    NotifierProvider<_PersistedValueNotifier<String?>, String?>(
      () => _PersistedValueNotifier<String?>(
        key: 'orbixa_archive_root_path',
        defaultValue: null,
        read: (prefs, k) => prefs.getString(k),
        write: (prefs, k, v) {
          if (v == null || v.isEmpty) {
            prefs.remove(k);
          } else {
            prefs.setString(k, v);
          }
        },
      ),
    );

const String kDefaultArchiveFilenameTemplate =
    '{board}/{thread_id}/{original_filename}.{ext}';

final archiveFilenameTemplateProvider =
    NotifierProvider<_PersistedValueNotifier<String>, String>(
      () => _PersistedValueNotifier<String>(
        key: 'orbixa_archive_filename_template',
        defaultValue: kDefaultArchiveFilenameTemplate,
        read: (prefs, k) => prefs.getString(k),
        write: (prefs, k, v) => prefs.setString(k, v),
      ),
    );

/// Smart storage quota in MB (default 5120 MB = 5 GB; 0 = unlimited).
final storageQuotaMbProvider = _persistedIntProvider(
  'orbixa_storage_quota_mb',
  5120,
);

// --- Unified Roadmap Phase 2: Discovery, Privacy & Filtering ---

/// Quick-toggle stealth mode: blurs thumbnails until hovered/tapped and masks app switcher.
final stealthPrivacyModeProvider = _persistedBoolProvider(
  'orbixa_stealth_privacy_mode',
  false,
);

/// Optional SHA-256 PIN hash for gating app entry in stealth/privacy mode.
final stealthPinHashProvider =
    NotifierProvider<_PersistedValueNotifier<String?>, String?>(
      () => _PersistedValueNotifier<String?>(
        key: 'orbixa_stealth_pin_hash',
        defaultValue: null,
        read: (prefs, k) => prefs.getString(k),
        write: (prefs, k, v) {
          if (v == null || v.isEmpty) {
            prefs.remove(k);
          } else {
            prefs.setString(k, v);
          }
        },
      ),
    );

/// In-memory unlock state for the current session when a PIN lock is configured.
final stealthLockAuthenticatedProvider = StateProvider<bool>((ref) => false);

/// Zero-Trace Ephemeral Mode: session-only toggle bypassing SQLite history/search writes.
final ephemeralModeProvider = StateProvider<bool>((ref) => false);

/// Kept so older installs still load. Adult boards are always shown.
final nsfwBoardsUnlockedProvider = _persistedBoolProvider(
  'orbixa_nsfw_boards_unlocked',
  true,
);

/// Per-board scopedIds (`sourceId/boardId`) where thumbnails are force-blurred.
final nsfwBlurOverrideBoardsProvider =
    NotifierProvider<_PersistedValueNotifier<List<String>>, List<String>>(
      () => _PersistedValueNotifier<List<String>>(
        key: 'orbixa_nsfw_blur_boards',
        defaultValue: const [],
        read: (prefs, k) => prefs.getStringList(k),
        write: (prefs, k, v) => prefs.setStringList(k, v),
      ),
    );

/// Auto-dim duplicate/reposted reaction images within a thread using dHash.
final dimDuplicatesInThreadProvider = _persistedBoolProvider(
  'orbixa_dim_duplicates_in_thread',
  true,
);

class FilterRulesNotifier extends Notifier<List<FilterRuleRecord>> {
  @override
  List<FilterRuleRecord> build() {
    return ref.watch(databaseProvider).getFilterRules();
  }

  void addRule({
    required String pattern,
    required String kind,
    bool dimOnly = true,
  }) {
    final trimmed = pattern.trim();
    if (trimmed.isEmpty) return;
    final db = ref.read(databaseProvider);
    final rule = FilterRuleRecord(
      id: 'rule:${DateTime.now().microsecondsSinceEpoch}',
      pattern: trimmed,
      kind: kind,
      dimOnly: dimOnly,
      enabled: true,
      createdAt: DateTime.now(),
    );
    db.upsertFilterRule(rule);
    state = db.getFilterRules();
  }

  void toggleEnabled(FilterRuleRecord rule) {
    final db = ref.read(databaseProvider);
    db.upsertFilterRule(rule.copyWith(enabled: !rule.enabled));
    state = db.getFilterRules();
  }

  void toggleDimOnly(FilterRuleRecord rule) {
    final db = ref.read(databaseProvider);
    db.upsertFilterRule(rule.copyWith(dimOnly: !rule.dimOnly));
    state = db.getFilterRules();
  }

  void removeRule(String id) {
    final db = ref.read(databaseProvider);
    db.deleteFilterRule(id);
    state = db.getFilterRules();
  }
}

final filterRulesProvider =
    NotifierProvider<FilterRulesNotifier, List<FilterRuleRecord>>(
      FilterRulesNotifier.new,
    );

// --- Unified Roadmap Phase 3: Curation, Network Resilience & Ergonomics ---

/// Ordered external archive endpoints used when a live thread 404s.
final archiveFallbackChainProvider =
    NotifierProvider<_PersistedValueNotifier<List<String>>, List<String>>(
      () => _PersistedValueNotifier<List<String>>(
        key: 'orbixa_archive_fallback_chain',
        defaultValue: const [
          'https://desuarchive.org',
          'https://archive.4plebs.org',
          'https://warosu.org',
        ],
        read: (prefs, k) => prefs.getStringList(k),
        write: (prefs, k, v) => prefs.setStringList(k, v),
      ),
    );

/// Metered connection & download concurrency limits.
final maxConcurrentDownloadsProvider = _persistedIntProvider(
  'orbixa_max_concurrent_downloads',
  3,
);
final wifiOnlyArchivingProvider = _persistedBoolProvider(
  'orbixa_wifi_only_archiving',
  false,
);
final thumbnailsOnlyOnCellularProvider = _persistedBoolProvider(
  'orbixa_thumbnails_only_cellular',
  false,
);

/// DNS-over-HTTPS (encrypted DNS) settings.
///
/// When enabled, hostname lookups for API/media pinning use DoH against a
/// hardcoded resolver IP (no plaintext DNS bootstrap). SSRF checks and DNS
/// IP pinning still run on the answers.
final encryptedDnsEnabledProvider = _persistedBoolProvider(
  'orbixa_encrypted_dns_enabled',
  true,
);
final encryptedDnsFallbackProvider = _persistedBoolProvider(
  'orbixa_encrypted_dns_fallback',
  true,
);
final encryptedDnsProviderIdProvider =
    NotifierProvider<_PersistedValueNotifier<String>, String>(
      () => _PersistedValueNotifier<String>(
        key: 'orbixa_encrypted_dns_provider',
        defaultValue: EncryptedDnsProvider.cloudflare.id,
        read: (prefs, k) => prefs.getString(k),
        write: (prefs, k, v) => prefs.setString(k, v),
      ),
    );

/// Keeps [EncryptedDnsResolver.shared] in sync with Settings. Watch from the
/// app shell so toggles apply without restarting.
final encryptedDnsSyncProvider = Provider<EncryptedDnsResolver>((ref) {
  final enabled = ref.watch(encryptedDnsEnabledProvider);
  final providerId = ref.watch(encryptedDnsProviderIdProvider);
  final fallback = ref.watch(encryptedDnsFallbackProvider);
  final provider =
      EncryptedDnsProvider.tryParse(providerId) ??
      EncryptedDnsProvider.cloudflare;
  final resolver = EncryptedDnsResolver.shared;
  resolver.configure(
    enabled: enabled,
    provider: provider,
    fallbackToSystem: fallback,
  );
  OrbixaHttpCoordinator.shared.dnsResolver = resolver;
  return resolver;
});

/// Built-in HTTP/SOCKS5 proxy settings.
final proxyEnabledProvider = _persistedBoolProvider(
  'orbixa_proxy_enabled',
  false,
);
final proxyTypeProvider =
    NotifierProvider<_PersistedValueNotifier<String>, String>(
      () => _PersistedValueNotifier<String>(
        key: 'orbixa_proxy_type',
        defaultValue: 'http',
        read: (prefs, k) => prefs.getString(k),
        write: (prefs, k, v) => prefs.setString(k, v),
      ),
    );
final proxyHostProvider =
    NotifierProvider<_PersistedValueNotifier<String>, String>(
      () => _PersistedValueNotifier<String>(
        key: 'orbixa_proxy_host',
        defaultValue: '',
        read: (prefs, k) => prefs.getString(k),
        write: (prefs, k, v) => prefs.setString(k, v),
      ),
    );
final proxyPortProvider = _persistedIntProvider('orbixa_proxy_port', 8080);

/// Per-board layout profiles (`sourceId:boardId` -> `'masonry'` | `'compact'`).
final boardLayoutProfilesProvider =
    NotifierProvider<
      _PersistedValueNotifier<Map<String, String>>,
      Map<String, String>
    >(
      () => _PersistedValueNotifier<Map<String, String>>(
        key: 'orbixa_board_layout_profiles',
        defaultValue: const <String, String>{},
        read: (prefs, k) {
          final raw = prefs.getString(k);
          if (raw == null || raw.isEmpty) return null;
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            return decoded.map((key, val) => MapEntry('$key', '$val'));
          }
          return null;
        },
        write: (prefs, k, v) => prefs.setString(k, jsonEncode(v)),
      ),
    );

/// Media playback & decoding controls.
final videoAutoLoopProvider = _persistedBoolProvider(
  'orbixa_video_auto_loop',
  true,
);

/// When on, a finished video advances to the next video without a tap.
final sploogeModeProvider = _persistedBoolProvider(
  'orbixa_splooge_mode',
  false,
);
final videoHardwareDecodeProvider = _persistedBoolProvider(
  'orbixa_video_hw_decode',
  true,
);
final animatedCatalogThumbnailsProvider = _persistedBoolProvider(
  'orbixa_animated_catalog_thumbs',
  true,
);

const Map<String, String> kDefaultKeybindings = <String, String>{
  'nextPost': 'j',
  'prevPost': 'k',
  'previewMedia': 'space',
  'pinMedia': 'p',
  'archiveThread': 'a',
  'search': '/',
};

final customKeybindingsProvider =
    NotifierProvider<
      _PersistedValueNotifier<Map<String, String>>,
      Map<String, String>
    >(
      () => _PersistedValueNotifier<Map<String, String>>(
        key: 'orbixa_custom_keybindings',
        defaultValue: kDefaultKeybindings,
        read: (prefs, k) {
          final raw = prefs.getString(k);
          if (raw == null || raw.isEmpty) return null;
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            return {
              ...kDefaultKeybindings,
              ...decoded.map((key, val) => MapEntry('$key', '$val')),
            };
          }
          return null;
        },
        write: (prefs, k, v) => prefs.setString(k, jsonEncode(v)),
      ),
    );

/// Mobile swipe gesture actions on catalog cards (`'archive'` | `'hide'` | `'favorite'` | `'none'`).
final catalogSwipeLeftActionProvider =
    NotifierProvider<_PersistedValueNotifier<String>, String>(
      () => _PersistedValueNotifier<String>(
        key: 'orbixa_swipe_left_action',
        defaultValue: 'archive',
        read: (prefs, k) => prefs.getString(k),
        write: (prefs, k, v) => prefs.setString(k, v),
      ),
    );

final catalogSwipeRightActionProvider =
    NotifierProvider<_PersistedValueNotifier<String>, String>(
      () => _PersistedValueNotifier<String>(
        key: 'orbixa_swipe_right_action',
        defaultValue: 'hide',
        read: (prefs, k) => prefs.getString(k),
        write: (prefs, k, v) => prefs.setString(k, v),
      ),
    );

NotifierProvider<_PersistedValueNotifier<String>, String>
_persistedStringProvider(String key, String defaultValue) =>
    NotifierProvider<_PersistedValueNotifier<String>, String>(
      () => _PersistedValueNotifier<String>(
        key: key,
        defaultValue: defaultValue,
        read: (prefs, k) => prefs.getString(k),
        write: (prefs, k, v) => prefs.setString(k, v),
      ),
    );

/// Which hand holds the iPad. `right` puts the rail and thumb dock on the right.
final tabletHoldingHandProvider = _persistedStringProvider(
  'orbixa_tablet_holding_hand',
  'right',
);

/// Apple Pencil hover cards over threads and media.
final pencilHoverPreviewProvider = _persistedBoolProvider(
  'orbixa_pencil_hover_preview',
  true,
);

/// Squeeze action: `palette`, `bookmark`, `mediaOnly`, or `refresh`.
final pencilSqueezeActionProvider = _persistedStringProvider(
  'orbixa_pencil_squeeze_action',
  'palette',
);

/// Double-tap action: `mediaOnly`, `bookmark`, `nextMedia`, or `jumpTop`.
final pencilDoubleTapActionProvider = _persistedStringProvider(
  'orbixa_pencil_double_tap_action',
  'mediaOnly',
);

/// Barrel roll turns the open image in the media viewer.
final pencilBarrelRollProvider = _persistedBoolProvider(
  'orbixa_pencil_barrel_roll',
  true,
);

final pencilHapticsProvider = _persistedBoolProvider(
  'orbixa_pencil_haptics',
  true,
);

/// Incremented by the thumb dock and Pencil actions. The open thread obeys it.
final threadCommandProvider = StateProvider<String>((ref) => '');

/// Bumped whenever a thread command is issued, so the same command can repeat.
final threadCommandTickProvider = StateProvider<int>((ref) => 0);

/// Latest Pencil hover, or null when the Pencil is away from the glass.
final pencilHoverProvider = StateProvider<PencilEvent?>((ref) => null);

/// Title of the thread under the Pencil, or null when none is hovered.
final pencilHoverThreadProvider = StateProvider<String?>((ref) => null);

/// Media viewer rotation from Pencil barrel roll, in radians.
final pencilMediaRollProvider = StateProvider<double>((ref) => 0);

/// First-time coach-mark keys already seen/dismissed by the user.
final seenCoachMarksProvider =
    NotifierProvider<_PersistedValueNotifier<List<String>>, List<String>>(
      () => _PersistedValueNotifier<List<String>>(
        key: 'orbixa_seen_coach_marks',
        defaultValue: const <String>[],
        read: (prefs, k) => prefs.getStringList(k),
        write: (prefs, k, v) => prefs.setStringList(k, v),
      ),
    );

/// Incremented when tapping the phone Home header mark to scroll to top.
final homeScrollToTopProvider = StateProvider<int>((ref) => 0);

/// Incremented when tapping the thread title / Post header to scroll to top
/// or return to the prior reading position after jumping to new replies.
final threadHeaderTapProvider = StateProvider<int>((ref) => 0);

/// Requests SearchPane to focus its search field when opened from Home.
final searchFocusRequestProvider = StateProvider<bool>((ref) => false);

/// Marks that the current thread was opened from History or Saved so ThreadPane
/// can offer a Continue pill to resume the saved reading position.
final threadResumedFromSavedOrHistoryProvider = StateProvider<bool>(
  (ref) => false,
);

/// Active privacy switch key (`'stealth'`, `'zero_trace'`, `'offline'`) to
/// highlight when opening the drawer from the header privacy icon.
final drawerFocusSwitchProvider = StateProvider<String?>((ref) => null);

/// Reading text scale factor separate from system text scale (0.85 - 1.35).
final readingTextScaleProvider =
    NotifierProvider<_PersistedValueNotifier<double>, double>(
      () => _PersistedValueNotifier<double>(
        key: 'orbixa_reading_text_scale',
        defaultValue: 1.0,
        read: (prefs, k) => prefs.getDouble(k),
        write: (prefs, k, v) => prefs.setDouble(k, v),
      ),
    );

/// Post spacing mode (`'comfortable'` or `'compact'`).
final postSpacingModeProvider =
    NotifierProvider<_PersistedValueNotifier<String>, String>(
      () => _PersistedValueNotifier<String>(
        key: 'orbixa_post_spacing_mode',
        defaultValue: 'comfortable',
        read: (prefs, k) => prefs.getString(k),
        write: (prefs, k, v) => prefs.setString(k, v),
      ),
    );
