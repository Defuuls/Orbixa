import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import '../core/errors/orbixa_error.dart';
import '../core/networking/app_http_client.dart';
import '../plugins/built_in/html_utils.dart';
import '../plugins/registry/plugin_registry.dart';

/// Result of a fetch that may transparently fall back to SQLite cache on
/// degraded/offline networks while remaining honest about data age.
class CachedFetchResult<T> {
  const CachedFetchResult({
    required this.data,
    required this.fetchedAt,
    this.isFromCache = false,
    this.isRevalidating = false,
    this.liveError,
  });

  final T data;
  final DateTime fetchedAt;
  final bool isFromCache;

  /// True when cached rows were emitted before the live adapter call finished.
  final bool isRevalidating;
  final Object? liveError;
}

/// Application service for boards, catalogs, threads, FTS5 indexing, offline
/// cache fallback, and browsing history.
class BoardThreadService {
  BoardThreadService({
    required OrbixaDatabase database,
    required PluginRegistry registry,
    PluginHttpClient Function(Plugin plugin, String baseUrl)? clientFactory,
    this.isEphemeral,
    this.onHistoryRecorded,
    this.archiveFallbackUrls,
    this.fallbackThreadLoader,
  }) : _db = database,
       _registry = registry,
       _clientFactory =
           clientFactory ??
           ((plugin, baseUrl) =>
               AppPluginHttpClient(plugin: plugin, sourceBaseUrl: baseUrl));

  final OrbixaDatabase _db;
  final PluginRegistry _registry;
  final PluginHttpClient Function(Plugin plugin, String baseUrl) _clientFactory;
  final bool Function()? isEphemeral;

  /// Called after a thread was added to the reading history.
  final void Function()? onHistoryRecorded;
  final List<String> Function()? archiveFallbackUrls;
  final Future<Thread?> Function(
    ImageboardSource source,
    Board board,
    String threadId,
    String archiveBaseUrl,
  )?
  fallbackThreadLoader;
  final Map<String, DateTime> _cachedAtByKey = <String, DateTime>{};
  final Map<String, BoardPage> _boardPagesByKey = <String, BoardPage>{};

  /// Catalogs loaded from the site since the app started, the newest last.
  final Map<String, CachedFetchResult<List<Thread>>> _liveCatalogs = {};
  static const int _maxLiveCatalogs = 24;
  final Map<String, Future<CachedFetchResult<List<Thread>>>> _catalogsInFlight =
      {};

  PluginHttpClient _client(
    ImageboardAdapter adapter,
    ImageboardSource source, {
    required bool background,
  }) {
    final client = _clientFactory(adapter.metadata, source.baseUrl);
    return background && client is AppPluginHttpClient
        ? client.inBackground()
        : client;
  }

  ImageboardAdapter _requireAdapter(ImageboardSource source) {
    final adapter = _registry.getAdapter(source.pluginId);
    if (adapter == null) {
      throw PluginException(
        'Plugin ${source.pluginId} is disabled or missing.',
      );
    }
    return adapter;
  }

  String _boardsKey(String sourceId) => 'boards:$sourceId';
  String _catalogKey(String sourceId, String boardId) =>
      'catalog:$sourceId:$boardId';
  String _threadKey(String sourceId, String boardId, String threadId) =>
      'thread:$sourceId:$boardId:$threadId';
  String _boardPageKey(String sourceId, String boardId, int page) =>
      'boardpage:$sourceId:$boardId:$page';

  DateTime _catalogFetchedAt(String cacheKey, List<Thread> cached) {
    if (cached.isEmpty) return DateTime.now();
    return _cachedAtByKey[cacheKey] ??
        cached.first.lastModified ??
        cached.first.opPost.timestamp;
  }

  DateTime _threadFetchedAt(String cacheKey, Thread cached) {
    return _cachedAtByKey[cacheKey] ??
        cached.lastModified ??
        cached.opPost.timestamp;
  }

  CachedFetchResult<List<Board>>? peekBoards(ImageboardSource source) {
    final cached = _readableBoards(_db.getBoardsForSource(source.id));
    if (cached.isEmpty) return null;
    final cacheKey = _boardsKey(source.id);
    return CachedFetchResult<List<Board>>(
      data: cached,
      fetchedAt: _cachedAtByKey[cacheKey] ?? DateTime.now(),
      isFromCache: true,
      isRevalidating: true,
    );
  }

