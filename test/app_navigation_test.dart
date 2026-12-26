import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/app_router.dart';
import 'package:orbixa/app/library_service.dart';
import 'package:orbixa/app/orbixa_shell.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/catalogs/catalog_pane.dart';
import 'package:orbixa/features/media/media_library_pane.dart';
import 'package:orbixa/features/media/media_viewer_screen.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:orbixa/features/saved/saved_pane.dart';
import 'package:orbixa/features/search/search_pane.dart';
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
  final threadLoads = <String>[];
  final feedLoads = <String>[];

  Future<void> open(
    WidgetTester tester, {
    String? at,
    Size size = _phone,
    List<Board> starred = const [],
    void Function(ProviderContainer container)? before,
  }) async {
    threadLoads.clear();
    feedLoads.clear();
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
        catalogProvider.overrideWith((_, key) async {
          feedLoads.add(key.boardId);
          return _boards[key.boardId]!;
        }),
        starredCatalogProvider.overrideWith(
          (_) => Stream.value(
            StarredCatalogResult(
              threads: _boards.values.expand((t) => t).toList(),
              totalBoards: starred.length,
            ),
          ),
        ),
        threadProvider.overrideWith((_, key) async {
          threadLoads.add(key.threadId);
          return _boards[key.boardId]!.firstWhere(
            (t) => t.threadId == key.threadId,
          );
        }),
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

  Future<void> openTab(WidgetTester tester, AppTab tab) async {
    await tester.tap(appTab(tab.label));
    await tester.pumpAndSettle();
  }

  Future<void> openDrawer(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Navigation menu'));
    await tester.pumpAndSettle();
  }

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

    test('start at the thread, else the board, else Home', () {
      final thread = _thread(_g, 100);
      expect(locationOf(board: null, thread: null), '/starred');
      expect(locationOf(board: _g, thread: null), '/board/fourchan/g');
      expect(
        locationOf(board: _v, thread: thread),
        '/board/fourchan/v/thread/fourchan/g/100',
      );
    });

    test('stay in the tab they were opened in', () {
      final thread = _thread(_g, 100);
      String at(AppTab tab, {Board? board, Thread? thread}) =>
          locationOf(board: board, thread: thread, tab: tab);
      expect(at(AppTab.search), '/search');
      expect(at(AppTab.search, board: _g), '/search/board/fourchan/g');
      expect(
        at(AppTab.search, board: _g, thread: thread),
        '/search/board/fourchan/g/thread/fourchan/g/100',
      );
      expect(
        at(AppTab.search, thread: thread),
        '/search/thread/fourchan/g/100',
      );
      expect(at(AppTab.saved, board: _g), '/saved');
      expect(
        at(AppTab.saved, board: _g, thread: thread),
        '/saved/thread/fourchan/g/100',
      );
      // Media and Settings show no feeds.
      expect(at(AppTab.media, board: _g), '/board/fourchan/g');
    });
  });

  group('on a phone', () {
    testWidgets('each board and thread is its own page', (tester) async {
      await open(tester, starred: const [_g]);
      expect(location(tester), '/starred');
      await openTab(tester, AppTab.search);
      expect(location(tester), '/search');
      await tapText(tester, '/g/ — Technology');
      expect(location(tester), '/search/board/fourchan/g');
      await tapText(tester, 'Thread 100');
      expect(
        location(tester),
        '/search/board/fourchan/g/thread/fourchan/g/100',
      );
      expect(openingPost(100), findsOneWidget);
    });

    testWidgets('Back goes thread, feed, Search, Home, then leaves the app', (
      tester,
    ) async {
      final exits = watchExit(tester);
      await open(tester, starred: const [_v]);
      await openTab(tester, AppTab.search);
      await tapText(tester, '/g/ — Technology');
      await tapText(tester, 'Thread 100');

      await back(tester);
      expect(location(tester), '/search/board/fourchan/g');
      await back(tester);
      expect(location(tester), '/search');
      expect(find.byType(SearchPane), findsOneWidget);
      await back(tester);
      expect(location(tester), '/starred');
      expect(exits, isEmpty);
      await back(tester);
      expect(exits, hasLength(1));
    });

    testWidgets('the header arrow goes back one page', (tester) async {
      await open(tester, at: '/search/board/fourchan/g');
      await tapText(tester, 'Thread 100');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(location(tester), '/search/board/fourchan/g');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(location(tester), '/search');
      expect(find.byTooltip('Navigation menu'), findsOneWidget);
    });

    testWidgets('each tab stays where it was left', (tester) async {
      await open(tester, starred: const [_g, _v]);
      await tapText(tester, 'Thread 100');
      await openTab(tester, AppTab.search);
      await tapText(tester, '/v/ — Video Games');
      await tapText(tester, 'Thread 7200');
      expect(openingPost(7200), findsOneWidget);

      await openTab(tester, AppTab.home);
      expect(openingPost(100), findsOneWidget);
      // The header and the next launch follow the tab on the screen.
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Thread 100'),
        ),
        findsOneWidget,
      );
      expect(
        container.read(selectedThreadSummaryProvider)?.displayTitle,
        'Thread 100',
      );

      await openTab(tester, AppTab.search);
      expect(openingPost(7200), findsOneWidget);
      expect(container.read(selectedBoardProvider)?.boardId, 'v');
    });

    testWidgets('pressing the open tab goes back to its start', (tester) async {
      await open(tester, at: '/search/board/fourchan/g/thread/fourchan/g/100');
      await openTab(tester, AppTab.search);
      expect(location(tester), '/search');
    });

    testWidgets('only the page on top is loaded', (tester) async {
      await open(tester, at: '/board/fourchan/g/thread/fourchan/g/100');
      expect(find.byType(CatalogPane, skipOffstage: false), findsNothing);
      expect(feedLoads, isEmpty);
      await openTab(tester, AppTab.media);
      expect(find.byType(CatalogPane, skipOffstage: false), findsNothing);
      expect(find.byType(ThreadPane, skipOffstage: false), findsOneWidget);
      await openTab(tester, AppTab.home);
      await back(tester);
      expect(find.byType(CatalogPane), findsOneWidget);
      expect(find.byType(ThreadPane, skipOffstage: false), findsNothing);
    });

    testWidgets('a hidden thread does not refresh itself', (tester) async {
      await open(tester, at: '/board/fourchan/g/thread/fourchan/g/100');
      container.read(threadAutoRefreshProvider.notifier).state = true;
      await tester.pump();
      threadLoads.clear();
      await openTab(tester, AppTab.media);
      await tester.pump(const Duration(seconds: 100));
      expect(threadLoads, isEmpty);
      await openTab(tester, AppTab.home);
      await tester.pump(const Duration(seconds: 46));
      await tester.pumpAndSettle();
      expect(threadLoads, ['100']);
    });

    testWidgets('typed text survives opening a result', (tester) async {
      await open(tester, at: '/search');
      await tester.enterText(find.byType(TextField), 'tech');
      await tester.pump(SearchPane.pause);
      await tester.pumpAndSettle();
      await tapText(tester, '/g/ — Technology');
      expect(location(tester), '/search/board/fourchan/g');
      await back(tester);
      expect(find.widgetWithText(TextField, 'tech'), findsOneWidget);
      expect(find.text('/g/ — Technology'), findsOneWidget);
    });

    testWidgets('a feed opened from Search has no board tabs', (tester) async {
      await open(tester, at: '/search/board/fourchan/g', starred: const [_v]);
      expect(find.text('All'), findsNothing);
    });

    testWidgets('a bookmark opens above Saved', (tester) async {
      await open(
        tester,
        before: (container) => container
            .read(libraryServiceProvider)
            .toggleThread(_boards['g']!.first),
      );
      await openTab(tester, AppTab.saved);
      await tapText(tester, 'Thread 100');
      expect(location(tester), '/saved/thread/fourchan/g/100');
      expect(openingPost(100), findsOneWidget);
      await back(tester);
      expect(find.byType(SavedPane), findsOneWidget);
    });

    testWidgets('a feed stays where it was under a thread', (tester) async {
      await open(tester, at: '/board/fourchan/g');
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
      await open(tester, at: '/search');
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
      await open(tester, at: '/board/fourchan/g');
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
      await tapText(tester, 'All');
      expect(location(tester), '/starred');
      await tapText(tester, '/v/');
      await back(tester);
      expect(location(tester), '/starred');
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

    testWidgets('a thread leaves starred boards to the drawer', (tester) async {
      await open(
        tester,
        at: '/starred/thread/fourchan/g/100',
        starred: const [_g, _v],
      );
      expect(find.byType(ChoiceChip), findsNothing);
      await back(tester);
      await openDrawer(tester);
      await tapText(tester, 'Video Games');
      expect(location(tester), '/board/fourchan/v');
      expect(find.byType(ThreadPane), findsNothing);
    });

    testWidgets('Media and Settings lead back to the open thread', (
      tester,
    ) async {
      final exits = watchExit(tester);
      await open(tester, at: '/thread/fourchan/g/100');
      await openTab(tester, AppTab.media);
      expect(find.byType(MediaLibraryPane), findsOneWidget);
      expect(find.byType(ThreadPane), findsNothing);
      await openDrawer(tester);
      await tapText(tester, 'Settings');
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.byType(OrbixaTabBar), findsNothing);
      await back(tester);
      expect(find.byType(MediaLibraryPane), findsOneWidget);
      await back(tester);
      expect(openingPost(100), findsOneWidget);
      expect(exits, isEmpty);
    });

    testWidgets('the drawer opens a starred board in Home', (tester) async {
      await open(tester, at: '/saved', starred: const [_g, _v]);
      await openDrawer(tester);
      await tapText(tester, 'Video Games');
      expect(location(tester), '/board/fourchan/v');
      expect(find.byType(Drawer), findsNothing);
    });

    testWidgets('the drawer holds the privacy switches', (tester) async {
      await open(tester);
      expect(find.byTooltip('Offline Mode: On'), findsNothing);
      await openDrawer(tester);
      await tapText(tester, 'Offline');
      await tapText(tester, 'Stealth');
      expect(container.read(offlineOnlyProvider), isTrue);
      expect(container.read(stealthPrivacyModeProvider), isTrue);
      await back(tester);
      // The header says so while they are on, and leads back to them.
      final status = find.byTooltip('Offline Mode: On\nStealth Privacy: On');
      await tester.tap(status);
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);
    });

    testWidgets('Back closes the drawer before the page behind it', (
      tester,
    ) async {
      await open(
        tester,
        at: '/thread/fourchan/g/100',
        before: (container) =>
            container.read(offlineOnlyProvider.notifier).state = true,
      );
      await tester.tap(find.byTooltip('Offline Mode: On'));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);
      await back(tester);
      expect(find.byType(Drawer), findsNothing);
      expect(openingPost(100), findsOneWidget);
    });

    testWidgets('a swipe opens the drawer, or goes back on a page', (
      tester,
    ) async {
      await open(tester, at: '/saved');
      await tester.fling(find.byType(SavedPane), const Offset(200, 0), 800);
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);
      // Back closes the drawer, and nothing else.
      await back(tester);
      expect(find.byType(Drawer), findsNothing);
      expect(location(tester), '/saved');
      router(tester).go('/settings');
      await tester.pumpAndSettle();
      await tester.flingFrom(const Offset(5, 400), const Offset(200, 0), 800);
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsNothing);
      expect(location(tester), '/saved');
    });

    testWidgets('the slash key opens the feed with its filter ready', (
      tester,
    ) async {
      await open(tester, at: '/saved');
      container.read(selectedBoardProvider.notifier).state = _g;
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

  group('the tools of Home', () {
    final filter = find.descendant(
      of: find.byType(CatalogPane),
      matching: find.byType(TextField),
    );

    testWidgets('wait behind a button beside the tabs', (tester) async {
      await open(tester, starred: const [_g, _v]);
      expect(filter, findsNothing);
      expect(find.byTooltip('Refresh'), findsNothing);
      await tester.tap(find.byTooltip('Filter and layout'));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(filter).dy,
        greaterThan(tester.getBottomLeft(find.text('All')).dy),
      );
      expect(find.byTooltip('Refresh'), findsOneWidget);
      await tester.tap(find.byTooltip('Close filter and layout'));
      await tester.pumpAndSettle();
      expect(filter, findsNothing);
    });

    testWidgets('stay while a filter is on, and closing them ends it', (
      tester,
    ) async {
      await open(tester, starred: const [_g, _v]);
      container.read(catalogFilterProvider(null).notifier).state = '7100';
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(filter).controller!.text, '7100');
      expect(find.text('Thread 100'), findsNothing);

      await tester.tap(find.byTooltip('Close filter and layout'));
      await tester.pumpAndSettle();
      expect(filter, findsNothing);
      expect(container.read(catalogFilterProvider(null)), '');
      expect(find.text('Thread 100'), findsOneWidget);
    });

    testWidgets('open for the filter shortcut', (tester) async {
      await open(tester, starred: const [_g, _v]);
      container.read(catalogFilterFocusRequestProvider.notifier).state = true;
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(filter).focusNode!.hasFocus, isTrue);
    });

    testWidgets('always show in a feed without tabs', (tester) async {
      await open(tester, at: '/search/board/fourchan/g', starred: const [_v]);
      expect(filter, findsOneWidget);
      expect(find.byTooltip('Filter and layout'), findsNothing);
    });
  });

  group('Home without starred boards', () {
    testWidgets('lets a reader pick boards, then shows their feed', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('Pick your boards'), findsOneWidget);
      expect(find.byType(CatalogPane), findsNothing);
      final done = find.widgetWithText(FilledButton, 'Done');
      expect(tester.widget<FilledButton>(done).onPressed, isNull);

      // A tap on the row stars it, and the picker stays for the next one.
      await tapText(tester, '/g/ — Technology');
      await tester.enterText(find.byType(TextField), 'video');
      await tester.pumpAndSettle();
      expect(find.text('/g/ — Technology'), findsNothing);
      await tapText(tester, '/v/ — Video Games');
      expect(find.textContaining('2 picked'), findsOneWidget);
      expect(location(tester), '/starred');

      await tester.tap(done);
      await tester.pumpAndSettle();
      expect(find.byType(CatalogPane), findsOneWidget);
      expect(find.text('All'), findsOneWidget);
    });

    testWidgets('comes back when the last star is removed', (tester) async {
      await open(tester, starred: const [_g]);
      expect(find.byType(CatalogPane), findsOneWidget);
      container.read(libraryServiceProvider).toggleBoard(_g);
      await tester.pumpAndSettle();
      expect(find.text('Pick your boards'), findsOneWidget);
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
      expect(location(tester), '/starred');
    });

    testWidgets('to a board open its feed', (tester) async {
      await open(tester, at: '/board/fourchan/v');
      expect(find.text('Thread 7100'), findsOneWidget);
      expect(container.read(selectedBoardProvider)?.boardId, 'v');
    });

    testWidgets('that arrive in another tab switch to Home', (tester) async {
      await open(tester, at: '/settings');
      router(tester).go('/thread/fourchan/v/7100');
      await tester.pumpAndSettle();
      expect(openingPost(7100), findsOneWidget);
      expect(find.byType(SettingsScreen), findsNothing);
    });

    testWidgets('on a wide screen open the thread in the reading column', (
      tester,
    ) async {
      await open(tester, at: '/thread/fourchan/g/200', size: _wide);
      expect(find.byType(CatalogPane, skipOffstage: false), findsOneWidget);
      expect(find.byType(CatalogPane), findsNothing);
      expect(openingPost(200), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(CatalogPane), findsOneWidget);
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
      await open(tester, at: '/board/fourchan/g');
      await tapText(tester, 'Thread 100');
      await back(tester);
      await resize(tester, _wide);
      expect(find.byType(CatalogPane, skipOffstage: false), findsOneWidget);
      await resize(tester, _phone);
      expect(location(tester), '/board/fourchan/g');
      expect(find.byType(CatalogPane), findsOneWidget);
    });

    testWidgets('opens what was picked side by side', (tester) async {
      await open(tester, size: _wide, starred: const [_g]);
      await tapText(tester, '/g/');
      await tapText(tester, 'Thread 100');
      await resize(tester, _phone);
      expect(location(tester), '/board/fourchan/g/thread/fourchan/g/100');
      expect(openingPost(100), findsOneWidget);
    });

    testWidgets('waits until Settings is closed', (tester) async {
      await open(tester, size: _wide, starred: const [_g]);
      await tapText(tester, '/g/');
      await openDrawer(tester);
      await tapText(tester, 'Settings');
      await resize(tester, _phone);
      expect(find.byType(SettingsScreen), findsOneWidget);
      await back(tester);
      expect(location(tester), '/board/fourchan/g');
    });

    testWidgets('keeps the media viewer open', (tester) async {
      await open(tester, size: _wide, starred: const [_g]);
      await tapText(tester, '/g/');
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

    testWidgets('Back on a wide screen returns to the catalog, then leaves', (
      tester,
    ) async {
      final exits = watchExit(tester);
      await open(tester, at: '/thread/fourchan/g/100', size: _wide);
      await back(tester);
      expect(exits, isEmpty);
      expect(openingPost(100), findsNothing);
      expect(find.byType(CatalogPane), findsOneWidget);
      await back(tester);
      expect(exits, hasLength(1));
    });
  });

  group('on a wide screen', () {
    testWidgets('the tabs are the floating bottom bar', (tester) async {
      await open(tester, size: _wide, starred: const [_g]);
      expect(find.byType(OrbixaTabBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      for (final tab in AppTab.values.where((t) => t != AppTab.settings)) {
        expect(appTab(tab.label), findsOneWidget);
      }
      await openDrawer(tester);
      expect(
        find.descendant(
          of: find.byType(Drawer),
          matching: find.text('Settings'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('Search opens a board and its thread, and Back retraces them', (
      tester,
    ) async {
      await open(tester, size: _wide, starred: const [_v]);
      await openTab(tester, AppTab.search);
      expect(find.byType(SearchPane), findsOneWidget);
      expect(find.byType(CatalogPane), findsNothing);
      await tapText(tester, '/g/ — Technology');
      expect(location(tester), '/search/board/fourchan/g');
      expect(find.byType(SearchPane), findsNothing);
      expect(find.byType(CatalogPane), findsOneWidget);
      await tapText(tester, 'Thread 100');
      expect(find.byType(SearchPane), findsNothing);
      expect(find.byType(CatalogPane), findsNothing);
      expect(openingPost(100), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(CatalogPane), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(SearchPane), findsOneWidget);

      await tapText(tester, '/g/ — Technology');
      await tapText(tester, 'Thread 100');
      await resize(tester, _phone);
      expect(
        location(tester),
        '/search/board/fourchan/g/thread/fourchan/g/100',
      );
    });

    testWidgets('Saved opens its thread and Back restores the list', (
      tester,
    ) async {
      await open(
        tester,
        size: _wide,
        before: (container) => container
            .read(libraryServiceProvider)
            .toggleThread(_boards['g']!.first),
      );
      await openTab(tester, AppTab.saved);
      await tapText(tester, 'Thread 100');
      expect(find.byType(SavedPane), findsNothing);
      expect(find.byType(CatalogPane), findsNothing);
      expect(openingPost(100), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(SavedPane), findsOneWidget);
      await tapText(tester, 'Thread 100');
      await resize(tester, _phone);
      expect(location(tester), '/saved/thread/fourchan/g/100');
    });

    testWidgets('picking Search brings back a list that was hidden', (
      tester,
    ) async {
      await open(
        tester,
        size: const Size(820, 1100),
        at: '/thread/fourchan/g/100',
        before: (container) =>
            container.read(tabletLeftCollapsedProvider.notifier).state = true,
      );
      expect(openingPost(100), findsOneWidget);
      await openTab(tester, AppTab.search);
      expect(find.byType(SearchPane), findsOneWidget);
      expect(tester.takeException(), isNull);
      await resize(tester, _wide);
      expect(find.byType(SearchPane), findsOneWidget);
    });

    testWidgets('Ctrl and a number opens a tab', (tester) async {
      await open(tester, size: _wide);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();
      expect(find.byType(SavedPane), findsOneWidget);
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
