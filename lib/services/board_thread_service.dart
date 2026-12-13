import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import '../core/networking/app_http_client.dart';
import '../plugins/registry/plugin_registry.dart';

/// Application service for boards, catalogs, threads, FTS5 indexing, and history.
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

  Future<List<Board>> loadBoards(ImageboardSource source) async {
    final adapter = _registry.getAdapter(source.pluginId);
    if (adapter == null) {
      return _db.getBoardsForSource(source.id);
    }
    try {
      final boards = await adapter.getBoards(
        source,
        _clientFactory(adapter.metadata, source.baseUrl),
      );
      _db.upsertBoards(boards);
      return boards;
    } catch (_) {
      final cached = _db.getBoardsForSource(source.id);
      if (cached.isNotEmpty) return cached;
      rethrow;
    }
  }

  Future<List<Thread>> loadCatalog(ImageboardSource source, Board board) async {
    final adapter = _registry.getAdapter(source.pluginId);
    if (adapter == null) {
      throw PluginException(
        'Plugin ${source.pluginId} is disabled or missing.',
      );
    }
    final threads = await adapter.getCatalog(
      source,
      board,
      _clientFactory(adapter.metadata, source.baseUrl),
    );
    _db.indexPosts(threads.map((t) => t.opPost).toList());
    return threads;
  }

  Future<BoardPage> loadBoardPage(
    ImageboardSource source,
    Board board,
    int page,
  ) async {
    final adapter = _registry.getAdapter(source.pluginId);
    if (adapter == null) {
      throw PluginException(
        'Plugin ${source.pluginId} is disabled or missing.',
      );
    }
    final boardPage = await adapter.getBoardPage(
      source,
      board,
      page,
      _clientFactory(adapter.metadata, source.baseUrl),
    );
    _db.indexPosts(boardPage.threads.map((t) => t.opPost).toList());
    return boardPage;
  }

  Future<Thread> loadThread(
    ImageboardSource source,
    Board board,
    String threadId, {
    bool incognito = false,
  }) async {
    final adapter = _registry.getAdapter(source.pluginId);
    if (adapter == null) {
      throw PluginException(
        'Plugin ${source.pluginId} is disabled or missing.',
      );
    }
    final thread = await adapter.getThread(
      source,
      board,
      threadId,
      _clientFactory(adapter.metadata, source.baseUrl),
    );
    if (!incognito) {
      _db.indexPosts(thread.posts);
      _db.recordHistory(
        BrowsingHistory(
          id: '${source.id}:${board.boardId}:$threadId',
          sourceId: source.id,
          boardId: board.boardId,
          threadId: threadId,
          title: thread.displayTitle,
          visitedAt: DateTime.now(),
          lastReadPostId: thread.posts.isNotEmpty
              ? thread.posts.last.postId
              : null,
        ),
      );
    }
    return thread;
  }
}
