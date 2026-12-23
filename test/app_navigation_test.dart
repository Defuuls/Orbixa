import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/app_router.dart';
import 'package:orbixa/app/orbixa_shell.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/boards/boards_pane.dart';
import 'package:orbixa/features/catalogs/catalog_pane.dart';
import 'package:orbixa/features/media/media_library_pane.dart';
import 'package:orbixa/features/media/media_viewer_screen.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:orbixa/features/settings/settings_screen.dart';
import 'package:orbixa/features/threads/thread_pane.dart';
import 'package:orbixa/main.dart';

import 'support/test_app.dart';

const _phone = Size(412, 915);
const _wide = Size(1280, 900);
const _g = Board(sourceId: 'fourchan', boardId: 'g', title: 'Technology');
const _v = Board(sourceId: 'fourchan', boardId: 'v', title: 'Video Games');

Thread _thread(Board board, int id) {
  Post post(int postId, String text) => Post(
    sourceId: board.sourceId,
    boardId: board.boardId,
    threadId: '$id',
    postId: '$postId',
    timestamp: DateTime(2026, 12, 23),
    commentText: text,
    isOp: postId == id,
  );
  final posts = [
    post(id, 'Opening post of $id'),
    for (var i = 1; i < 40; i++) post(id + i, 'Reply $i to $id'),
  ];
  return Thread(
    sourceId: board.sourceId,
    boardId: board.boardId,
    threadId: '$id',
    subject: 'Thread $id',
    replyCount: 39,
    opPost: posts.first,
    posts: posts,
  );
}

final Map<String, List<Thread>> _boards = {
  'g': [for (var i = 1; i <= 30; i++) _thread(_g, i * 100)],
  'v': [for (var i = 1; i <= 3; i++) _thread(_v, 7000 + i * 100)],
};

