import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/plugins/registry/plugin_registry.dart';
import 'package:orbixa/services/board_thread_service.dart';

/// Each page asks for its own thread or board, so what one page shows never
/// depends on what another page opened.
void main() {
  late OrbixaDatabase db;
  late _RecordingService service;
  late ProviderContainer container;

  setUp(() {
    db = OrbixaDatabase.openInMemory();
    service = _RecordingService(database: db);
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        boardThreadServiceProvider.overrideWithValue(service),
      ],
    );
  });
  tearDown(() {
    container.dispose();
    db.close();
  });

  ThreadKey threadKey(String id) =>
      (sourceId: 'fourchan', boardId: 'g', threadId: id);
  BoardKey boardKey(String id) => (sourceId: 'fourchan', boardId: id);

  test('two threads can be open at once, each with its own posts', () async {
    final first = container.listen(threadProvider(threadKey('1')), (_, _) {});
    final second = container.listen(threadProvider(threadKey('2')), (_, _) {});
    await container.read(threadProvider(threadKey('1')).future);
    await container.read(threadProvider(threadKey('2')).future);
    expect(first.read().value?.threadId, '1');
    expect(second.read().value?.threadId, '2');
  });

  test('picking another board or thread reloads nothing', () async {
    container.listen(threadProvider(threadKey('1')), (_, _) {});
    container.listen(catalogProvider(boardKey('g')), (_, _) {});
    await container.read(threadProvider(threadKey('1')).future);
    await container.read(catalogProvider(boardKey('g')).future);
    service.requests.clear();

    container.read(selectedBoardProvider.notifier).state = const Board(
      sourceId: 'fourchan',
      boardId: 'v',
      title: 'Video Games',
    );
    container.read(selectedThreadSummaryProvider.notifier).state = _thread('9');
    await container.pump();
    expect(service.requests, isEmpty);
  });

  test('a board loads from its own site, whichever site is picked', () async {
    final sources = container.read(sourcesProvider);
    final other = sources.firstWhere((s) => s.id != 'fourchan');
    expect(container.read(selectedSourceProvider)?.id, 'fourchan');

    await container.read(
      catalogProvider((sourceId: other.id, boardId: 'b')).future,
    );
    await container.read(
      boardPageProvider((
        board: (sourceId: other.id, boardId: 'b'),
        page: 2,
      )).future,
    );
    expect(service.requests, ['catalog ${other.id}/b', 'page ${other.id}/b/2']);
  });

  test('the full board is used when it is known', () async {
    container.read(selectedBoardProvider.notifier).state = const Board(
      sourceId: 'fourchan',
      boardId: 'g',
      title: 'Technology',
      pages: 3,
    );
    await container.read(catalogProvider(boardKey('g')).future);
    expect(service.lastBoard?.pages, 3);
    expect(service.lastBoard?.title, 'Technology');
  });

  test('going back to a recent page does not ask the site again', () async {
    Future<void> visit(String id) async {
      final page = container.listen(threadProvider(threadKey(id)), (_, _) {});
      await container.read(threadProvider(threadKey(id)).future);
      page.close();
      await container.pump();
    }

    for (final id in ['1', '2', '3', '4']) {
      await visit(id);
    }
    service.requests.clear();
    await visit('1');
    expect(service.requests, isEmpty);

    // A fifth thread drops the one that was opened longest ago.
    await visit('5');
    service.requests.clear();
    await visit('1');
    expect(service.requests, ['thread 1']);
  });

  test('an open page keeps its data however many others open', () async {
    final open = container.listen(threadProvider(threadKey('1')), (_, _) {});
    await container.read(threadProvider(threadKey('1')).future);
    for (var i = 2; i < 10; i++) {
      await container.read(threadProvider(threadKey('$i')).future);
      await container.pump();
    }
    expect(open.read().value?.threadId, '1');
    expect(service.requests.where((r) => r == 'thread 1'), hasLength(1));
  });
}

Thread _thread(String id) => Thread(
  sourceId: 'fourchan',
  boardId: 'g',
  threadId: id,
  opPost: Post(
    sourceId: 'fourchan',
    boardId: 'g',
    threadId: id,
    postId: id,
    timestamp: DateTime(2026, 12, 23),
    isOp: true,
  ),
);

/// Answers at once and notes what was asked for.
class _RecordingService extends BoardThreadService {
  _RecordingService({required super.database})
    : super(registry: PluginRegistry());

  final List<String> requests = [];
  Board? lastBoard;

  Stream<CachedFetchResult<T>> _answer<T>(String request, T data) {
    requests.add(request);
    return Stream.value(
      CachedFetchResult(
        data: data,
        fetchedAt: DateTime(2026, 12, 23),
        isFromCache: false,
      ),
    );
  }

  @override
  Stream<CachedFetchResult<List<Thread>>> watchCatalogWithMeta(
    ImageboardSource source,
    Board board, {
    bool offlineOnly = false,
  }) {
    lastBoard = board;
    return _answer('catalog ${source.id}/${board.boardId}', const []);
  }

  @override
  Stream<CachedFetchResult<BoardPage>> watchBoardPageWithMeta(
    ImageboardSource source,
    Board board,
    int page, {
    bool offlineOnly = false,
  }) => _answer(
    'page ${source.id}/${board.boardId}/$page',
    BoardPage(pageNumber: page, threads: const [], hasNextPage: false),
  );

  @override
  Stream<CachedFetchResult<Thread>> watchThreadWithMeta(
    ImageboardSource source,
    Board board,
    String threadId, {
    bool offlineOnly = false,
  }) => _answer('thread $threadId', _thread(threadId));
}
