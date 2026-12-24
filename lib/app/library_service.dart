import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../features/threads/thread_refresh.dart';
import 'providers.dart';

final libraryServiceProvider = Provider<LibraryService>(LibraryService.new);

/// The one place that changes favorites, reads history and search, and opens a
/// saved or searched item.
///
/// Screens watch [favoritesListProvider] and [starredBoardsProvider] to draw,
/// and call this service to change something.
class LibraryService {
  LibraryService(this._ref);

  final Ref _ref;

  OrbixaDatabase get _db => _ref.read(databaseProvider);

  static String boardFavoriteId(Board board) => 'board:${board.scopedId}';

  // --- Favorites ---

  /// Saves or removes [thread]. Returns whether it is saved afterwards.
  bool toggleThread(Thread thread) {
    return _toggle(
      Favorite(
        id: thread.scopedId,
        kind: FavoriteKind.thread,
        sourceId: thread.sourceId,
        boardId: thread.boardId,
        threadId: thread.threadId,
        title: thread.displayTitle,
        subtitle: '/${thread.boardId}/',
        thumbnailUrl: thread.opPost.attachments.firstOrNull?.thumbnailUrl,
        createdAt: DateTime.now(),
      ),
    );
  }

  /// Stars or unstars [board]. Returns whether it is starred afterwards.
  bool toggleBoard(Board board, {String? sourceName}) {
    return _toggle(
      Favorite(
        id: boardFavoriteId(board),
        kind: FavoriteKind.board,
        sourceId: board.sourceId,
        boardId: board.boardId,
        title: '/${board.boardId}/ — ${board.title}',
        subtitle: sourceName ?? board.sourceId,
        createdAt: DateTime.now(),
      ),
    );
  }

  void removeFavorite(String id) {
    _db.removeFavorite(id);
    reloadFavorites();
  }

  /// Puts back a favorite that was removed, in its old place.
  void restoreFavorite(Favorite favorite) {
    _db.upsertFavorite(favorite);
    reloadFavorites();
  }

  /// Re-reads favorites after something else wrote them, such as an import.
  void reloadFavorites() {
    _ref.read(favoritesListProvider.notifier).state = _db.getFavorites();
  }

  bool _toggle(Favorite favorite) {
    final saved = _ref
        .read(favoritesListProvider)
        .any((f) => f.id == favorite.id);
    if (saved) {
      _db.removeFavorite(favorite.id);
    } else {
      _db.upsertFavorite(favorite);
    }
    reloadFavorites();
    return !saved;
  }

  // --- History and search ---

  /// The last post read in a thread, or null if it was never opened.
  String? lastReadPostId(String threadScopedId) =>
      lastReadPostIdFromHistory(_db.getHistory(limit: 500), threadScopedId);

  /// Saved posts matching [query]. A blank query matches nothing.
  List<SearchHit> search(
    String query, {
    int limit = 25,
    SearchOrder order = SearchOrder.top,
  }) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    return _db.searchPosts(trimmed, limit: limit, order: order);
  }

  void clearHistoryAndSearch() {
    _db.clearHistoryAndSearch();
    _ref.invalidate(historyProvider);
  }

  // --- Opening ---

  /// Shows [board], or all starred boards when it is null.
  ///
  /// By default this starts fresh: it clears the filter of that feed, goes to
  /// its first page and closes the open thread. Pass [keepThreadAndFilter] for board tabs that sit beside
  /// an open thread.
  void openBoard(Board? board, {bool keepThreadAndFilter = false}) {
    _ref.read(selectedBoardProvider.notifier).state = board;
    if (keepThreadAndFilter) return;
    final feed = board == null ? null : boardKeyOf(board);
    if (feed != null) {
      _ref.read(boardPageNumberProvider(feed).notifier).state = 1;
    }
    _ref.read(catalogFilterProvider(feed).notifier).state = '';
    _ref.read(selectedThreadSummaryProvider.notifier).state = null;
  }

  /// Shows a starred board. Pass [switchSource] when it was picked away from
  /// the board list, so the source picker follows it.
  void openFavoriteBoard(
    Favorite favorite, {
    bool keepThreadAndFilter = false,
    bool switchSource = false,
  }) {
    openBoardById(
      sourceId: favorite.sourceId,
      boardId: favorite.boardId,
      // A starred board is saved as "/g/ — Technology".
      title: favorite.title.replaceFirst('/${favorite.boardId}/ — ', ''),
      keepThreadAndFilter: keepThreadAndFilter,
      switchSource: switchSource,
    );
  }

  /// Shows a board known only by its ids, such as one from a link. [title] is
  /// used only when the board isn't loaded.
  void openBoardById({
    required String sourceId,
    required String boardId,
    String? title,
    bool keepThreadAndFilter = false,
    bool switchSource = true,
  }) {
    if (switchSource) _selectSource(sourceId);
    openBoard(
      _resolveBoard(sourceId, boardId, fallbackTitle: title ?? boardId),
      keepThreadAndFilter: keepThreadAndFilter,
    );
  }

  /// Shows a thread known only by its ids, along with its source and board.
  /// The thread page then loads the posts.
  void openThread({
    required String sourceId,
    required String boardId,
    required String threadId,
    String? title,
    DateTime? timestamp,
  }) {
    // Swap the thread directly, so nothing sees a moment with no thread open.
    openBoardById(
      sourceId: sourceId,
      boardId: boardId,
      keepThreadAndFilter: true,
    );
    _ref.read(selectedThreadSummaryProvider.notifier).state = threadStub(
      (sourceId: sourceId, boardId: boardId, threadId: threadId),
      title: title,
      timestamp: timestamp,
    );
  }

  /// A thread known only by its ids, to show until its posts load.
  static Thread threadStub(
    ThreadKey key, {
    String? title,
    DateTime? timestamp,
  }) => Thread(
    sourceId: key.sourceId,
    boardId: key.boardId,
    threadId: key.threadId,
    subject: title,
    opPost: Post(
      sourceId: key.sourceId,
      boardId: key.boardId,
      threadId: key.threadId,
      postId: key.threadId,
      timestamp: timestamp ?? DateTime.now(),
      subject: title,
      isOp: true,
    ),
  );

  void _selectSource(String sourceId) {
    final source = _ref
        .read(sourcesProvider)
        .where((s) => s.id == sourceId)
        .firstOrNull;
    if (source != null) {
      _ref.read(selectedSourceProvider.notifier).state = source;
    }
  }

  /// The loaded board when there is one, because it knows more than its ids.
  Board _resolveBoard(
    String sourceId,
    String boardId, {
    required String fallbackTitle,
  }) {
    final loaded = _ref.read(boardsProvider).value ?? const <Board>[];
    return loaded
            .where((b) => b.sourceId == sourceId && b.boardId == boardId)
            .firstOrNull ??
        Board(sourceId: sourceId, boardId: boardId, title: fallbackTitle);
  }
}
