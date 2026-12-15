import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import '../features/discovery/discovery_service.dart';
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

final diskMediaCacheProvider = Provider<DiskMediaCache>((ref) {
  return DiskMediaCache(cacheDirectory: ref.watch(cacheDirectoryProvider));
});

final videoPlaybackRegistryProvider = Provider<VideoPlaybackRegistry>((ref) {
  return VideoPlaybackRegistry();
});

final pluginRegistryProvider = Provider<PluginRegistry>((ref) {
  final registry = PluginRegistry();
  registry.registerAdapter(FourChanAdapter());
  registry.registerAdapter(VichanAdapter());
  registry.registerAdapter(LynxchanAdapter());
  registry.registerAdapter(FutabaAdapter());
  registry.registerAdapter(TextboardAdapter());
  registry.registerArchiveAdapter(FoolFuukaArchiveAdapter());
  return registry;
});

final discoveryServiceProvider = Provider<DiscoveryService>((ref) {
  return DiscoveryService(
    database: ref.watch(databaseProvider),
    registry: ref.watch(pluginRegistryProvider),
  );
});

final boardThreadServiceProvider = Provider<BoardThreadService>((ref) {
  return BoardThreadService(
    database: ref.watch(databaseProvider),
    registry: ref.watch(pluginRegistryProvider),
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
}

final downloadLocationProvider =
    NotifierProvider<DownloadLocationController, DownloadLocation?>(
      DownloadLocationController.new,
    );

final downloadServiceProvider = Provider<DownloadService>((ref) {
  return DownloadService(
    database: ref.watch(databaseProvider),
    downloadsDirectory: ref.watch(downloadsDirectoryProvider),
    onFileCompleted: (localPath, filename, mimeType) async {
      final location = ref.read(downloadLocationProvider);
      if (location == null) return;
      await ref
          .read(platformBridgeProvider)
          .saveToCustomLocation(
            localPath: localPath,
            filename: filename,
            mimeType: mimeType,
            destinationUri: location.uri,
          );
    },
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
    if (sources.isEmpty) return null;
    final savedId = ref
        .watch(sharedPreferencesProvider)
        ?.getString(_prefSelectedSourceKey);
    return sources.firstWhere(
      (s) => s.id == (savedId ?? 'fourchan'),
      orElse: () => sources.firstWhere(
        (s) => s.id == 'fourchan',
        orElse: () => sources.first,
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

class ThreadScrollPositionsNotifier extends Notifier<Map<String, double>> {
  static const int _maxEntries = 200;

  @override
  Map<String, double> build() {
    final raw = ref
        .watch(sharedPreferencesProvider)
        ?.getString(_prefThreadScrollOffsetsKey);
    if (raw == null || raw.isEmpty) return const <String, double>{};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map(
        (key, value) => MapEntry(key, (value as num).toDouble()),
      );
    } catch (_) {
      return const <String, double>{};
    }
  }

  double getOffset(String scopedId) => state[scopedId] ?? 0.0;

  void saveOffset(String scopedId, double offset) {
    final clamped = offset < 0 ? 0.0 : offset;
    final updated = Map<String, double>.from(state);
    updated.remove(scopedId);
    updated[scopedId] = clamped;
    while (updated.length > _maxEntries) {
      updated.remove(updated.keys.first);
    }
    state = Map.unmodifiable(updated);
    ref
        .read(sharedPreferencesProvider)
        ?.setString(_prefThreadScrollOffsetsKey, jsonEncode(updated));
  }
}

final threadScrollPositionsProvider =
    NotifierProvider<ThreadScrollPositionsNotifier, Map<String, double>>(
      ThreadScrollPositionsNotifier.new,
    );

final catalogFilterProvider = StateProvider<String>((ref) => '');

class _PersistedBoolNotifier extends Notifier<bool> {
  _PersistedBoolNotifier(this._key, this._defaultValue);

  final String _key;
  final bool _defaultValue;

  @override
  bool build() =>
      ref.watch(sharedPreferencesProvider)?.getBool(_key) ?? _defaultValue;

  @override
  set state(bool value) {
    super.state = value;
    ref.read(sharedPreferencesProvider)?.setBool(_key, value);
  }
}

final showNsfwBoardsProvider = NotifierProvider<_PersistedBoolNotifier, bool>(
  () => _PersistedBoolNotifier(_prefShowNsfwKey, true),
);

final archivesEnabledProvider = NotifierProvider<_PersistedBoolNotifier, bool>(
  () => _PersistedBoolNotifier(_prefArchivesEnabledKey, false),
);

const String _prefBrowserAdblockKey = 'orbixa_browser_adblock_enabled';
const String _prefBrowserLastUrlKey = 'orbixa_browser_last_url';
const String _prefBrowserScrollOffsetsKey = 'orbixa_browser_scroll_offsets';
const String _prefBrowserBookmarksKey = 'orbixa_browser_bookmarks';
const String _prefBrowserHistoryKey = 'orbixa_browser_history';

final browserAdblockEnabledProvider =
    NotifierProvider<_PersistedBoolNotifier, bool>(
      () => _PersistedBoolNotifier(_prefBrowserAdblockKey, true),
    );

class _PersistedNullableStringNotifier extends Notifier<String?> {
  _PersistedNullableStringNotifier(this._key);

  final String _key;

  @override
  String? build() => ref.watch(sharedPreferencesProvider)?.getString(_key);

  @override
  set state(String? value) {
    super.state = value;
    final prefs = ref.read(sharedPreferencesProvider);
    if (prefs == null) return;
    if (value == null || value.isEmpty) {
      prefs.remove(_key);
    } else {
      prefs.setString(_key, value);
    }
  }
}

final browserLastUrlProvider =
    NotifierProvider<_PersistedNullableStringNotifier, String?>(
      () => _PersistedNullableStringNotifier(_prefBrowserLastUrlKey),
    );

class BrowserScrollPositionsNotifier extends Notifier<Map<String, int>> {
  static const int _maxEntries = 200;

  @override
  Map<String, int> build() {
    final raw = ref
        .watch(sharedPreferencesProvider)
        ?.getString(_prefBrowserScrollOffsetsKey);
    if (raw == null || raw.isEmpty) return const <String, int>{};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map((key, value) => MapEntry(key, (value as num).toInt()));
    } catch (_) {
      return const <String, int>{};
    }
  }

  int getScrollY(String url) => state[url] ?? 0;

  void saveScrollY(String url, int scrollY) {
    final clamped = scrollY < 0 ? 0 : scrollY;
    final updated = Map<String, int>.from(state);
    updated.remove(url);
    updated[url] = clamped;
    while (updated.length > _maxEntries) {
      updated.remove(updated.keys.first);
    }
    state = Map.unmodifiable(updated);
    ref
        .read(sharedPreferencesProvider)
        ?.setString(_prefBrowserScrollOffsetsKey, jsonEncode(updated));
  }

  void clear() {
    state = const <String, int>{};
    ref.read(sharedPreferencesProvider)?.remove(_prefBrowserScrollOffsetsKey);
  }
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

final usePagedBoardViewProvider = StateProvider<bool>((ref) => false);
final boardPageNumberProvider = StateProvider<int>((ref) => 1);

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

final threadAutoRefreshProvider = StateProvider<bool>((ref) => false);

class _PersistedDoubleNotifier extends Notifier<double> {
  _PersistedDoubleNotifier(this._key, this._defaultValue);

  final String _key;
  final double _defaultValue;

  @override
  double build() =>
      ref.watch(sharedPreferencesProvider)?.getDouble(_key) ?? _defaultValue;

  @override
  set state(double value) {
    super.state = value;
    ref.read(sharedPreferencesProvider)?.setDouble(_key, value);
  }
}

final tabletLeftPanelWidthProvider =
    NotifierProvider<_PersistedDoubleNotifier, double>(
      () => _PersistedDoubleNotifier('orbixa_tablet_left_width', 280.0),
    );

final tabletCenterPanelWidthProvider =
    NotifierProvider<_PersistedDoubleNotifier, double>(
      () => _PersistedDoubleNotifier('orbixa_tablet_center_width', 360.0),
    );

final tabletLeftCollapsedProvider =
    NotifierProvider<_PersistedBoolNotifier, bool>(
      () => _PersistedBoolNotifier('orbixa_tablet_left_collapsed', false),
    );

final tabletCatalogCollapsedProvider =
    NotifierProvider<_PersistedBoolNotifier, bool>(
      () => _PersistedBoolNotifier('orbixa_tablet_catalog_collapsed', false),
    );

enum CatalogCardStyle { compact, fullHeightMedia }

class _PersistedCatalogCardStyleNotifier extends Notifier<CatalogCardStyle> {
  @override
  CatalogCardStyle build() {
    final saved = ref
        .watch(sharedPreferencesProvider)
        ?.getString(_prefCatalogCardStyleKey);
    return saved == CatalogCardStyle.fullHeightMedia.name
        ? CatalogCardStyle.fullHeightMedia
        : CatalogCardStyle.compact;
  }

  @override
  set state(CatalogCardStyle value) {
    super.state = value;
    ref
        .read(sharedPreferencesProvider)
        ?.setString(_prefCatalogCardStyleKey, value.name);
  }
}

final catalogCardStyleProvider =
    NotifierProvider<_PersistedCatalogCardStyleNotifier, CatalogCardStyle>(
      _PersistedCatalogCardStyleNotifier.new,
    );

/// Metadata indicating that a view is currently displaying SQLite cached data
/// because the live network fetch failed.
class CacheNotice {
  const CacheNotice({required this.cachedAt, required this.liveError});

  final DateTime cachedAt;
  final OrbixaUserError liveError;
}

String boardsCacheKey(String sourceId) => 'boards:$sourceId';
String catalogCacheKey(String sourceId, String boardId) =>
    'catalog:$sourceId:$boardId';
String threadCacheKey(String sourceId, String boardId, String threadId) =>
    'thread:$sourceId:$boardId:$threadId';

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
      liveError: describeOrbixaError(
        result.liveError ?? StateError('Offline'),
        resource: resource,
      ),
    );
    ref.read(cacheNoticesProvider.notifier).state = {...current, key: notice};
  } else if (current.containsKey(key)) {
    final updated = Map<String, CacheNotice>.from(current)..remove(key);
    ref.read(cacheNoticesProvider.notifier).state = updated;
  }
}

final boardsProvider = FutureProvider<List<Board>>((ref) async {
  final source = ref.watch(selectedSourceProvider);
  if (source == null) return const <Board>[];
  final result = await ref
      .read(boardThreadServiceProvider)
      .loadBoardsWithMeta(source);
  _updateCacheNotice(ref, boardsCacheKey(source.id), result, 'boards');
  return result.data;
});

final starredBoardsProvider = Provider<List<Favorite>>((ref) {
  final favorites = ref.watch(favoritesListProvider);
  return favorites.where((f) => f.kind == FavoriteKind.board).toList();
});

final catalogProvider = FutureProvider<List<Thread>>((ref) async {
  final source = ref.watch(selectedSourceProvider);
  final board = ref.watch(selectedBoardProvider);
  if (source == null || board == null) return const <Thread>[];
  final result = await ref
      .read(boardThreadServiceProvider)
      .loadCatalogWithMeta(source, board);
  _updateCacheNotice(
    ref,
    catalogCacheKey(source.id, board.boardId),
    result,
    'catalog',
  );
  return result.data;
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
  });

  final List<Thread> threads;
  final List<StarredBoardFailure> failures;
  final int totalBoards;

  bool get hasFailures => failures.isNotEmpty;
  bool get allFailed => totalBoards > 0 && failures.length >= totalBoards;
}

final starredCatalogProvider = FutureProvider<StarredCatalogResult>((
  ref,
) async {
  final starred = ref.watch(starredBoardsProvider);
  if (starred.isEmpty) {
    return const StarredCatalogResult(threads: <Thread>[]);
  }

  final sourcesById = {for (final s in ref.watch(sourcesProvider)) s.id: s};
  final service = ref.read(boardThreadServiceProvider);

  final results = await Future.wait(
    starred.map((fav) async {
      final source = sourcesById[fav.sourceId];
      if (source == null) {
        return (
          threads: const <Thread>[],
          failure: StarredBoardFailure(
            sourceId: fav.sourceId,
            boardId: fav.boardId,
            title: fav.title,
            error: StateError('Source "${fav.sourceId}" is not configured.'),
          ),
        );
      }
      final board = Board(
        sourceId: fav.sourceId,
        boardId: fav.boardId,
        title: fav.title,
      );
      try {
        final threads = await service.loadCatalog(source, board);
        return (threads: threads, failure: null);
      } catch (e) {
        return (
          threads: const <Thread>[],
          failure: StarredBoardFailure(
            sourceId: fav.sourceId,
            boardId: fav.boardId,
            title: fav.title,
            error: e,
          ),
        );
      }
    }),
  );

  final merged = <Thread>[];
  final failures = <StarredBoardFailure>[];
  final seen = <String>{};
  for (final entry in results) {
    final failure = entry.failure;
    if (failure != null) {
      failures.add(failure);
    }
    for (final thread in entry.threads) {
      if (seen.add(thread.scopedId)) {
        merged.add(thread);
      }
    }
  }
  merged.sort((a, b) {
    final aTime = a.lastModified ?? a.opPost.timestamp;
    final bTime = b.lastModified ?? b.opPost.timestamp;
    return bTime.compareTo(aTime);
  });
  return StarredCatalogResult(
    threads: merged,
    failures: failures,
    totalBoards: starred.length,
  );
});

final boardPageProvider = FutureProvider<BoardPage?>((ref) async {
  final source = ref.watch(selectedSourceProvider);
  final board = ref.watch(selectedBoardProvider);
  final page = ref.watch(boardPageNumberProvider);
  if (source == null || board == null) return null;
  return ref
      .read(boardThreadServiceProvider)
      .loadBoardPage(source, board, page);
});

final activeThreadProvider = FutureProvider<Thread?>((ref) async {
  final summary = ref.watch(selectedThreadSummaryProvider);
  if (summary == null) return null;
  final sourcesById = {for (final s in ref.watch(sourcesProvider)) s.id: s};
  final source =
      sourcesById[summary.sourceId] ?? ref.watch(selectedSourceProvider);
  if (source == null) return null;
  final selectedBoard = ref.watch(selectedBoardProvider);
  final board =
      (selectedBoard != null &&
          selectedBoard.sourceId == summary.sourceId &&
          selectedBoard.boardId == summary.boardId)
      ? selectedBoard
      : Board(
          sourceId: summary.sourceId,
          boardId: summary.boardId,
          title: summary.boardId,
        );
  final result = await ref
      .read(boardThreadServiceProvider)
      .loadThreadWithMeta(source, board, summary.threadId);
  _updateCacheNotice(
    ref,
    threadCacheKey(source.id, board.boardId, summary.threadId),
    result,
    'thread',
  );
  return result.data;
});

final downloadsListProvider = StateProvider<List<Download>>((ref) {
  return ref.read(downloadServiceProvider).getQueue();
});

final archiveSnapshotsProvider = StateProvider<List<ArchiveSnapshot>>((ref) {
  return ref.read(archiveServiceProvider).getLocalSnapshots();
});

final favoritesListProvider = StateProvider<List<Favorite>>((ref) {
  return ref.read(databaseProvider).getFavorites();
});

final mediaFilesProvider = StateProvider<List<MediaFile>>((ref) {
  return ref.read(databaseProvider).getMediaFiles();
});