  /// Cached board rows can still hold HTML entities from older fetches.
  List<Board> _readableBoards(List<Board> boards) => [
    for (final board in boards)
      Board(
        sourceId: board.sourceId,
        boardId: board.boardId,
        title: PostHtmlUtils.htmlToPlainText(board.title),
        description: PostHtmlUtils.htmlToPlainText(board.description),
        isNsfw: board.isNsfw,
        pages: board.pages,
        threadsPerPage: board.threadsPerPage,
        supportsCatalog: board.supportsCatalog,
        supportsArchive: board.supportsArchive,
      ),
  ];

  CachedFetchResult<List<Thread>>? peekCatalog(
    ImageboardSource source,
    Board board,
  ) {
    final cached = _db.getCachedCatalog(source.id, board.boardId);
    if (cached.isEmpty) return null;
    final cacheKey = _catalogKey(source.id, board.boardId);
    return CachedFetchResult<List<Thread>>(
      data: cached,
      fetchedAt: _catalogFetchedAt(cacheKey, cached),
      isFromCache: true,
      isRevalidating: true,
    );
  }

  CachedFetchResult<Thread>? peekThread(
    String sourceId,
    String boardId,
    String threadId,
  ) {
    final cached = _db.getCachedThread(sourceId, boardId, threadId);
    if (cached == null) return null;
    final cacheKey = _threadKey(sourceId, boardId, threadId);
    return CachedFetchResult<Thread>(
      data: cached,
      fetchedAt: _threadFetchedAt(cacheKey, cached),
      isFromCache: true,
      isRevalidating: true,
    );
  }

  CachedFetchResult<BoardPage>? peekBoardPage(
    ImageboardSource source,
    Board board,
    int page,
  ) {
    final cacheKey = _boardPageKey(source.id, board.boardId, page);
    final remembered = _boardPagesByKey[cacheKey];
    if (remembered != null) {
      return CachedFetchResult<BoardPage>(
        data: remembered,
        fetchedAt: _cachedAtByKey[cacheKey] ?? DateTime.now(),
        isFromCache: true,
        isRevalidating: true,
      );
    }
    if (page != 1) return null;
    final cached = _db.getCachedCatalog(source.id, board.boardId);
    if (cached.isEmpty) return null;
    return CachedFetchResult<BoardPage>(
      data: BoardPage(pageNumber: page, threads: cached, hasNextPage: true),
      fetchedAt: _catalogFetchedAt(
        _catalogKey(source.id, board.boardId),
        cached,
      ),
      isFromCache: true,
      isRevalidating: true,
    );
  }

  Future<CachedFetchResult<List<Board>>> loadBoardsWithMeta(
    ImageboardSource source, {
    bool offlineOnly = false,
  }) async {
    CachedFetchResult<List<Board>>? last;
    await for (final event in watchBoardsWithMeta(
      source,
      offlineOnly: offlineOnly,
    )) {
      last = event;
      if (event.isRevalidating) continue;
      return event;
    }
    return last!;
  }

  Stream<CachedFetchResult<List<Board>>> watchBoardsWithMeta(
    ImageboardSource source, {
    bool offlineOnly = false,
  }) async* {
    final cacheKey = _boardsKey(source.id);
    if (offlineOnly) {
      final cached = _readableBoards(_db.getBoardsForSource(source.id));
      yield CachedFetchResult<List<Board>>(
        data: cached,
        fetchedAt: _cachedAtByKey[cacheKey] ?? DateTime.now(),
        isFromCache: true,
      );
      return;
    }
    final peeked = peekBoards(source);
    if (peeked != null) {
      yield peeked;
    }
    final adapter = _registry.getAdapter(source.pluginId);
    if (adapter == null) {
      final cached = _readableBoards(_db.getBoardsForSource(source.id));
      yield CachedFetchResult<List<Board>>(
        data: cached,
        fetchedAt: _cachedAtByKey[cacheKey] ?? DateTime.now(),
        isFromCache: cached.isNotEmpty,
      );
      return;
    }
    try {
      final boards = _readableBoards(
        await adapter.getBoards(
          source,
          _clientFactory(adapter.metadata, source.baseUrl),
        ),
      );
      _db.upsertBoards(boards);
      final now = DateTime.now();
      _cachedAtByKey[cacheKey] = now;
      yield CachedFetchResult<List<Board>>(data: boards, fetchedAt: now);
    } catch (e, st) {
      logOrbixaError('BoardThreadService.loadBoards(${source.id})', e, st);
      final cached = _readableBoards(_db.getBoardsForSource(source.id));
      if (cached.isNotEmpty) {
        yield CachedFetchResult<List<Board>>(
          data: cached,
          fetchedAt: _cachedAtByKey[cacheKey] ?? DateTime.now(),
          isFromCache: true,
          liveError: e,
        );
        return;
      }
      rethrow;
    }
  }

