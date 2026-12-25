import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/boards/boards_pane.dart';
import 'package:orbixa/features/catalogs/catalog_toolbar.dart';
import 'package:orbixa/features/search/search_pane.dart';
import 'package:orbixa/features/threads/thread_pane.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const board = Board(sourceId: 'fourchan', boardId: 'g', title: 'Technology');
  const source = ImageboardSource(
    id: 'fourchan',
    name: '4chan (Read-Only)',
    baseUrl: 'https://a.4cdn.org',
    softwareType: SourceSoftwareType.fourChan,
    pluginId: 'builtin.fourchan',
    supportsArchives: true,
  );

  testWidgets('a narrow catalog filter names one starred board', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    db.upsertFavorite(
      Favorite(
        id: 'board:fourchan:g',
        kind: FavoriteKind.board,
        sourceId: 'fourchan',
        boardId: 'g',
        title: 'Technology',
        createdAt: DateTime(2026, 12, 23),
      ),
    );
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    container.read(favoritesListProvider.notifier).state = db.getFavorites();

    final controller = TextEditingController();
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              child: CatalogToolbar(
                controller: controller,
                focusNode: focus,
                board: null,
                viewMode: CatalogViewMode.compactList,
                onRefresh: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Filter 1 board...'), findsOneWidget);
    expect(find.text('Filter 1 starred boards...'), findsNothing);
  });

  testWidgets('a narrow search column keeps the site name readable', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sourcesProvider.overrideWith((_) => const [source]),
        boardsProvider.overrideWith((_) async => const [board]),
      ],
    );
    addTearDown(container.dispose);
    container.read(selectedSourceProvider.notifier).state = source;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: SizedBox(width: 280, child: SearchPane())),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Search'), findsOneWidget);
    expect(find.text('4chan (Read-Only)'), findsOneWidget);
    expect(find.byType(BoardsPane), findsOneWidget);
  });

  testWidgets('the split thread pane leaves the title to the column header', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    final op = Post(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: '1',
      postId: '1',
      timestamp: DateTime(2026, 12, 24, 12),
      subject: 'Local Models General',
      commentText: 'Opening post',
      isOp: true,
    );
    final thread = Thread(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: '1',
      subject: 'Local Models General',
      opPost: op,
      posts: [op],
    );
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        threadProvider.overrideWith((_, _) async => thread),
      ],
    );
    addTearDown(container.dispose);
    container.read(selectedThreadSummaryProvider.notifier).state = thread;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: SelectedThreadPane(showTitle: false)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Local Models General'), findsNothing);
    expect(find.textContaining('1 post'), findsOneWidget);
  });
}
