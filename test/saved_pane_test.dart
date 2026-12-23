import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/library_service.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/saved/saved_pane.dart';

void main() {
  late OrbixaDatabase db;
  late ProviderContainer container;
  var opened = 0;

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
    await tester.pumpAndSettle();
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
}
