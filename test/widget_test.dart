import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/media/orbixa_cached_image.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:orbixa/features/settings/settings_screen.dart';
import 'package:orbixa/main.dart';

class _CompletedOnboarding extends OnboardingController {
  @override
  bool build() => true;
}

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
          onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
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
          onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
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

  testWidgets('End-to-end board -> catalog flow', (tester) async {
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
          onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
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
  });

  testWidgets('Bottom navigation bar switches across all 3 tabs cleanly', (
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
          onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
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
    expect(find.byType(NavigationDestination), findsNWidgets(3));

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

    await tapTab('Media');
    expect(find.text('Library'), findsOneWidget);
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
            onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
            boardsProvider.overrideWith((_) async => const [board]),
            catalogProvider.overrideWith((_) async => [sampleThread]),
            starredCatalogProvider.overrideWith((_) async => [sampleThread]),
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
    },
  );

  testWidgets('CatalogPane toggles between compact and full-height card view', (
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
      threadId: '9002',
      subject: 'Orbixa Full Height',
      replyCount: 7,
      imageCount: 2,
      opPost: Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '9002',
        postId: '9002',
        timestamp: DateTime(2026, 12, 13),
        subject: 'Orbixa Full Height',
        commentText: 'Testing full-height image card toggle.',
        isOp: true,
        attachments: const [
          Attachment(
            attachmentId: '1700000000000',
            sourceId: 'fourchan',
            boardId: 'g',
            threadId: '9002',
            postId: '9002',
            filename: 'diagram',
            extension: '.png',
            mimeType: 'image/png',
            mediaUrl: 'https://i.4cdn.org/g/1700000000000.png',
            thumbnailUrl: 'https://i.4cdn.org/g/1700000000000s.jpg',
            width: 1200,
            height: 1600,
            mediaKind: MediaKind.image,
          ),
        ],
      ),
    );

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
          boardsProvider.overrideWith((_) async => const [board]),
          catalogProvider.overrideWith((_) async => [sampleThread]),
        ],
        child: const OrbixaApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('/g/ — Technology'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Starts in compact card mode.
    expect(find.byTooltip('Switch to Full-Height Card View'), findsOneWidget);
    expect(find.byType(AspectRatio), findsNothing);

    // Toggle to full-height card view.
    await tester.tap(find.byTooltip('Switch to Full-Height Card View'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byTooltip('Switch to Compact Card View'), findsOneWidget);
    expect(find.byType(AspectRatio), findsOneWidget);
    final aspectRatio = tester.widget<AspectRatio>(find.byType(AspectRatio));
    expect(aspectRatio.aspectRatio, closeTo(1200 / 1600, 0.001));
    expect(find.text('Orbixa Full Height'), findsOneWidget);

    // Toggle back to compact card view.
    await tester.tap(find.byTooltip('Switch to Compact Card View'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byTooltip('Switch to Full-Height Card View'), findsOneWidget);
    expect(find.byType(AspectRatio), findsNothing);
  });

  testWidgets('ThreadPane displays spoiler and NSFW attachments uncensored', (
    tester,
  ) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);

    const nsfwBoard = Board(
      sourceId: 'fourchan',
      boardId: 'b',
      title: 'Random',
      isNsfw: true,
    );
    final spoilerThread = Thread(
      sourceId: 'fourchan',
      boardId: 'b',
      threadId: '9003',
      subject: 'Uncensored Media',
      replyCount: 1,
      imageCount: 1,
      opPost: Post(
        sourceId: 'fourchan',
        boardId: 'b',
        threadId: '9003',
        postId: '9003',
        timestamp: DateTime(2026, 12, 13),
        subject: 'Uncensored Media',
        commentText: 'Spoiler attachment on NSFW board.',
        isOp: true,
        attachments: const [
          Attachment(
            attachmentId: '1700000000001',
            sourceId: 'fourchan',
            boardId: 'b',
            threadId: '9003',
            postId: '9003',
            filename: 'spoiler',
            extension: '.png',
            mimeType: 'image/png',
            mediaUrl: 'https://i.4cdn.org/b/1700000000001.png',
            thumbnailUrl: 'https://i.4cdn.org/b/1700000000001s.jpg',
            isSpoiler: true,
            mediaKind: MediaKind.image,
          ),
        ],
      ),
    );

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
          boardsProvider.overrideWith((_) async => const [nsfwBoard]),
          catalogProvider.overrideWith((_) async => [spoilerThread]),
          activeThreadProvider.overrideWith((_) async => spoilerThread),
        ],
        child: const OrbixaApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('/b/ — Random'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.text('Uncensored Media'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('SPOILER / 18+'), findsNothing);
    expect(find.byIcon(Icons.visibility_off_outlined), findsNothing);
    expect(find.byType(OrbixaCachedImage), findsWidgets);
  });

  testWidgets('CatalogPane includes all starred and favorited boards', (
    tester,
  ) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);

    const boardG = Board(
      sourceId: 'fourchan',
      boardId: 'g',
      title: 'Technology',
    );
    const boardV = Board(
      sourceId: 'fourchan',
      boardId: 'v',
      title: 'Video Games',
    );
    db.upsertFavorite(
      Favorite(
        id: boardG.scopedId,
        kind: FavoriteKind.board,
        sourceId: boardG.sourceId,
        boardId: boardG.boardId,
        title: '/g/ — Technology',
        subtitle: 'Technology',
        createdAt: DateTime(2026, 12, 13),
      ),
    );
    db.upsertFavorite(
      Favorite(
        id: boardV.scopedId,
        kind: FavoriteKind.board,
        sourceId: boardV.sourceId,
        boardId: boardV.boardId,
        title: '/v/ — Video Games',
        subtitle: 'Video Games',
        createdAt: DateTime(2026, 12, 13),
      ),
    );

    final threadG = Thread(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: '9101',
      subject: 'Starred Tech Thread',
      replyCount: 4,
      imageCount: 1,
      lastModified: DateTime(2026, 12, 13, 12, 0),
      opPost: Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '9101',
        postId: '9101',
        timestamp: DateTime(2026, 12, 13, 12, 0),
        subject: 'Starred Tech Thread',
        commentText: 'From /g/.',
        isOp: true,
      ),
    );
    final threadV = Thread(
      sourceId: 'fourchan',
      boardId: 'v',
      threadId: '9102',
      subject: 'Starred Games Thread',
      replyCount: 8,
      imageCount: 2,
      lastModified: DateTime(2026, 12, 13, 11, 0),
      opPost: Post(
        sourceId: 'fourchan',
        boardId: 'v',
        threadId: '9102',
        postId: '9102',
        timestamp: DateTime(2026, 12, 13, 11, 0),
        subject: 'Starred Games Thread',
        commentText: 'From /v/.',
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
          onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
          boardsProvider.overrideWith((_) async => const [boardG, boardV]),
          starredCatalogProvider.overrideWith((_) async => [threadG, threadV]),
          catalogProvider.overrideWith((_) async => [threadG]),
        ],
        child: const OrbixaApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Even with no board tapped, CatalogPane shows all starred boards.
    expect(find.text('All Starred (2)'), findsOneWidget);
    expect(find.text('Starred Tech Thread'), findsOneWidget);
    expect(find.text('Starred Games Thread'), findsOneWidget);
    expect(find.text('/g/ • R: 4 • I: 1'), findsOneWidget);
    expect(find.text('/v/ • R: 8 • I: 2'), findsOneWidget);

    // Filter to a single starred board via ChoiceChip, then return to All Starred.
    await tester.tap(find.widgetWithText(ChoiceChip, '/g/'));
    await tester.pumpAndSettle();
    expect(find.text('Starred Tech Thread'), findsOneWidget);
    expect(find.text('Starred Games Thread'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'All Starred (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Starred Tech Thread'), findsOneWidget);
    expect(find.text('Starred Games Thread'), findsOneWidget);
  });
}
