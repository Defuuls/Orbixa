import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/media/thread_reels_screen.dart';
import 'package:orbixa/features/settings/settings_screen.dart';
import 'package:orbixa/main.dart';

void main() {
  testWidgets('Phone layout renders bottom navigation bar', (tester) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);

    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          boardsProvider.overrideWith(
            (ref) async => const [
              Board(sourceId: 'fourchan', boardId: 'g', title: 'Technology'),
            ],
          ),
        ],
        child: const OrbixaApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Orbixa'), findsOneWidget);
    expect(find.text('/g/ — Technology'), findsOneWidget);
  });

  testWidgets('Tablet layout renders three-panel view', (tester) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          boardsProvider.overrideWith(
            (ref) async => const [
              Board(sourceId: 'fourchan', boardId: 'g', title: 'Technology'),
            ],
          ),
        ],
        child: const OrbixaApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Select a board to browse its catalog.'), findsOneWidget);
    expect(
      find.text('Select a thread from the catalog to read.'),
      findsOneWidget,
    );
  });

  testWidgets('ThreadReelsScreen swipes vertically between threads per board', (
    tester,
  ) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);

    const board = Board(
      sourceId: 'fourchan',
      boardId: 'g',
      title: 'Technology',
    );
    final t1 = Thread(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: '101',
      subject: 'First Reel Thread',
      replyCount: 5,
      opPost: Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '101',
        postId: '101',
        timestamp: DateTime(2026, 12, 12),
        subject: 'First Reel Thread',
        commentText: 'Reel 1 content',
        isOp: true,
      ),
    );
    final t2 = Thread(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: '102',
      subject: 'Second Reel Thread',
      replyCount: 8,
      opPost: Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '102',
        postId: '102',
        timestamp: DateTime(2026, 12, 12),
        subject: 'Second Reel Thread',
        commentText: 'Reel 2 content',
        isOp: true,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          home: ThreadReelsScreen(board: board, threads: [t1, t2]),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('/g/ • 1/2'), findsOneWidget);
    expect(find.text('First Reel Thread'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    expect(find.text('Archive'), findsOneWidget);

    await tester.fling(find.byType(PageView), const Offset(0, -400), 1000);
    await tester.pumpAndSettle();

    expect(find.text('/g/ • 2/2'), findsOneWidget);
    expect(find.text('Second Reel Thread'), findsOneWidget);
  });

  testWidgets('End-to-end board -> catalog -> Reels launch flow', (
    tester,
  ) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);

    const board = Board(
      sourceId: 'fourchan',
      boardId: 'g',
      title: 'Technology',
    );
    final sampleThread = Thread(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: '9001',
      subject: 'Orbixa Integration',
      replyCount: 3,
      opPost: Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '9001',
        postId: '9001',
        timestamp: DateTime(2026, 12, 12),
        subject: 'Orbixa Integration',
        commentText: 'Testing full end-to-end flow.',
        isOp: true,
      ),
    );

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          boardsProvider.overrideWith((_) async => const [board]),
          catalogProvider.overrideWith((_) async => [sampleThread]),
        ],
        child: const OrbixaApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('/g/ — Technology'));
    await tester.pumpAndSettle();
    expect(find.text('Orbixa Integration'), findsOneWidget);

    await tester.tap(find.byTooltip('Immersive Reels'));
    await tester.pumpAndSettle();
    expect(find.text('/g/ • 1/1'), findsOneWidget);
  });

  testWidgets('Bottom navigation bar switches across all 5 tabs cleanly', (
    tester,
  ) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);

    tester.view.physicalSize = const Size(420, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          boardsProvider.overrideWith(
            (_) async => const [
              Board(sourceId: 'fourchan', boardId: 'g', title: 'Technology'),
            ],
          ),
        ],
        child: const OrbixaApp(),
      ),
    );
    await tester.pumpAndSettle();

    final navBar = find.byType(NavigationBar);
    expect(navBar, findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(5));

    Future<void> tapTab(String label) async {
      await tester.tap(find.descendant(of: navBar, matching: find.text(label)));
      await tester.pumpAndSettle();
    }

    // Browse sub-steps: Boards -> Catalog -> Thread
    await tester.tap(find.text('Catalog'));
    await tester.pumpAndSettle();
    expect(find.text('Select a board to browse its catalog.'), findsOneWidget);

    await tester.tap(find.text('Thread'));
    await tester.pumpAndSettle();
    expect(
      find.text('Select a thread from the catalog to read.'),
      findsOneWidget,
    );

    await tapTab('Reels');
    expect(
      find.text('Select a board first to scroll its threads in Reels.'),
      findsOneWidget,
    );

    await tapTab('Media');
    expect(find.byType(NavigationBar), findsOneWidget);

    await tapTab('Saved');
    expect(find.text('Archives'), findsOneWidget);
    expect(find.text('Downloads'), findsOneWidget);

    await tapTab('Settings');
    expect(find.text('Privacy & Safety'), findsOneWidget);

    await tapTab('Browse');
    await tester.tap(find.text('Boards'));
    await tester.pumpAndSettle();
    expect(find.text('/g/ — Technology'), findsOneWidget);
  });

  testWidgets(
    'Phone flow: subscribe board, open catalog, favorite thread, open from Settings',
    (tester) async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      const board = Board(
        sourceId: 'fourchan',
        boardId: 'g',
        title: 'Technology',
      );
      final opPost = Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '9001',
        postId: '9001',
        timestamp: DateTime(2026, 12, 12),
        subject: 'Orbixa Fav Test',
        commentText: 'Testing board subscribe and thread favorite.',
        isOp: true,
      );
      final sampleThread = Thread(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '9001',
        subject: 'Orbixa Fav Test',
        replyCount: 3,
        opPost: opPost,
        posts: [opPost],
      );

      tester.view.physicalSize = const Size(420, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            boardsProvider.overrideWith((_) async => const [board]),
            catalogProvider.overrideWith((_) async => [sampleThread]),
            activeThreadProvider.overrideWith((_) async => sampleThread),
          ],
          child: const OrbixaApp(),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Subscribe to /g/ board in BoardsPane.
      await tester.tap(find.byTooltip('Subscribe to /g/'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Unsubscribe from /g/'), findsOneWidget);

      // 2. Tap /g/ board -> automatically switches to Catalog tab.
      await tester.tap(find.text('/g/ — Technology'));
      await tester.pumpAndSettle();
      expect(find.text('Orbixa Fav Test'), findsOneWidget);

      // 3. Favorite the thread directly from CatalogPane.
      await tester.tap(find.byTooltip('Save to Favorites').first);
      await tester.pumpAndSettle();
      expect(db.getFavorites().length, 2);

      // 4. Tap the thread -> automatically switches to Thread tab.
      await tester.tap(find.text('Orbixa Fav Test'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove from Favorites'), findsWidgets);

      // 5. Switch to Settings and verify both favorites are listed & clickable.
      final navBar = find.byType(NavigationBar);
      await tester.tap(
        find.descendant(of: navBar, matching: find.text('Settings')),
      );
      await tester.pumpAndSettle();

      // Scroll down to Favorites and tap the saved thread favorite.
      final settingsList = find
          .descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Favorites (2)'),
        200,
        scrollable: settingsList,
      );
      expect(find.text('Favorites (2)'), findsOneWidget);
      final favItem = find.descendant(
        of: find.byType(SettingsScreen),
        matching: find.text('Orbixa Fav Test'),
      );
      await tester.scrollUntilVisible(favItem, 200, scrollable: settingsList);
      await tester.tap(favItem);
      await tester.pumpAndSettle();

      // Should navigate directly back to Browse -> Thread.
      expect(tester.widget<NavigationBar>(navBar).selectedIndex, 0);
      expect(find.text('No.9001'), findsOneWidget);

      // Reels tab should now load the active board's Reels feed directly.
      await tester.tap(
        find.descendant(of: navBar, matching: find.text('Reels')),
      );
      await tester.pumpAndSettle();
      expect(find.text('/g/ • 1/1'), findsOneWidget);
    },
  );
}