  Future<List<Board>> loadBoards(ImageboardSource source) async {
    return (await loadBoardsWithMeta(source)).data;
  }

  Future<CachedFetchResult<List<Thread>>> loadCatalogWithMeta(
    ImageboardSource source,
    Board board, {
    bool offlineOnly = false,
  }) async {
    CachedFetchResult<List<Thread>>? last;
    await for (final event in watchCatalogWithMeta(
      source,
      board,
      offlineOnly: offlineOnly,
    )) {
      last = event;
      if (event.isRevalidating) continue;
      return event;
    }
    return last!;
  }

  Stream<CachedFetchResult<List<Thread>>> watchCatalogWithMeta(
    ImageboardSource source,
    Board board, {
    bool offlineOnly = false,
  }) async* {
    final cacheKey = _catalogKey(source.id, board.boardId);
    if (offlineOnly) {
      final cached = _db.getCachedCatalog(source.id, board.boardId);
      yield CachedFetchResult<List<Thread>>(
        data: cached,
        fetchedAt: _catalogFetchedAt(cacheKey, cached),
        isFromCache: true,
      );
      return;
    }
    final peeked = peekCatalog(source, board);
    if (peeked != null) {
      yield peeked;
    }
    yield await refreshCatalog(source, board);
  }

  /// Asks the site for the catalog of [board]. Gives the saved copy, with the
  /// error, when that fails and there is one.
  ///
  /// With [background], requests that the reader waits for go first.
  Future<CachedFetchResult<List<Thread>>> refreshCatalog(
    ImageboardSource source,
    Board board, {
    bool background = false,
  }) {
    final cacheKey = _catalogKey(source.id, board.boardId);
    final running = _catalogsInFlight[cacheKey];
    // A reader doesn't join a request that may wait at the back of the line.
    if (background && running != null) return running;
    late final Future<CachedFetchResult<List<Thread>>> request;
    request = _fetchCatalog(source, board, cacheKey, background: background)
        .whenComplete(() {
          if (identical(_catalogsInFlight[cacheKey], request)) {
            _catalogsInFlight.remove(cacheKey);
          }
        });
    return _catalogsInFlight[cacheKey] = request;
  }

  /// The newest catalog known without asking the site: the one last loaded
  /// since the app started, else the saved copy.
  CachedFetchResult<List<Thread>>? lastKnownCatalog(
    ImageboardSource source,
    Board board,
  ) =>
      _liveCatalogs[_catalogKey(source.id, board.boardId)] ??
      peekCatalog(source, board);

  void _rememberLive(String cacheKey, CachedFetchResult<List<Thread>> catalog) {
    _liveCatalogs
      ..remove(cacheKey)
      ..[cacheKey] = catalog;
    while (_liveCatalogs.length > _maxLiveCatalogs) {
      _liveCatalogs.remove(_liveCatalogs.keys.first);
    }
  }