void main() {
  late OrbixaDatabase db;
  late ProviderContainer container;

  Future<void> open(
    WidgetTester tester, {
    String? at,
    Size size = _phone,
    List<Board> starred = const [],
    void Function(ProviderContainer container)? before,
  }) async {
    db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    for (final board in starred) {
      db.upsertFavorite(
        Favorite(
          id: 'board:${board.scopedId}',
          kind: FavoriteKind.board,
          sourceId: board.sourceId,
          boardId: board.boardId,
          title: board.title,
          createdAt: DateTime(2026, 12, 23),
        ),
      );
    }
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        onboardingCompletedProvider.overrideWith(CompletedOnboarding.new),
        boardsProvider.overrideWith((_) async => const [_g, _v]),
        catalogProvider.overrideWith((_, key) async => _boards[key.boardId]!),
        starredCatalogProvider.overrideWith(
          (_) async => StarredCatalogResult(
            threads: _boards.values.expand((t) => t).toList(),
            totalBoards: starred.length,
          ),
        ),
        threadProvider.overrideWith(
          (_, key) async => _boards[key.boardId]!.firstWhere(
            (t) => t.threadId == key.threadId,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    before?.call(container);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: OrbixaApp(initialLocation: at),
      ),
    );
    await tester.pumpAndSettle();
  }

  GoRouter router(WidgetTester tester) =>
      GoRouter.of(tester.element(find.byType(OrbixaShell)));
  String location(WidgetTester tester) => router(tester).state.uri.path;

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).hitTestable().first);
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  Future<void> resize(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    await tester.pumpAndSettle();
  }

  ScrollPosition scrollOf(WidgetTester tester, Type pane) => tester
      .stateList<ScrollableState>(
        find.descendant(
          of: find.byType(pane),
          matching: find.byType(Scrollable),
        ),
      )
      .map((s) => s.position)
      .firstWhere((p) => p.axis == Axis.vertical && p.maxScrollExtent > 0);

  Finder openingPost(int threadId) => find.descendant(
    of: find.byType(ThreadPane),
    matching: find.text('Opening post of $threadId'),
  );

  /// Counts how often the app asked Android to close it.
  List<String> watchExit(WidgetTester tester) {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.pop') calls.add(call.method);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    return calls;
  }

  group('locations', () {
    test('escape ids that hold a slash', () {
      expect(
        threadLocation((
          sourceId: 'a/b',
          boardId: 'c d',
          threadId: '1',
        ), feed: null),
        '/starred/thread/a%2Fb/c%20d/1',
      );
    });

    test('start at the thread, else the board, else the boards', () {
      final thread = _thread(_g, 100);
      expect(locationOf(board: null, thread: null), '/');
      expect(locationOf(board: _g, thread: null), '/board/fourchan/g');
      expect(
        locationOf(board: _v, thread: thread),
        '/board/fourchan/v/thread/fourchan/g/100',
      );
    });
  });

  group('on a phone', () {
    testWidgets('each board and thread is its own page', (tester) async {
      await open(tester);
      expect(location(tester), '/');

      await tapText(tester, '/g/ — Technology');
      expect(location(tester), '/board/fourchan/g');
      await tapText(tester, 'Thread 100');
      expect(location(tester), '/board/fourchan/g/thread/fourchan/g/100');
      expect(openingPost(100), findsOneWidget);
    });

    testWidgets('Back goes thread, feed, boards, then leaves the app', (
      tester,
    ) async {
      final exits = watchExit(tester);
      await open(tester);
      await tapText(tester, '/g/ — Technology');
      await tapText(tester, 'Thread 100');

      await back(tester);
      expect(find.byType(ThreadPane), findsNothing);
      expect(find.byType(CatalogPane), findsOneWidget);
      await back(tester);
      expect(find.byType(CatalogPane), findsNothing);
      expect(find.byType(BoardsPane), findsOneWidget);
      expect(exits, isEmpty);
      await back(tester);
      expect(exits, hasLength(1));
    });

    testWidgets('the header arrow goes back one page', (tester) async {
      await open(tester);
      await tapText(tester, '/g/ — Technology');
      await tapText(tester, 'Thread 100');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(location(tester), '/board/fourchan/g');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(location(tester), '/');
      expect(find.byTooltip('Navigation menu'), findsOneWidget);
    });

    testWidgets('a feed stays where it was under a thread', (tester) async {
      await open(tester);
      await tapText(tester, '/g/ — Technology');
      scrollOf(tester, CatalogPane).jumpTo(600);
      await tester.pumpAndSettle();
      final row = find.textContaining('Thread ').hitTestable().first;
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byType(ThreadPane), findsOneWidget);
      await back(tester);
      expect(scrollOf(tester, CatalogPane).pixels, 600);
    });

    testWidgets('a feed opens where it was left', (tester) async {
      await open(tester);
      await tapText(tester, '/g/ — Technology');
      await tester.drag(find.byType(CatalogPane), const Offset(0, -500));
      await tester.pumpAndSettle();
      final offset = scrollOf(tester, CatalogPane).pixels;
      expect(offset, greaterThan(300));
      await back(tester);
      await tapText(tester, '/g/ — Technology');
      expect(scrollOf(tester, CatalogPane).pixels, offset);
    });

    testWidgets('two threads read in turn keep their own places', (
      tester,
    ) async {
      await open(tester);
      await tapText(tester, '/g/ — Technology');
      await tapText(tester, 'Thread 100');
      scrollOf(tester, ThreadPane).jumpTo(500);
      await tester.pumpAndSettle();
      await back(tester);
      await tapText(tester, 'Thread 200');
      expect(openingPost(200), findsOneWidget);
      await back(tester);
      await tapText(tester, 'Thread 100');
      expect(scrollOf(tester, ThreadPane).pixels, 500);
    });

    testWidgets('board tabs change the feed without stacking pages', (
      tester,
    ) async {
      await open(tester, at: '/starred', starred: const [_g, _v]);
      await tapText(tester, '/v/');
      expect(location(tester), '/board/fourchan/v');
      expect(find.text('Thread 7100'), findsOneWidget);
      expect(find.byType(CatalogPane, skipOffstage: false), findsOneWidget);
      await tapText(tester, 'All Starred (2)');
      expect(location(tester), '/starred');
      await back(tester);
      expect(location(tester), '/');
    });

    testWidgets('a thread opened from Starred goes back to Starred', (
      tester,
    ) async {
      await open(tester, at: '/starred', starred: const [_g, _v]);
      await tapText(tester, 'Thread 100');
      expect(location(tester), '/starred/thread/fourchan/g/100');
      await back(tester);
      expect(location(tester), '/starred');
    });

    testWidgets('a chip in a thread opens that board', (tester) async {
      await open(tester, at: '/thread/fourchan/g/100', starred: const [_g, _v]);
      await tester.tap(find.widgetWithText(ChoiceChip, '/v/'));
      await tester.pumpAndSettle();
      expect(location(tester), '/board/fourchan/v');
      expect(find.byType(ThreadPane), findsNothing);
    });

    testWidgets('Media and Settings lead back to the open thread', (
      tester,
    ) async {
      final exits = watchExit(tester);
      await open(tester, at: '/thread/fourchan/g/100');
      await tapText(tester, 'Settings');
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.byType(ThreadPane), findsNothing);
      await tapText(tester, 'Media');
      expect(find.byType(MediaLibraryPane), findsOneWidget);
      await back(tester);
      expect(openingPost(100), findsOneWidget);
      expect(exits, isEmpty);
    });

    testWidgets('the slash key opens the feed with its filter ready', (
      tester,
    ) async {
      await open(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.slash);
      await tester.pumpAndSettle();
      // No board was picked, so there is no feed to filter yet.
      expect(location(tester), '/starred');
      expect(tester.takeException(), isNull);

      container.read(selectedBoardProvider.notifier).state = _g;
      await back(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.slash);
      await tester.pumpAndSettle();
      expect(location(tester), '/board/fourchan/g');
      final field = tester.widget<TextField>(
        find.descendant(
          of: find.byType(CatalogPane),
          matching: find.byType(TextField),
        ),
      );
      expect(field.focusNode!.hasFocus, isTrue);
    });
  });

  group('links', () {
    testWidgets('to a thread open it above its board', (tester) async {
      await open(tester, at: '/thread/fourchan/g/200');
      expect(openingPost(200), findsOneWidget);
      expect(
        container.read(selectedThreadSummaryProvider)?.scopedId,
        'fourchan:g:200',
      );
      expect(container.read(selectedBoardProvider)?.boardId, 'g');
      await back(tester);
      expect(location(tester), '/board/fourchan/g');
      expect(find.text('Technology'), findsOneWidget);
      await back(tester);
      expect(location(tester), '/');
    });

    testWidgets('to a board open its feed', (tester) async {
      await open(tester, at: '/board/fourchan/v');
      expect(find.text('Thread 7100'), findsOneWidget);
      expect(container.read(selectedBoardProvider)?.boardId, 'v');
    });

    testWidgets('that arrive in another tab switch to Browse', (tester) async {
      await open(tester);
      await tapText(tester, 'Settings');
      router(tester).go('/thread/fourchan/v/7100');
      await tester.pumpAndSettle();
      expect(openingPost(7100), findsOneWidget);
      expect(find.byType(SettingsScreen), findsNothing);
    });

    testWidgets('on a wide screen fill the panes', (tester) async {
      await open(tester, at: '/thread/fourchan/g/200', size: _wide);
      expect(find.byType(BoardsPane), findsOneWidget);
      expect(find.byType(CatalogPane), findsOneWidget);
      expect(openingPost(200), findsOneWidget);
    });
  });

  testWidgets('the next launch continues at the last thread', (tester) async {
    await open(
      tester,
      before: (container) {
        container.read(selectedBoardProvider.notifier).state = _g;
        container.read(selectedThreadSummaryProvider.notifier).state =
            _boards['g']![2];
      },
    );
    expect(location(tester), '/board/fourchan/g/thread/fourchan/g/300');
    expect(openingPost(300), findsOneWidget);
  });

  group('changing the width', () {
    testWidgets('back to narrow without a new choice keeps the page', (
      tester,
    ) async {
      await open(tester);
      await tapText(tester, '/g/ — Technology');
      await tapText(tester, 'Thread 100');
      await back(tester);
      await resize(tester, _wide);
      expect(find.byType(BoardsPane), findsOneWidget);
      expect(find.byType(CatalogPane, skipOffstage: false), findsOneWidget);
      await resize(tester, _phone);
      expect(location(tester), '/board/fourchan/g');
      expect(find.byType(CatalogPane), findsOneWidget);
    });

    testWidgets('opens what was picked side by side', (tester) async {
      await open(tester, size: _wide);
      await tapText(tester, '/g/ — Technology');
      await tapText(tester, 'Thread 100');
      await resize(tester, _phone);
      expect(location(tester), '/board/fourchan/g/thread/fourchan/g/100');
      expect(openingPost(100), findsOneWidget);
    });

    testWidgets('waits until Settings is closed', (tester) async {
      await open(tester, size: _wide);
      await tapText(tester, '/g/ — Technology');
      await tapText(tester, 'Settings');
      await resize(tester, _phone);
      expect(find.byType(SettingsScreen), findsOneWidget);
      await tapText(tester, 'Browse');
      expect(location(tester), '/board/fourchan/g');
    });

    testWidgets('keeps the media viewer open', (tester) async {
      await open(tester, size: _wide);
      await tapText(tester, '/g/ — Technology');
      await tapText(tester, 'Thread 100');
      router(tester).push<void>('/thread/fourchan/g/100/media/1');
      await tester.pumpAndSettle();
      final viewer = find.text('Media unavailable');
      expect(viewer, findsOneWidget);
      await resize(tester, _phone);
      expect(viewer, findsOneWidget);
      await back(tester);
      expect(viewer, findsNothing);
      expect(find.byType(MediaViewerScreen), findsNothing);
      expect(openingPost(100), findsOneWidget);
    });

    testWidgets('Back on a wide screen leaves the app at once', (tester) async {
      final exits = watchExit(tester);
      await open(tester, at: '/thread/fourchan/g/100', size: _wide);
      await back(tester);
      expect(exits, hasLength(1));
      expect(openingPost(100), findsOneWidget);
    });
  });

  testWidgets('no page loads or shows behind the PIN screen', (tester) async {
    await open(
      tester,
      at: '/thread/fourchan/g/100',
      before: (container) =>
          container.read(stealthPinHashProvider.notifier).state = 'locked',
    );
    expect(find.text('Enter Privacy PIN'), findsOneWidget);
    expect(find.byType(ThreadPane, skipOffstage: false), findsNothing);
    expect(find.byType(CatalogPane, skipOffstage: false), findsNothing);
    expect(
      container.exists(
        threadProvider((sourceId: 'fourchan', boardId: 'g', threadId: '100')),
      ),
      isFalse,
    );

    container.read(stealthLockAuthenticatedProvider.notifier).state = true;
    await tester.pumpAndSettle();
    expect(openingPost(100), findsOneWidget);
  });

  testWidgets('a link waits behind onboarding', (tester) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const OrbixaApp(initialLocation: '/board/fourchan/g'),
      ),
    );
    await tester.pump();
    expect(find.byType(OrbixaShell), findsNothing);
    expect(find.byType(CatalogPane, skipOffstage: false), findsNothing);
  });
}
