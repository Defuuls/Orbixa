import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/catalogs/catalog_pane.dart';
import 'package:orbixa/features/catalogs/catalog_refresh.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const board = Board(sourceId: 'fourchan', boardId: 'g', title: 'Technology');

  Thread thread(String id, String subject, {String boardId = 'g'}) {
    final op = Post(
      sourceId: 'fourchan',
      boardId: boardId,
      threadId: id,
      postId: id,
      timestamp: DateTime(2026, 12, 14, 12, 0),
      subject: subject,
      commentText: subject,
      isOp: true,
    );
    return Thread(
      sourceId: 'fourchan',
      boardId: boardId,
      threadId: id,
      subject: subject,
      lastModified: DateTime(2026, 12, 14, 12, 5),
      opPost: op,
      posts: [op],
    );
  }

  group('diffCatalogRefresh', () {
    test('counts new ids and threads whose bump position changed', () {
      final onScreen = [
        thread('1', 'Alpha'),
        thread('2', 'Bravo'),
        thread('3', 'Charlie'),
      ];
      final fetched = [
        thread('4', 'Delta'),
        thread('2', 'Bravo'),
        thread('1', 'Alpha'),
      ];
      final diff = diffCatalogRefresh(onScreen, fetched);
      expect(diff.newThreadCount, 1);
      expect(diff.bumpedThreadCount, 1);
      expect(diff.droppedThreadCount, 1);
      expect(diff.changeCount, 2);
      expect(diff.shouldHold, isTrue);
      expect(diff.pillLabel, '2 new threads');
    });

    test('threads that only shift down are not counted', () {
      final old = [for (var i = 0; i < 100; i++) thread('$i', 'T$i')];
      final diff = diffCatalogRefresh(old, [
        thread('new', 'New'),
        old[70],
        ...old.where((t) => t.threadId != '70'),
      ]);
      expect(diff.newThreadCount, 1);
      expect(diff.bumpedThreadCount, 1);
      expect(diff.droppedThreadCount, 0);
    });

    test('a reversed feed moves all but one', () {
      final old = [for (var i = 0; i < 5; i++) thread('$i', 'T$i')];
      expect(
        diffCatalogRefresh(old, old.reversed.toList()).bumpedThreadCount,
        4,
      );
    });

    test('does not hold when order and membership are unchanged', () {
      final threads = [thread('1', 'Alpha'), thread('2', 'Bravo')];
      final diff = diffCatalogRefresh(threads, [
        thread('1', 'Alpha'),
        thread('2', 'Bravo'),
      ]);
      expect(diff.shouldHold, isFalse);
      expect(diff.pillCount, 0);
    });
  });

  Future<ProviderContainer> pumpCatalog(
    WidgetTester tester, {
    required List overrides,
    Board? selectedBoard = board,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    tester.view.physicalSize = const Size(800, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db), ...overrides],
    );
    addTearDown(container.dispose);
    if (selectedBoard != null) {
      container.read(selectedBoardProvider.notifier).state = selectedBoard;
    }

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SelectedCatalogPane())),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets(
    'refresh keeps on-screen order and PageStorage key until the pill is tapped',
    (tester) async {
      var threads = [
        thread('1', 'First card'),
        thread('2', 'Second card'),
        for (var i = 3; i <= 12; i++) thread('$i', 'Filler $i'),
      ];
      await pumpCatalog(
        tester,
        overrides: [
          catalogProvider.overrideWith(
            (_, _) async => List<Thread>.of(threads),
          ),
        ],
      );

      expect(find.text('First card'), findsWidgets);
      expect(
        find.byKey(const PageStorageKey<String>('catalog_scroll_fourchan:g')),
        findsOneWidget,
      );

      await tester.drag(find.byType(ListView), const Offset(0, -320));
      await tester.pumpAndSettle();
      final list = tester.widget<ListView>(find.byType(ListView));
      final offsetBefore = list.controller!.offset;
      expect(offsetBefore, greaterThan(0));

      final refreshed = [
        thread('99', 'Brand new bump'),
        thread('2', 'Second card'),
        thread('1', 'First card'),
        for (var i = 3; i <= 12; i++) thread('$i', 'Filler $i'),
      ];
      final expectedPill = diffCatalogRefresh(threads, refreshed).pillLabel;
      threads = refreshed;
      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();

      expect(find.text('Brand new bump'), findsNothing);
      expect(find.text('First card', skipOffstage: false), findsWidgets);
      expect(find.text(expectedPill), findsOneWidget);
      expect(
        find.byKey(const PageStorageKey<String>('catalog_scroll_fourchan:g')),
        findsOneWidget,
      );
      expect(
        tester.widget<ListView>(find.byType(ListView)).controller!.offset,
        offsetBefore,
      );

      await tester.tap(find.byKey(const ValueKey('catalog_refresh_pill')));
      await tester.pumpAndSettle();

      expect(find.text('Brand new bump', skipOffstage: false), findsWidgets);
      expect(find.byKey(const ValueKey('catalog_refresh_pill')), findsNothing);
    },
  );

  testWidgets('pull-to-refresh holds the catalog until the pill is tapped', (
    tester,
  ) async {
    var threads = [thread('1', 'Hold me'), thread('2', 'Stay put')];
    await pumpCatalog(
      tester,
      overrides: [
        catalogProvider.overrideWith((_, _) async => List<Thread>.of(threads)),
      ],
    );

    threads = [thread('3', 'Arrived later'), thread('1', 'Hold me')];
    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(find.text('Hold me'), findsWidgets);
    expect(find.text('Arrived later'), findsNothing);
    expect(find.byKey(const ValueKey('catalog_refresh_pill')), findsOneWidget);
    final pill = tester.getRect(
      find.byKey(const ValueKey('catalog_refresh_pill')),
    );
    final held = tester.getRect(find.text('Hold me').first);
    expect(held.top, greaterThanOrEqualTo(pill.bottom));

    await tester.tap(find.byKey(const ValueKey('catalog_refresh_pill')));
    await tester.pumpAndSettle();
    expect(find.text('Arrived later'), findsWidgets);
  });

  testWidgets(
    'starred refresh holds order and keeps the partial-failure summary',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);
      db.upsertFavorite(
        Favorite(
          id: 'fourchan:g',
          kind: FavoriteKind.board,
          sourceId: 'fourchan',
          boardId: 'g',
          title: 'Technology',
          createdAt: DateTime(2026, 12, 14),
        ),
      );
      db.upsertFavorite(
        Favorite(
          id: 'fourchan:v',
          kind: FavoriteKind.board,
          sourceId: 'fourchan',
          boardId: 'v',
          title: 'Video Games',
          createdAt: DateTime(2026, 12, 14),
        ),
      );

      var result = StarredCatalogResult(
        threads: [
          thread('10', 'Starred original'),
          thread('11', 'Starred second', boardId: 'v'),
        ],
        totalBoards: 2,
      );

      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          starredCatalogProvider.overrideWith((_) => Stream.value(result)),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: SelectedCatalogPane())),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Starred original'), findsWidgets);

      result = StarredCatalogResult(
        threads: [
          thread('12', 'Starred incoming'),
          thread('10', 'Starred original'),
        ],
        totalBoards: 2,
        failures: [
          StarredBoardFailure(
            sourceId: 'fourchan',
            boardId: 'v',
            title: 'Video Games',
            error: Exception('timeout'),
          ),
        ],
      );
      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();

      expect(find.text('Starred original'), findsWidgets);
      expect(find.text('Starred incoming'), findsNothing);
      expect(
        find.byKey(const ValueKey('catalog_refresh_pill')),
        findsOneWidget,
      );
      expect(
        find.text("1 of 2 starred boards didn't load (/v/)."),
        findsOneWidget,
      );
      expect(
        find.byKey(const PageStorageKey<String>('catalog_scroll_starred')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('catalog_refresh_pill')));
      await tester.pumpAndSettle();
      expect(find.text('Starred incoming'), findsWidgets);
      expect(
        find.text("1 of 2 starred boards didn't load (/v/)."),
        findsOneWidget,
      );
    },
  );

  testWidgets('paged board refresh holds the current page until apply', (
    tester,
  ) async {
    var page = BoardPage(
      pageNumber: 1,
      threads: [thread('1', 'Page first'), thread('2', 'Page second')],
      hasNextPage: true,
    );
    final container = await pumpCatalog(
      tester,
      overrides: [
        catalogProvider.overrideWith(
          (_, _) async => [
            thread('1', 'Page first'),
            thread('2', 'Page second'),
          ],
        ),
        boardPageProvider.overrideWith((_, _) async => page),
      ],
    );
    container.read(usePagedBoardViewProvider.notifier).state = true;
    await tester.pumpAndSettle();
    expect(find.text('Page first'), findsWidgets);

    page = BoardPage(
      pageNumber: 1,
      threads: [thread('8', 'Page incoming'), thread('1', 'Page first')],
      hasNextPage: true,
    );
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();

    expect(find.text('Page first'), findsWidgets);
    expect(find.text('Page incoming'), findsNothing);
    expect(find.byKey(const ValueKey('catalog_refresh_pill')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('catalog_refresh_pill')));
    await tester.pumpAndSettle();
    expect(find.text('Page incoming'), findsWidgets);
  });
}
