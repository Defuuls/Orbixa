import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/library_service.dart';
import 'package:orbixa/app/providers.dart';

const _tech = Board(
  sourceId: 'fourchan',
  boardId: 'g',
  title: 'Technology',
  supportsArchive: true,
);

const _otherSource = ImageboardSource(
  id: 'other',
  name: 'Other site',
  baseUrl: 'https://other.example',
  softwareType: SourceSoftwareType.vichan,
  pluginId: 'vichan',
);

Thread _thread({
  int replyCount = 12,
  List<Post> replies = const [],
  List<Attachment> attachments = const [],
}) {
  final op = Post(
    sourceId: 'fourchan',
    boardId: 'g',
    threadId: '100',
    postId: '100',
    timestamp: DateTime(2026, 12, 23),
    subject: 'Home servers',
    commentText: 'Low power builds welcome',
    isOp: true,
    attachments: attachments,
  );
  return Thread(
    sourceId: 'fourchan',
    boardId: 'g',
    threadId: '100',
    subject: 'Home servers',
    replyCount: replyCount,
    opPost: op,
    posts: [op, ...replies],
  );
}

Post _reply(int id) => Post(
  sourceId: 'fourchan',
  boardId: 'g',
  threadId: '100',
  postId: '$id',
  timestamp: DateTime(2026, 12, 23, 1),
  commentText: 'Reply $id',
);