  Future<CachedFetchResult<List<Thread>>> _fetchCatalog(
    ImageboardSource source,
    Board board,
    String cacheKey, {
    required bool background,
  }) async {
    final adapter = _requireAdapter(source);
    try {
      final threads = await adapter.getCatalog(
        source,
        board,
        _client(adapter, source, background: background),
      );
      if (!(isEphemeral?.call() ?? false)) {
        _db.cacheCatalog(threads);
      }
      final now = DateTime.now();
      _cachedAtByKey[cacheKey] = now;
      final live = CachedFetchResult<List<Thread>>(
        data: threads,
        fetchedAt: now,
      );
      _rememberLive(cacheKey, live);
      return live;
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
          return CachedFetchResult<List<Thread>>(
            data: cached,
            fetchedAt: _catalogFetchedAt(cacheKey, cached),
            isFromCache: true,
            liveError: e,
          );
        }
      }
      rethrow;
    }
  }

  Future<List<Thread>> loadCatalog(
    ImageboardSource source,
    Board board, {
    bool offlineOnly = false,
  }) async {
    return (await loadCatalogWithMeta(
      source,
      board,
      offlineOnly: offlineOnly,
    )).data;
  }

  Future<BoardPage> loadBoardPage(
    ImageboardSource source,
    Board board,
    int page, {
    bool offlineOnly = false,
  }) async {
    return (await loadBoardPageWithMeta(
      source,
      board,
      page,
      offlineOnly: offlineOnly,
    )).data;
  }

  Future<CachedFetchResult<BoardPage>> loadBoardPageWithMeta(
    ImageboardSource source,
    Board board,
    int page, {
    bool offlineOnly = false,
  }) async {
    CachedFetchResult<BoardPage>? last;
    await for (final event in watchBoardPageWithMeta(
      source,
      board,
      page,
      offlineOnly: offlineOnly,
    )) {
      last = event;
      if (event.isRevalidating) continue;
      return event;
    }
    return last!;
  }

  Stream<CachedFetchResult<BoardPage>> watchBoardPageWithMeta(
    ImageboardSource source,
    Board board,
    int page, {
    bool offlineOnly = false,
  }) async* {
    final cacheKey = _boardPageKey(source.id, board.boardId, page);
    if (offlineOnly) {
      final peeked = peekBoardPage(source, board, page);
      if (peeked != null) {
        yield CachedFetchResult<BoardPage>(
          data: peeked.data,
          fetchedAt: peeked.fetchedAt,
          isFromCache: true,
        );
        return;
      }
      throw StateError(
        'Offline mode: page $page of /${board.boardId}/ is not cached locally.',
      );
    }
    final peeked = peekBoardPage(source, board, page);
    if (peeked != null) {
      yield peeked;
    }
    final adapter = _requireAdapter(source);
    try {
      final boardPage = await adapter.getBoardPage(
        source,
        board,
        page,
        _clientFactory(adapter.metadata, source.baseUrl),
      );
      if (!(isEphemeral?.call() ?? false)) {
        _db.cacheCatalog(boardPage.threads);
      }
      final now = DateTime.now();
      _cachedAtByKey[cacheKey] = now;
      _boardPagesByKey[cacheKey] = boardPage;
      yield CachedFetchResult<BoardPage>(data: boardPage, fetchedAt: now);
    } catch (e, st) {
      logOrbixaError(
        'BoardThreadService.loadBoardPage(${source.id}/${board.boardId}/$page)',
        e,
        st,
      );
      final userError = describeOrbixaError(e, resource: 'catalog');
      if (userError.kind != OrbixaErrorKind.notFound &&
          userError.kind != OrbixaErrorKind.securityBlocked) {
        final cached = peekBoardPage(source, board, page);
        if (cached != null) {
          yield CachedFetchResult<BoardPage>(
            data: cached.data,
            fetchedAt: cached.fetchedAt,
            isFromCache: true,
            liveError: e,
          );
          return;
        }
      }
      rethrow;
    }
  }

  Future<CachedFetchResult<Thread>> loadThreadWithMeta(
    ImageboardSource source,
    Board board,
    String threadId, {
    bool offlineOnly = false,
  }) async {
    CachedFetchResult<Thread>? last;
    await for (final event in watchThreadWithMeta(
      source,
      board,
      threadId,
      offlineOnly: offlineOnly,
    )) {
      last = event;
      if (event.isRevalidating) continue;
      return event;
    }
    return last!;
  }

  Stream<CachedFetchResult<Thread>> watchThreadWithMeta(
    ImageboardSource source,
    Board board,
    String threadId, {
    bool offlineOnly = false,
  }) async* {
    final cacheKey = _threadKey(source.id, board.boardId, threadId);
    if (offlineOnly) {
      final cached = _db.getCachedThread(source.id, board.boardId, threadId);
      if (cached != null) {
        yield CachedFetchResult<Thread>(
          data: cached,
          fetchedAt: _threadFetchedAt(cacheKey, cached),
          isFromCache: true,
        );
        return;
      }
      throw StateError(
        'Offline mode: thread #$threadId is not cached locally.',
      );
    }
    final peeked = peekThread(source.id, board.boardId, threadId);
    if (peeked != null) {
      yield peeked;
    }
    final adapter = _requireAdapter(source);
    try {
      final thread = await adapter.getThread(
        source,
        board,
        threadId,
        _clientFactory(adapter.metadata, source.baseUrl),
      );
      final ephemeral = isEphemeral?.call() ?? false;
      if (!ephemeral) {
        _db.cacheThread(thread);
      }
      final now = DateTime.now();
      _cachedAtByKey[cacheKey] = now;
      if (!ephemeral) {
        final opAtt = thread.opPost.attachments.firstOrNull;
        final thumbUrl = opAtt?.thumbnailUrl ?? opAtt?.mediaUrl;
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
            thumbnailUrl: thumbUrl,
          ),
        );
        onHistoryRecorded?.call();
      }
      yield CachedFetchResult<Thread>(data: thread, fetchedAt: now);
    } catch (e, st) {
      logOrbixaError(
        'BoardThreadService.loadThread(${source.id}/${board.boardId}/$threadId)',
        e,
        st,
      );
      // Never silently mask a pruned/404 thread or security block as cached
      // live data — let ThreadPane show explicit recovery actions instead.
      final userError = describeOrbixaError(e, resource: 'thread');
      if (userError.kind == OrbixaErrorKind.notFound) {
        final fallbackUrls = archiveFallbackUrls?.call() ?? const <String>[];
        for (final baseUrl in fallbackUrls) {
          final trimmed = baseUrl.trim();
          if (trimmed.isEmpty) continue;
          try {
            Thread? recovered;
            if (fallbackThreadLoader != null) {
              recovered = await fallbackThreadLoader!(
                source,
                board,
                threadId,
                trimmed,
              );
            } else {
              for (final archiveAdapter in _registry.allArchiveAdapters) {
                final archiveObj = Archive(
                  id: 'fallback:$trimmed',
                  name: trimmed,
                  baseUrl: trimmed,
                );
                final snap = await archiveAdapter.lookupThread(
                  archiveObj,
                  source.id,
                  board.boardId,
                  threadId,
                  _clientFactory(archiveAdapter.metadata, trimmed),
                );
                if (snap != null && snap.posts.isNotEmpty) {
                  recovered = Thread(
                    sourceId: snap.sourceId,
                    boardId: snap.boardId,
                    threadId: snap.threadId,
                    subject: snap.title,
                    replyCount: snap.posts.length > 1
                        ? snap.posts.length - 1
                        : 0,
                    opPost: snap.posts.first,
                    posts: snap.posts,
                  );
                  break;
                }
              }
            }
            if (recovered != null) {
              final ephemeral = isEphemeral?.call() ?? false;
              if (!ephemeral) {
                _db.cacheThread(recovered);
              }
              final now = DateTime.now();
              _cachedAtByKey[cacheKey] = now;
              yield CachedFetchResult<Thread>(data: recovered, fetchedAt: now);
              return;
            }
          } catch (_) {
            // Try next archive endpoint in chain.
          }
        }
      }
      if (userError.kind != OrbixaErrorKind.notFound &&
          userError.kind != OrbixaErrorKind.securityBlocked) {
        final cached = _db.getCachedThread(source.id, board.boardId, threadId);
        if (cached != null) {
          yield CachedFetchResult<Thread>(
            data: cached,
            fetchedAt: _threadFetchedAt(cacheKey, cached),
            isFromCache: true,
            liveError: e,
          );
          return;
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

  /// Warms [threadId] into SQLite for catalog hover/focus prefetch.
  ///
  /// Does not record browsing history or run archive recovery. Catalog OP-only
  /// cache rows are not treated as hydrated. Adapter GETs still go through
  /// [AppPluginHttpClient], so 4chan API hosts stay at 1 req/s.
  Future<Thread?> prefetchThread(
    ImageboardSource source,
    Board board,
    String threadId, {
    bool offlineOnly = false,
  }) async {
    final cached = _db.getCachedThread(source.id, board.boardId, threadId);
    if (cached != null && _catalogPrefetchCacheLooksHydrated(cached)) {
      return cached;
    }
    if (offlineOnly) {
      return cached;
    }
    final adapter = _registry.getAdapter(source.pluginId);
    if (adapter == null) {
      return cached;
    }
    try {
      final thread = await adapter.getThread(
        source,
        board,
        threadId,
        _client(adapter, source, background: true),
      );
      if (!(isEphemeral?.call() ?? false)) {
        _db.cacheThread(thread);
      }
      _cachedAtByKey[_threadKey(source.id, board.boardId, threadId)] =
          DateTime.now();
      return thread;
    } catch (e, st) {
      logOrbixaError(
        'BoardThreadService.prefetchThread(${source.id}/${board.boardId}/$threadId)',
        e,
        st,
      );
      return cached;
    }
  }

  bool _catalogPrefetchCacheLooksHydrated(Thread cached) {
    if (cached.posts.length > 1) return true;
    return cached.replyCount <= 0 && cached.posts.isNotEmpty;
  }
}
