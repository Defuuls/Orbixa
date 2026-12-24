import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/library_service.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/app/widgets/thread_tile.dart';
import 'package:orbixa/features/media/orbixa_cached_image.dart';
import 'package:orbixa/features/saved/saved_pane.dart';

void main() {
  late OrbixaDatabase db;
  late ProviderContainer container;
  var opened = 0;

  /// Pictures never load here, so their spinner never stops.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> open(WidgetTester tester) async {
    opened = 0;
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        boardsProvider.overrideWith((_) async => const []),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(body: SavedPane(onThreadSelected: () => opened++)),
        ),
      ),
    );
    await settle(tester);
  }

  setUp(() => db = OrbixaDatabase.openInMemory());
  tearDown(() => db.close());

  void save(FavoriteKind kind, String title, {String? threadId}) =>
      db.upsertFavorite(
        Favorite(
          id: title,
          kind: kind,
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: threadId,
          title: title,
          subtitle: '/g/',
          createdAt: DateTime(2026, 12, 23),
        ),
      );

  void read(String threadId, {required int hour}) => db.recordHistory(
    BrowsingHistory(
      id: 'fourchan:g:$threadId',
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: threadId,
      title: 'Read $threadId',
      visitedAt: DateTime(2026, 12, 23, hour),
    ),
  );

  testWidgets('bookmarks hold threads, not starred boards', (tester) async {
    save(FavoriteKind.board, 'A board');
    save(FavoriteKind.thread, 'A thread', threadId: '5');
    await open(tester);
    expect(find.text('A board'), findsNothing);
    await tester.tap(find.text('A thread'));
    expect(opened, 1);
    expect(container.read(selectedThreadSummaryProvider)?.threadId, '5');

    await tester.tap(find.byTooltip('Remove bookmark'));
    await tester.pumpAndSettle();
    expect(find.text('No bookmarks yet'), findsOneWidget);
    expect(db.getFavorites().single.title, 'A board');
  });

  testWidgets('history has the thread read last on top', (tester) async {
    read('1', hour: 1);
    read('2', hour: 2);
    await open(tester);
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Read 2')).dy,
      lessThan(tester.getTopLeft(find.text('Read 1')).dy),
    );
    await tester.tap(find.text('Read 1'));
    expect(opened, 1);
    expect(container.read(selectedThreadSummaryProvider)?.threadId, '1');

    container.read(libraryServiceProvider).clearHistoryAndSearch();
    await tester.pumpAndSettle();
    expect(find.text('No history yet'), findsOneWidget);
  });

  testWidgets('a removed bookmark can be put back in its place', (
    tester,
  ) async {
    for (final (index, title) in ['First', 'Second', 'Third'].indexed) {
      db.upsertFavorite(
        Favorite(
          id: title,
          kind: FavoriteKind.thread,
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '$index',
          title: title,
          subtitle: '/g/ • 4 replies',
          thumbnailUrl: 'https://i.example.org/$index.jpg',
          createdAt: DateTime(2026, 12, 23 - index),
        ),
      );
    }
    await open(tester);
    expect(find.byType(ThreadTile), findsNWidgets(3));
    expect(find.byType(OrbixaCachedImage), findsNWidgets(3));
    // The count was the one from the day the thread was saved.
    expect(find.textContaining('replies'), findsNothing);

    await tester.tap(find.byTooltip('Remove bookmark').at(1));
    await settle(tester);
    expect(find.text('Second'), findsNothing);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(db.getFavorites().map((f) => f.title), ['First', 'Second', 'Third']);
    expect(db.getFavorites()[1].thumbnailUrl, 'https://i.example.org/1.jpg');
    expect(find.text('Second'), findsOneWidget);
  });

  testWidgets('the offer to undo follows the last removal, and goes away', (
    tester,
  ) async {
    save(FavoriteKind.thread, 'One', threadId: '1');
    save(FavoriteKind.thread, 'Two', threadId: '2');
    await open(tester);
    await tester.tap(find.byTooltip('Remove bookmark').first);
    await tester.pumpAndSettle();
    final last = db.getFavorites().single.title;
    await tester.tap(find.byTooltip('Remove bookmark'));
    await tester.pumpAndSettle();
    expect(find.text('No bookmarks yet'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(db.getFavorites().single.title, last);

    await tester.tap(find.byTooltip('Remove bookmark'));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
    expect(db.getFavorites(), isEmpty);
  });

  testWidgets('rows fit a narrow screen with large text', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    save(FavoriteKind.thread, 'A long title ' * 10, threadId: '1');
    read('1', hour: 1);
    await open(tester);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('History'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('Read 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