void main() {
  late OrbixaDatabase db;
  late ProviderContainer container;
  late LibraryService library;

  setUp(() {
    db = OrbixaDatabase.openInMemory();
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        boardsProvider.overrideWith((_) async => const [_tech]),
      ],
    );
    library = container.read(libraryServiceProvider);
  });
  tearDown(() {
    container.dispose();
    db.close();
  });

  List<Favorite> shown() => container.read(favoritesListProvider);

  group('favorites', () {
    test('a thread is saved, then removed, on screen and in storage', () {
      expect(library.toggleThread(_thread()), isTrue);
      expect(shown().single.id, 'fourchan:g:100');
      expect(shown().single.kind, FavoriteKind.thread);
      expect(shown().single.title, 'Home servers');
      expect(shown().single.subtitle, '/g/ • 12 replies');
      expect(db.getFavorites(), hasLength(1));

      expect(library.toggleThread(_thread()), isFalse);
      expect(shown(), isEmpty);
      expect(db.getFavorites(), isEmpty);
    });

    test('a saved thread keeps its first image as the thumbnail', () {
      library.toggleThread(
        _thread(
          attachments: const [
            Attachment(
              attachmentId: 'a1',
              sourceId: 'fourchan',
              boardId: 'g',
              threadId: '100',
              postId: '100',
              filename: 'rack',
              extension: 'png',
              mimeType: 'image/png',
              mediaUrl: 'https://i.4cdn.org/g/a1.png',
              thumbnailUrl: 'https://i.4cdn.org/g/a1s.jpg',
              mediaKind: MediaKind.image,
            ),
          ],
        ),
      );
      expect(shown().single.thumbnailUrl, 'https://i.4cdn.org/g/a1s.jpg');
    });

    test('replies are counted from the posts when the site gives none', () {
      library.toggleThread(
        _thread(replyCount: 0, replies: [_reply(101), _reply(102)]),
      );
      expect(shown().single.subtitle, '/g/ • 2 replies');
    });

    test('a starred board shows up in the starred boards', () {
      expect(library.toggleBoard(_tech, sourceName: '4chan'), isTrue);
      final starred = container.read(starredBoardsProvider).single;
      expect(starred.id, 'board:fourchan:g');
      expect(starred.title, '/g/ — Technology');
      expect(starred.subtitle, '4chan');

      expect(library.toggleBoard(_tech), isFalse);
      expect(container.read(starredBoardsProvider), isEmpty);
    });

    test('removing one favorite leaves the others', () {
      library
        ..toggleThread(_thread())
        ..toggleBoard(_tech)
        ..removeFavorite('fourchan:g:100');
      expect(shown().single.id, 'board:fourchan:g');
    });

    test('favorites written elsewhere appear after a reload', () {
      expect(shown(), isEmpty);
      db.upsertFavorite(
        Favorite(
          id: 'board:fourchan:p',
          kind: FavoriteKind.board,
          sourceId: 'fourchan',
          boardId: 'p',
          title: '/p/ — Photography',
          createdAt: DateTime(2026, 12, 23),
        ),
      );
      library.reloadFavorites();
      expect(shown(), hasLength(1));
    });
  });

  group('history and search', () {
    test('history is newest first and knows the last read post', () {
      for (var i = 0; i < 3; i++) {
        db.recordHistory(
          BrowsingHistory(
            id: 'fourchan:g:$i',
            sourceId: 'fourchan',
            boardId: 'g',
            threadId: '$i',
            title: 'Thread $i',
            visitedAt: DateTime(2026, 12, 23, i),
            lastReadPostId: '${i}9',
          ),
        );
      }
      expect(container.read(historyProvider).map((h) => h.threadId), [
        '2',
        '1',
        '0',
      ]);
      expect(library.lastReadPostId('fourchan:g:1'), '19');
      expect(library.lastReadPostId('fourchan:g:404'), isNull);
    });

    test('search finds saved posts, and a blank search finds nothing', () {
      db.cacheThread(_thread());
      expect(library.search('  power ').single.threadId, '100');
      expect(library.search('   '), isEmpty);
      expect(library.search('"'), isEmpty);
    });

    test('clearing empties history and search but keeps favorites', () {
      db.cacheThread(_thread());
      library.toggleThread(_thread());
      db.recordHistory(
        BrowsingHistory(
          id: 'fourchan:g:100',
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '100',
          title: 'Read before',
          visitedAt: DateTime(2026, 12, 23),
        ),
      );
      expect(container.read(historyProvider), hasLength(1));
      library.clearHistoryAndSearch();
      expect(container.read(historyProvider), isEmpty);
      expect(library.search('power'), isEmpty);
      expect(shown(), hasLength(1));
      expect(db.getFavorites(), hasLength(1));
    });
  });

  group('opening', () {
    Board? board() => container.read(selectedBoardProvider);
    Thread? thread() => container.read(selectedThreadSummaryProvider);

    final tech = boardKeyOf(_tech);
    void leaveSomethingOpen() {
      container.read(selectedThreadSummaryProvider.notifier).state = _thread();
      container.read(catalogFilterProvider(tech).notifier).state = 'servers';
      container.read(boardPageNumberProvider(tech).notifier).state = 4;
    }

    test('a board opens fresh', () {
      leaveSomethingOpen();
      library.openBoard(_tech);
      expect(board(), _tech);
      expect(thread(), isNull);
      expect(container.read(catalogFilterProvider(tech)), '');
      expect(container.read(boardPageNumberProvider(tech)), 1);
    });

    test('a board tab can keep the open thread and the filter', () {
      leaveSomethingOpen();
      library.openBoard(_tech, keepThreadAndFilter: true);
      expect(board(), _tech);
      expect(thread()?.threadId, '100');
      expect(container.read(catalogFilterProvider(tech)), 'servers');
      expect(container.read(boardPageNumberProvider(tech)), 4);
    });

    test('a starred board uses the loaded board when there is one', () async {
      await container.read(boardsProvider.future);
      library.toggleBoard(_tech);
      library.openFavoriteBoard(shown().single);
      expect(board()?.supportsArchive, isTrue);
      expect(board()?.title, 'Technology');
    });

    test('a starred board still opens when its board is not loaded', () {
      final favorite = Favorite(
        id: 'board:other:b',
        kind: FavoriteKind.board,
        sourceId: 'other',
        boardId: 'b',
        title: '/b/ — Elsewhere',
        createdAt: DateTime(2026, 12, 23),
      );
      final before = container.read(selectedSourceProvider)?.id;
      container.read(sourcesProvider.notifier).state = [
        ...container.read(sourcesProvider),
        _otherSource,
      ];

      library.openFavoriteBoard(favorite);
      expect(board()?.scopedId, 'other:b');
      expect(board()?.title, 'Elsewhere');
      expect(container.read(selectedSourceProvider)?.id, before);

      library.openFavoriteBoard(favorite, switchSource: true);
      expect(container.read(selectedSourceProvider)?.id, 'other');
    });

    test('a thread opens with its source, board and title', () async {
      await container.read(boardsProvider.future);
      leaveSomethingOpen();
      final seen = <String?>[];
      container.listen(
        selectedThreadSummaryProvider,
        (_, next) => seen.add(next?.threadId),
      );

      library.openThread(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '777',
        title: 'Found it',
        timestamp: DateTime(2026, 1, 2),
      );
      expect(container.read(selectedSourceProvider)?.id, 'fourchan');
      expect(board()?.title, 'Technology');
      expect(thread()?.threadId, '777');
      expect(thread()?.subject, 'Found it');
      expect(thread()?.opPost.isOp, isTrue);
      expect(thread()?.opPost.timestamp, DateTime(2026, 1, 2));
      expect(
        container.read(catalogFilterProvider(tech)),
        'servers',
        reason: 'going back to the board finds it as it was',
      );
      expect(container.read(boardPageNumberProvider(tech)), 4);
      await container.pump();
      expect(seen, ['777'], reason: 'the open thread must never blink out');
    });

    test('an unknown source keeps the current one', () {
      final before = container.read(selectedSourceProvider)?.id;
      library.openThread(sourceId: 'gone', boardId: 'x', threadId: '1');
      expect(container.read(selectedSourceProvider)?.id, before);
      expect(board()?.scopedId, 'gone:x');
      expect(board()?.title, 'x');
      expect(thread()?.threadId, '1');
    });
  });
}
