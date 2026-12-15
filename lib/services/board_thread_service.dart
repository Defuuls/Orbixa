import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import '../core/errors/orbixa_error.dart';
import '../core/networking/app_http_client.dart';
import '../plugins/registry/plugin_registry.dart';

/// Result of a fetch that may transparently fall back to SQLite cache on
/// degraded/offline networks while remaining honest about data age.
class CachedFetchResult<T> {
  const CachedFetchResult({
    required this.data,
    required this.fetchedAt,
    this.isFromCache = false,
    this.liveError,
  });

  final T data;
  final DateTime fetchedAt;
  final bool isFromCache;
  final Object? liveError;
}

/// Application service for boards, catalogs, threads, FTS5 indexing, offline
/// cache fallback, and browsing history.
class BoardThreadService {
  BoardThreadService({
    required OrbixaDatabase database,
    required PluginRegistry registry,
    PluginHttpClient Function(Plugin plugin, String baseUrl)? clientFactory,
  }) : _db = database,
       _registry = registry,
       _clientFactory =
           clientFactory ??
           ((plugin, baseUrl) =>
               AppPluginHttpClient(plugin: plugin, sourceBaseUrl: baseUrl));

  final OrbixaDatabase _db;
  final PluginRegistry _registry;
  final PluginHttpClient Function(Plugin plugin, String baseUrl) _clientFactory;
  final Map<String, DateTime> _cachedAtByKey = <String, DateTime>{};

  ImageboardAdapter _requireAdapter(ImageboardSource source) {
    final adapter = _registry.getAdapter(source.pluginId);
    if (adapter == null) {
      throw PluginException(
        'Plugin ${source.pluginId} is disabled or missing.',
      );
    }
    return adapter;
  }

  Future<CachedFetchResult<List<Board>>> loadBoardsWithMeta(
    ImageboardSource source,
  ) async {
    final cacheKey = 'boards:${source.id}';
    final adapter = _registry.getAdapter(source.pluginId);
    if (adapter == null) {
      final cached = _db.getBoardsForSource(source.id);
      return CachedFetchResult<List<Board>>(
        data: cached,
        fetchedAt: _cachedAtByKey[cacheKey] ?? DateTime.now(),
        isFromCache: cached.isNotEmpty,
      );
    }
    try {
      final boards = await adapter.getBoards(
        source,
        _clientFactory(adapter.metadata, source.baseUrl),
      );
      _db.upsertBoards(boards);
      final now = DateTime.now();
      _cachedAtByKey[cacheKey] = now;
      return CachedFetchResult<List<Board>>(data: boards, fetchedAt: now);
    } catch (e, st) {
      logOrbixaError('BoardThreadService.loadBoards(${source.id})', e, st);
      final cached = _db.getBoardsForSource(source.id);
      if (cached.isNotEmpty) {
        return CachedFetchResult<List<Board>>(
          data: cached,
          fetchedAt: _cachedAtByKey[cacheKey] ?? DateTime.now(),
          isFromCache: true,
          liveError: e,
        );
      }
      rethrow;
    }
  }

  Future<List<Board>> loadBoards(ImageboardSource source) async {
    return (await loadBoardsWithMeta(source)).data;
  }

  Future<CachedFetchResult<List<Thread>>> loadCatalogWithMeta(
    ImageboardSource source,
    Board board,
  ) async {
    final cacheKey = 'catalog:${source.id}:${board.boardId}';
    final adapter = _requireAdapter(source);
    try {
      final threads = await adapter.getCatalog(
        source,
        board,
        _clientFactory(adapter.metadata, source.baseUrl),
      );
      _db.cacheCatalog(threads);
      final now = DateTime.now();
      _cachedAtByKey[cacheKey] = now;
      return CachedFetchResult<List<Thread>>(data: threads, fetchedAt: now);
    } catch (e, st) {
      logOrbixaError(
        'BoardThreadService.loadCatalog(${source.id}/${board.boardId})',
        e,
        st,
      );
      final userError = describeOrbixaError(e, resource: 'catalog');
      if (userError.kind != OrbixaErrorKind.notFound &&
          userError.kind != OrbixaErrorKind.securityBlocked) {
        final cached = _db.getCachedCatalog(source.id, board.boardId);
        if (cached.isNotEmpty) {
          final fallbackTime =
              _cachedAtByKey[cacheKey] ??
              cached.first.lastModified ??
              cached.first.opPost.timestamp;
          return CachedFetchResult<List<Thread>>(
            data: cached,
            fetchedAt: fallbackTime,
            isFromCache: true,
            liveError: e,
          );
        }
      }
      rethrow;
    }
  }

  Future<List<Thread>> loadCatalog(ImageboardSource source, Board board) async {
    return (await loadCatalogWithMeta(source, board)).data;
  }

  Future<BoardPage> loadBoardPage(
    ImageboardSource source,
    Board board,
    int page,
  ) async {
    final adapter = _requireAdapter(source);
    final boardPage = await adapter.getBoardPage(
      source,
      board,
      page,
      _clientFactory(adapter.metadata, source.baseUrl),
    );
    _db.cacheCatalog(boardPage.threads);
    return boardPage;
  }

  Future<CachedFetchResult<Thread>> loadThreadWithMeta(
    ImageboardSource source,
    Board board,
    String threadId,
  ) async {
    final cacheKey = 'thread:${source.id}:${board.boardId}:$threadId';
    final adapter = _requireAdapter(source);
    try {
      final thread = await adapter.getThread(
        source,
        board,
        threadId,
        _clientFactory(adapter.metadata, source.baseUrl),
      );
      _db.cacheThread(thread);
      final now = DateTime.now();
      _cachedAtByKey[cacheKey] = now;
      _db.recordHistory(
        BrowsingHistory(
          id: '${source.id}:${board.boardId}:$threadId',
          sourceId: source.id,
          boardId: board.boardId,
          threadId: threadId,
          title: thread.displayTitle,
          visitedAt: now,
          lastReadPostId: thread.posts.isNotEmpty
              ? thread.posts.last.postId
              : null,
        ),
      );
      return CachedFetchResult<Thread>(data: thread, fetchedAt: now);
    } catch (e, st) {
      logOrbixaError(
        'BoardThreadService.loadThread(${source.id}/${board.boardId}/$threadId)',
        e,
        st,
      );
      // Never silently mask a pruned/404 thread or security block as cached
      // live data — let ThreadPane show explicit recovery actions instead.
      final userError = describeOrbixaError(e, resource: 'thread');
      if (userError.kind != OrbixaErrorKind.notFound &&
          userError.kind != OrbixaErrorKind.securityBlocked) {
        final cached = _db.getCachedThread(source.id, board.boardId, threadId);
        if (cached != null) {
          final fallbackTime =
              _cachedAtByKey[cacheKey] ??
              cached.lastModified ??
              cached.opPost.timestamp;
          return CachedFetchResult<Thread>(
            data: cached,
            fetchedAt: fallbackTime,
            isFromCache: true,
            liveError: e,
          );
        }
      }
      rethrow;
    }
  }

  Future<Thread> loadThread(
    ImageboardSource source,
    Board board,
    String threadId,
  ) async {
    return (await loadThreadWithMeta(source, board, threadId)).data;
  }
}
