import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import '../features/discovery/discovery_service.dart';
import '../features/media/video_playback_controller.dart';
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

final downloadServiceProvider = Provider<DownloadService>((ref) {
  return DownloadService(
    database: ref.watch(databaseProvider),
    downloadsDirectory: ref.watch(downloadsDirectoryProvider),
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

final selectedSourceProvider = StateProvider<ImageboardSource?>((ref) {
  final sources = ref.watch(sourcesProvider);
  if (sources.isEmpty) return null;
  return sources.firstWhere(
    (s) => s.id == 'fourchan',
    orElse: () => sources.first,
  );
});

final selectedBoardProvider = StateProvider<Board?>((ref) => null);
final selectedThreadSummaryProvider = StateProvider<Thread?>((ref) => null);
final catalogFilterProvider = StateProvider<String>((ref) => '');
final showNsfwBoardsProvider = StateProvider<bool>((ref) => true);
final usePagedBoardViewProvider = StateProvider<bool>((ref) => false);
final boardPageNumberProvider = StateProvider<int>((ref) => 1);
final mutedKeywordsProvider = StateProvider<List<String>>((ref) => const []);

enum CatalogCardStyle { compact, fullHeightMedia }

final catalogCardStyleProvider = StateProvider<CatalogCardStyle>(
  (ref) => CatalogCardStyle.compact,
);

final boardsProvider = FutureProvider<List<Board>>((ref) async {
  final source = ref.watch(selectedSourceProvider);
  if (source == null) return const <Board>[];
  return ref.read(boardThreadServiceProvider).loadBoards(source);
});

final starredBoardsProvider = Provider<List<Favorite>>((ref) {
  final favorites = ref.watch(favoritesListProvider);
  return favorites.where((f) => f.kind == FavoriteKind.board).toList();
});

final catalogProvider = FutureProvider<List<Thread>>((ref) async {
  final source = ref.watch(selectedSourceProvider);
  final board = ref.watch(selectedBoardProvider);
  if (source == null || board == null) return const <Thread>[];
  return ref.read(boardThreadServiceProvider).loadCatalog(source, board);
});

final starredCatalogProvider = FutureProvider<List<Thread>>((ref) async {
  final starred = ref.watch(starredBoardsProvider);
  if (starred.isEmpty) return const <Thread>[];

  final sourcesById = {for (final s in ref.watch(sourcesProvider)) s.id: s};
  final service = ref.read(boardThreadServiceProvider);

  final results = await Future.wait(
    starred.map((fav) async {
      final source = sourcesById[fav.sourceId];
      if (source == null) return const <Thread>[];
      final board = Board(
        sourceId: fav.sourceId,
        boardId: fav.boardId,
        title: fav.title,
      );
      try {
        return await service.loadCatalog(source, board);
      } catch (_) {
        return const <Thread>[];
      }
    }),
  );

  final merged = <Thread>[];
  final seen = <String>{};
  for (final list in results) {
    for (final thread in list) {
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
  return merged;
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
  return ref
      .read(boardThreadServiceProvider)
      .loadThread(source, board, summary.threadId);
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
