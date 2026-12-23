import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/orbixa_shell.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/app/widgets/linkified_text.dart';
import 'package:orbixa/features/boards/boards_pane.dart';
import 'package:orbixa/features/catalogs/catalog_pane.dart';
import 'package:orbixa/features/media/orbixa_cached_image.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:orbixa/features/settings/settings_screen.dart';
import 'package:orbixa/features/threads/thread_pane.dart';
import 'package:orbixa/main.dart';
import 'package:orbixa/platform/platform_bridge.dart';
import 'package:orbixa/plugins/registry/plugin_registry.dart';
import 'package:orbixa/services/board_thread_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CompletedOnboarding extends OnboardingController {
  @override
  bool build() => true;
}

void main() {
  test('a far image steps the thread toward the post that owns it', () {
    final towardEnd = nextPostRevealOffset(
      pixels: 120,
      minExtent: 0,
      maxExtent: 8000,
      viewport: 700,
      targetIndex: 40,
      itemCount: 50,
      nearestBuiltIndex: 1,
    );
    expect(towardEnd, greaterThan(120));

    final towardStart = nextPostRevealOffset(
      pixels: 6000,
      minExtent: 0,
      maxExtent: 8000,
      viewport: 700,
      targetIndex: 2,
      itemCount: 50,
      nearestBuiltIndex: 30,
    );
    expect(towardStart, lessThan(6000));

    final unseenTail = nextPostRevealOffset(
      pixels: 0,
      minExtent: 0,
      maxExtent: 4900,
      viewport: 700,
      targetIndex: 49,
      itemCount: 50,
      nearestBuiltIndex: null,
    );
    expect(unseenTail, 4900);
  });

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

    expect(find.byType(OrbixaTabBar), findsOneWidget);
    expect(find.byType(BoardsPane), findsOneWidget);
    expect(find.text('/g/'), findsOneWidget);
  });

  testWidgets(
    'Phone reader keeps boards and catalog chrome below the app bar',
    (tester) async {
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
          commentText: 'Testing phone reader chrome.',
          isOp: true,
        ),
      );

      tester.view.physicalSize = const Size(390, 844);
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

      final appBarBottom = tester.getRect(find.byType(AppBar)).bottom;
      final sourceTop = tester
          .getRect(find.byType(DropdownButtonFormField<String>))
          .top;
      expect(sourceTop, greaterThanOrEqualTo(appBarBottom - 0.5));

      await tester.tap(find.byKey(const ValueKey('board-row-fourchan:g')));
      await tester.pumpAndSettle();

      expect(find.text('Search /g/'), findsOneWidget);
      final searchTop = tester.getRect(find.text('Search /g/')).top;
      expect(
        searchTop,
        greaterThanOrEqualTo(tester.getRect(find.byType(AppBar)).bottom - 0.5),
      );
      expect(find.text('Orbixa Integration'), findsOneWidget);
    },
  );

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

    expect(find.byType(OrbixaTabBar), findsNothing);
    expect(find.byType(NavigationRail), findsOneWidget);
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

    await tester.tap(find.byKey(const ValueKey('board-row-fourchan:g')));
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

    final navBar = find.byType(OrbixaTabBar);
    expect(navBar, findsOneWidget);
    expect(find.bySemanticsLabel('Browse'), findsWidgets);
    expect(find.bySemanticsLabel('Media'), findsOneWidget);
    expect(find.bySemanticsLabel('Settings'), findsOneWidget);

    Future<void> tapTab(String label) async {
      await tester.tap(
        find.descendant(of: navBar, matching: find.bySemanticsLabel(label)),
      );
      await tester.pumpAndSettle();
    }

    expect(find.byTooltip('Back'), findsNothing);
    expect(find.text('/g/'), findsOneWidget);

    await tapTab('Media');
    expect(find.text('Library'), findsOneWidget);
    expect(find.text('Archives'), findsNothing);
    expect(find.text('Downloads'), findsOneWidget);

    await tapTab('Settings');
    expect(find.text('Privacy'), findsOneWidget);
    expect(find.text('Destinations'), findsOneWidget);

    await tapTab('Browse');
    expect(find.text('/g/'), findsOneWidget);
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
            starredCatalogProvider.overrideWith(
              (_) async =>
                  StarredCatalogResult(threads: [sampleThread], totalBoards: 1),
            ),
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
      await tester.tap(find.byKey(const ValueKey('board-row-fourchan:g')));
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

      // 5. Switch to Settings → About and verify both favorites are listed & clickable.
      final navBar = find.byType(OrbixaTabBar);
      await tester.tap(
        find.descendant(
          of: navBar,
          matching: find.bySemanticsLabel('Settings'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('About'));
      await tester.pumpAndSettle();

      // Scroll down to Favorites and tap the saved thread favorite.
      final settingsList = find
          .descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          )
          .last;
      await tester.scrollUntilVisible(
        find.text('Favorites (2)'),
        200,
        scrollable: settingsList,
      );
      expect(find.text('Favorites (2)'), findsOneWidget);
      final favItem = find.descendant(
        of: find.byType(SettingsScreen).last,
        matching: find.text('Orbixa Fav Test'),
      );
      await tester.scrollUntilVisible(favItem, 200, scrollable: settingsList);
      await tester.drag(settingsList, const Offset(0, -140));
      await tester.pumpAndSettle();
      await tester.tap(favItem);
      await tester.pumpAndSettle();

      // Should navigate directly back to Browse -> Thread.
      expect(tester.widget<OrbixaTabBar>(navBar).selectedIndex, 0);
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

    await tester.tap(find.byKey(const ValueKey('board-row-fourchan:g')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Starts in compact OP-row mode.
    expect(find.byTooltip('Switch to Full-Height Card View'), findsOneWidget);

    // Toggle to full-height card view.
    await tester.tap(find.byTooltip('Switch to Full-Height Card View'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byTooltip('Switch to Compact Card View'), findsOneWidget);
    final frame = tester.getRect(
      find.descendant(
        of: find.byType(CatalogPane),
        matching: find.byType(OrbixaCachedImage),
      ),
    );
    expect(frame.height / frame.width, closeTo(1600 / 1200, 0.02));
    final pane = tester.getRect(find.byType(CatalogPane));
    expect(frame.left - pane.left, greaterThan(8));
    expect(pane.right - frame.right, greaterThan(8));
    expect(find.text('Orbixa Full Height'), findsOneWidget);

    // Toggle back to compact card view.
    await tester.tap(find.byTooltip('Switch to Compact Card View'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byTooltip('Switch to Full-Height Card View'), findsOneWidget);
  });

  testWidgets('Full-height portrait video stays centered on a landscape iPad', (
    tester,
  ) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);

    const board = Board(
      sourceId: 'fourchan',
      boardId: 'gif',
      title: 'Adult GIF',
    );
    final sampleThread = Thread(
      sourceId: 'fourchan',
      boardId: 'gif',
      threadId: '31573615',
      subject: 'India thread',
      replyCount: 292,
      imageCount: 136,
      opPost: Post(
        sourceId: 'fourchan',
        boardId: 'gif',
        threadId: '31573615',
        postId: '31573615',
        timestamp: DateTime(2026, 12, 18),
        subject: 'India thread',
        commentText: 'SAAAAAAAAR!!! Poop must flow',
        isOp: true,
        attachments: const [
          Attachment(
            attachmentId: '1797556953633683',
            sourceId: 'fourchan',
            boardId: 'gif',
            threadId: '31573615',
            postId: '31573615',
            filename: 'clip',
            extension: 'mp4',
            mimeType: 'video/mp4',
            mediaUrl: 'https://i.4cdn.org/gif/1797556953633683.mp4',
            thumbnailUrl: 'https://i.4cdn.org/gif/1797556953633683s.jpg',
            width: 320,
            height: 568,
            mediaKind: MediaKind.video,
          ),
        ],
      ),
    );

    tester.view.physicalSize = const Size(1194, 834);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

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

    await tester.tap(find.byKey(const ValueKey('board-row-fourchan:gif')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final toFullHeight = find.byTooltip('Switch to Full-Height Card View');
    if (toFullHeight.evaluate().isNotEmpty) {
      await tester.tap(toFullHeight);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    }

    final frame = tester.getRect(find.byType(OrbixaCachedImage));
    final pane = tester.getRect(find.byType(CatalogPane));
    expect(frame.height / frame.width, closeTo(568 / 320, 0.02));
    expect(frame.height, lessThanOrEqualTo(460));
    expect(frame.left - pane.left, greaterThan(8));
    expect(pane.right - frame.right, greaterThan(8));
    final badge = tester.getRect(find.text('Video'));
    expect(badge.right, lessThanOrEqualTo(frame.right));
    expect(badge.left, greaterThanOrEqualTo(frame.left));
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
    final spoilerOp = Post(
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
    );
    final spoilerThread = Thread(
      sourceId: 'fourchan',
      boardId: 'b',
      threadId: '9003',
      subject: 'Uncensored Media',
      replyCount: 1,
      imageCount: 1,
      opPost: spoilerOp,
      posts: [spoilerOp],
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

    await tester.tap(find.byKey(const ValueKey('board-row-fourchan:b')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.text('Uncensored Media'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.textContaining('#9003'), findsWidgets);
    expect(find.text('Spoiler attachment on NSFW board.'), findsWidgets);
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
          starredCatalogProvider.overrideWith(
            (_) async => StarredCatalogResult(
              threads: [threadG, threadV],
              totalBoards: 2,
            ),
          ),
          catalogProvider.overrideWith((_) async => [threadG]),
        ],
        child: const OrbixaApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Even with no board tapped, CatalogPane shows all starred boards.
    // ThreadPane also shows All Starred chips when subscribed boards exist.
    final catalogAllStarred = find.descendant(
      of: find.byType(CatalogPane),
      matching: find.text('All Starred'),
    );
    expect(catalogAllStarred, findsOneWidget);
    expect(find.text('Starred Tech Thread'), findsOneWidget);
    expect(find.text('Starred Games Thread'), findsOneWidget);
    expect(find.text('/g/'), findsWidgets);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('/v/'), findsWidgets);
    expect(find.text('8'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);

    // Filter to a single starred board via ChoiceChip, then return to All Starred.
    await tester.tap(find.byKey(const ValueKey('catalog_star_tab_/g/')));
    await tester.pumpAndSettle();
    expect(find.text('Starred Tech Thread'), findsOneWidget);
    expect(find.text('Starred Games Thread'), findsNothing);

    await tester.tap(catalogAllStarred);
    await tester.pumpAndSettle();
    expect(find.text('Starred Tech Thread'), findsOneWidget);
    expect(find.text('Starred Games Thread'), findsOneWidget);
  });

  test('Persisted UI preferences survive ProviderContainer restart', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db1 = OrbixaDatabase.openInMemory();
    addTearDown(db1.close);

    final c1 = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db1),
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
    );
    addTearDown(c1.dispose);

    c1.read(showNsfwBoardsProvider.notifier).state = false;
    c1.read(catalogCardStyleProvider.notifier).state =
        CatalogCardStyle.fullHeightMedia;
    c1.read(mutedKeywordsProvider.notifier).state = ['spam'];
    c1.read(hiddenThreadIdsProvider.notifier).state = ['fourchan:g:123'];

    final db2 = OrbixaDatabase.openInMemory();
    addTearDown(db2.close);
    final c2 = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db2),
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
    );
    addTearDown(c2.dispose);

    expect(c2.read(showNsfwBoardsProvider), isFalse);
    expect(c2.read(catalogCardStyleProvider), CatalogCardStyle.fullHeightMedia);
    expect(c2.read(mutedKeywordsProvider), ['spam']);
    expect(c2.read(hiddenThreadIdsProvider), ['fourchan:g:123']);
  });

  testWidgets('CatalogPane hides and restores individual threads', (
    tester,
  ) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);

    const board = Board(
      sourceId: 'fourchan',
      boardId: 'g',
      title: 'Technology',
    );
    final thread1 = Thread(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: '9201',
      subject: 'Visible Thread',
      opPost: Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '9201',
        postId: '9201',
        timestamp: DateTime(2026, 12, 13),
        subject: 'Visible Thread',
        commentText: 'First thread.',
        isOp: true,
      ),
    );
    final thread2 = Thread(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: '9202',
      subject: 'Thread To Hide',
      opPost: Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '9202',
        postId: '9202',
        timestamp: DateTime(2026, 12, 13),
        subject: 'Thread To Hide',
        commentText: 'Second thread.',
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
          catalogProvider.overrideWith((_) async => [thread1, thread2]),
        ],
        child: const OrbixaApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('board-row-fourchan:g')));
    await tester.pumpAndSettle();

    expect(find.text('Visible Thread'), findsOneWidget);
    expect(find.text('Thread To Hide'), findsOneWidget);

    await tester.tap(find.byTooltip('Thread options').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hide thread'));
    await tester.pumpAndSettle();

    expect(find.text('Thread To Hide'), findsNothing);
    expect(find.text('1 hidden • Show'), findsOneWidget);

    await tester.tap(find.text('1 hidden • Show'));
    await tester.pumpAndSettle();
    expect(find.text('Thread To Hide'), findsOneWidget);
  });

  testWidgets('SettingsScreen confirms destructive clear actions', (
    tester,
  ) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);

    tester.view.physicalSize = const Size(420, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
          boardsProvider.overrideWith((_) async => const []),
        ],
        child: const OrbixaApp(),
      ),
    );
    await tester.pumpAndSettle();

    final navBar = find.byType(OrbixaTabBar);
    await tester.tap(
      find.descendant(of: navBar, matching: find.bySemanticsLabel('Settings')),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Privacy'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Clear History & Search Index'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear History & Search Index'));
    await tester.pumpAndSettle();

    expect(find.text('Clear History & Search Index?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Clear'));
    await tester.pumpAndSettle();

    expect(
      find.text('Cleared browsing history and FTS5 index'),
      findsOneWidget,
    );
  });

  testWidgets(
    'Tablet GUI renders NavigationRail, panel toggles, and section views',
    (tester) async {
      SharedPreferences.setMockInitialValues({'orbixa_archives_enabled': true});
      final prefs = await SharedPreferences.getInstance();
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
            boardsProvider.overrideWith((_) async => const []),
          ],
          child: const OrbixaApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(NavigationRail), findsOneWidget);
      expect(
        find.text('Select a board to browse its catalog.'),
        findsOneWidget,
      );

      // Collapse and expand Catalog panel.
      await tester.tap(
        find.byTooltip('Toggle Catalog Panel (Ctrl+\\ / Cmd+\\)'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Select a board to browse its catalog.'), findsNothing);

      await tester.tap(
        find.byTooltip('Toggle Catalog Panel (Ctrl+\\ / Cmd+\\)'),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Select a board to browse its catalog.'),
        findsOneWidget,
      );

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Archives'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No Archive Snapshots'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Downloads'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Download Queue Empty'), findsOneWidget);
      expect(find.text('Local Media'), findsOneWidget);
    },
  );

  testWidgets('iPad portrait (768x1024) uses 2-pane NavigationRail layout', (
    tester,
  ) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);

    tester.view.physicalSize = const Size(768, 1024);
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

    // Portrait opens on the board list. The catalog waits until a board is chosen.
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(OrbixaTabBar), findsNothing);
    expect(find.text('/g/'), findsOneWidget);
    expect(find.text('Select a board to browse its catalog.'), findsNothing);
    expect(
      find.text('Select a thread from the catalog to read.'),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey('board-row-fourchan:g')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('board-row-fourchan:g')), findsOneWidget);
    expect(
      find.text('Select a thread from the catalog to read.'),
      findsNothing,
    );
  });

  test(
    'Tablet panel widths and collapse states persist across restarts',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db1 = OrbixaDatabase.openInMemory();
      addTearDown(db1.close);

      final c1 = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db1),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );
      addTearDown(c1.dispose);

      c1.read(tabletLeftPanelWidthProvider.notifier).state = 310.0;
      c1.read(tabletCenterPanelWidthProvider.notifier).state = 420.0;
      c1.read(tabletLeftCollapsedProvider.notifier).state = true;
      c1.read(tabletCatalogCollapsedProvider.notifier).state = true;

      final db2 = OrbixaDatabase.openInMemory();
      addTearDown(db2.close);
      final c2 = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db2),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );
      addTearDown(c2.dispose);

      expect(c2.read(tabletLeftPanelWidthProvider), 310.0);
      expect(c2.read(tabletCenterPanelWidthProvider), 420.0);
      expect(c2.read(tabletLeftCollapsedProvider), isTrue);
      expect(c2.read(tabletCatalogCollapsedProvider), isTrue);
    },
  );

  testWidgets('Rotating from phone to iPad preserves active section', (
    tester,
  ) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);

    tester.view.physicalSize = const Size(420, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
          boardsProvider.overrideWith((_) async => const []),
        ],
        child: const OrbixaApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(OrbixaTabBar),
        matching: find.bySemanticsLabel('Settings'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Privacy'), findsOneWidget);
    expect(find.text('Destinations'), findsOneWidget);

    // Rotate / resize to iPad portrait (820x1180).
    tester.view.physicalSize = const Size(820, 1180);
    await tester.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(OrbixaTabBar), findsNothing);
    expect(find.text('Privacy'), findsOneWidget);
    expect(find.text('Destinations'), findsOneWidget);
  });

  testWidgets(
    'Shell switches between Phone (599px) and Tablet (600px) cleanly',
    (tester) async {
      SharedPreferences.setMockInitialValues({'orbixa_archives_enabled': true});
      final prefs = await SharedPreferences.getInstance();
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      tester.view.physicalSize = const Size(599, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
            boardsProvider.overrideWith((_) async => const []),
          ],
          child: const OrbixaApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(OrbixaTabBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);

      tester.view.physicalSize = const Size(600, 900);
      await tester.pumpAndSettle();

      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(OrbixaTabBar), findsNothing);

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Archives'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No Archive Snapshots'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Downloads'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Download Queue Empty'), findsOneWidget);
      expect(find.text('Local Media'), findsOneWidget);
    },
  );

  testWidgets(
    'iPad landscape (1024x768) renders NavigationRail and a capped Settings column',
    (tester) async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
            boardsProvider.overrideWith((_) async => const []),
          ],
          child: const OrbixaApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(NavigationRail), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Settings'),
        ),
      );
      await tester.pumpAndSettle();

      final settingsBox = tester.getSize(find.byType(SettingsScreen));
      expect(settingsBox.width, greaterThan(720));
      final listViewBox = tester.getSize(
        find.descendant(
          of: find.byType(SettingsScreen),
          matching: find.byType(ListView),
        ),
      );
      expect(listViewBox.width, lessThanOrEqualTo(880));
    },
  );

  testWidgets(
    'Small phone (320x568) renders Onboarding, Browse, Media, and Settings cleanly',
    (tester) async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      const board = Board(
        sourceId: 'fourchan',
        boardId: 'b',
        title: 'Random Discussion',
        isNsfw: true,
      );
      final opPost = Post(
        sourceId: 'fourchan',
        boardId: 'b',
        threadId: '9301',
        postId: '9301',
        timestamp: DateTime(2026, 12, 13),
        subject: 'Small Phone Thread',
        commentText: 'Testing 320x568 phone layout.',
        isOp: true,
      );
      final thread = Thread(
        sourceId: 'fourchan',
        boardId: 'b',
        threadId: '9301',
        subject: 'Small Phone Thread',
        replyCount: 3,
        imageCount: 1,
        opPost: opPost,
        posts: [opPost],
      );

      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            boardsProvider.overrideWith((_) async => const [board]),
            catalogProvider.overrideWith((_) async => [thread]),
            activeThreadProvider.overrideWith((_) async => thread),
          ],
          child: const OrbixaApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Onboarding fits 320x568 without overflow.
      expect(find.text('Sources'), findsOneWidget);
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();

      // Boards -> Catalog -> Thread with AppBar Back button.
      expect(
        find.byKey(const ValueKey('board-row-fourchan:b')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('board-row-fourchan:b')));
      await tester.pumpAndSettle();
      expect(find.text('Small Phone Thread'), findsOneWidget);
      expect(find.byTooltip('Back'), findsOneWidget);

      await tester.tap(find.text('Small Phone Thread'));
      await tester.pumpAndSettle();
      expect(find.text('No.9301'), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Small Phone Thread'), findsOneWidget);

      // Media (Downloads + Archives) and Settings at 320x568.
      final navBar = find.byType(OrbixaTabBar);
      await tester.tap(
        find.descendant(of: navBar, matching: find.bySemanticsLabel('Media')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Downloads'));
      await tester.pumpAndSettle();
      expect(find.text('Download Queue Empty'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: navBar,
          matching: find.bySemanticsLabel('Settings'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Privacy'), findsOneWidget);
      expect(find.text('Destinations'), findsOneWidget);
    },
  );

  testWidgets('Phone landscape (844x390) renders cleanly without overflow', (
    tester,
  ) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);

    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
          boardsProvider.overrideWith((_) async => const []),
        ],
        child: const OrbixaApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Settings'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Privacy'), findsOneWidget);
    expect(find.text('Destinations'), findsOneWidget);
  });

  testWidgets(
    'SettingsScreen allows choosing and resetting download location',
    (tester) async {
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
            boardsProvider.overrideWith((_) async => const []),
            platformBridgeProvider.overrideWithValue(_FakePlatformBridge()),
          ],
          child: const OrbixaApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel('Settings'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Privacy'));
      await tester.pumpAndSettle();

      expect(find.text('Device folder'), findsOneWidget);
      expect(find.text('Downloads stay in the app.'), findsOneWidget);

      await tester.ensureVisible(find.text('Choose'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Optional copies go to Orbixa Saves. Downloads stay in the app.',
        ),
        findsOneWidget,
      );
      expect(find.byTooltip('Clear device folder'), findsOneWidget);

      await tester.ensureVisible(find.byTooltip('Clear device folder'));
      await tester.pumpAndSettle(const Duration(seconds: 5));
      await tester.tap(find.byTooltip('Clear device folder'));
      await tester.pumpAndSettle();

      expect(find.text('Downloads stay in the app.'), findsOneWidget);
    },
  );

  testWidgets(
    'Archive feature is off by default and switch in Settings enables toolbars',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      final opPost = Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '9501',
        postId: '9501',
        timestamp: DateTime(2026, 12, 13),
        subject: 'Archive Toggle Thread',
        commentText: 'Testing archive toolbar toggle.',
        isOp: true,
      );
      final sampleThread = Thread(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '9501',
        subject: 'Archive Toggle Thread',
        replyCount: 1,
        opPost: opPost,
        posts: [opPost],
      );

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
            boardsProvider.overrideWith((_) async => const []),
            selectedThreadSummaryProvider.overrideWithBuild(
              (_, _) => sampleThread,
            ),
            activeThreadProvider.overrideWith((_) async => sampleThread),
          ],
          child: const OrbixaApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Disabled by default: hidden from NavigationRail and ThreadPane toolbar.
      expect(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Archives'),
        ),
        findsNothing,
      );
      expect(find.byTooltip('Preserve Thread'), findsNothing);

      // Turn on in Settings.
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Settings'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Privacy'));
      await tester.pumpAndSettle();

      expect(find.text('Enable Archive Feature'), findsOneWidget);
      await tester.tap(find.text('Enable Archive Feature'));
      await tester.pumpAndSettle();

      expect(prefs.getBool('orbixa_archives_enabled'), isTrue);

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Archives'),
        ),
        findsOneWidget,
      );

      // Return to Browse and verify ThreadPane toolbar now shows Preserve Thread.
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Browse'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Preserve Thread'), findsOneWidget);
    },
  );

  testWidgets('Phone layout supports universal swipe-right back navigation', (
    tester,
  ) async {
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
      threadId: '9601',
      postId: '9601',
      timestamp: DateTime(2026, 12, 13),
      subject: 'Swipe Back Thread',
      commentText: 'Testing universal swipe back.',
      isOp: true,
    );
    final sampleThread = Thread(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: '9601',
      subject: 'Swipe Back Thread',
      replyCount: 1,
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
          activeThreadProvider.overrideWith((_) async => sampleThread),
        ],
        child: const OrbixaApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Navigate Boards -> Catalog -> Thread.
    await tester.tap(find.byKey(const ValueKey('board-row-fourchan:g')));
    await tester.pumpAndSettle();
    expect(find.text('Swipe Back Thread'), findsOneWidget);

    await tester.tap(find.text('Swipe Back Thread'));
    await tester.pumpAndSettle();
    expect(find.text('No.9601'), findsOneWidget);

    // Swipe right goes back from Thread to Catalog.
    await tester.fling(find.byType(OrbixaShell), const Offset(250, 0), 900);
    await tester.pumpAndSettle();
    expect(find.text('Swipe Back Thread'), findsOneWidget);
    expect(find.text('No.9601'), findsNothing);

    // Swipe right again goes back from Catalog to Boards.
    await tester.fling(find.byType(OrbixaShell), const Offset(250, 0), 900);
    await tester.pumpAndSettle();
    expect(find.text('/g/'), findsOneWidget);
  });

  testWidgets(
    'Thread persistence memory restores active thread and scroll offset across restarts',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      const board = Board(
        sourceId: 'fourchan',
        boardId: 'g',
        title: 'Technology',
      );
      final posts = List.generate(
        25,
        (i) => Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '9700',
          postId: '${9700 + i}',
          timestamp: DateTime(2026, 12, 14),
          subject: i == 0 ? 'Persistent Thread' : null,
          commentText: 'Post number $i with enough text to scroll.\nLine 2.',
          isOp: i == 0,
        ),
      );
      final sampleThread = Thread(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '9700',
        subject: 'Persistent Thread',
        replyCount: 24,
        opPost: posts.first,
        posts: posts,
      );

      tester.view.physicalSize = const Size(420, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      // Session 1: open board & thread, scroll down.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
            boardsProvider.overrideWith((_) async => const [board]),
            catalogProvider.overrideWith((_) async => [sampleThread]),
            activeThreadProvider.overrideWith((_) async => sampleThread),
          ],
          child: const OrbixaApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('board-row-fourchan:g')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Persistent Thread'));
      await tester.pumpAndSettle();

      await tester.fling(
        find.byType(ListView).last,
        const Offset(0, -600),
        1000,
      );
      await tester.pumpAndSettle();
      expect(find.text('No.9700'), findsNothing);

      // Session 2: cold restart with same SharedPreferences -> restores thread & scroll offset.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
            boardsProvider.overrideWith((_) async => const [board]),
            catalogProvider.overrideWith((_) async => [sampleThread]),
            activeThreadProvider.overrideWith((_) async => sampleThread),
          ],
          child: const OrbixaApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No.9700'), findsNothing);
      expect(prefs.getString('orbixa_thread_scroll_offsets'), isNotNull);
    },
  );

  testWidgets(
    'Scrolling media in MediaViewerScreen syncs ThreadPane to that post',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      late Directory cacheDir;
      late DiskMediaCache cache;
      await tester.runAsync(() async {
        cacheDir = await Directory.systemTemp.createTemp('orbixa_sync_test_');
        cache = DiskMediaCache(cacheDirectory: cacheDir.path);
        const pngBytes = <int>[
          0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
          0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
          0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
          0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
          0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
          0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
          0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
          0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
          0x42, 0x60, 0x82,
        ];
        await cache.putBytes('https://i.4cdn.org/g/pic_0.png', pngBytes);
        await cache.putBytes('https://i.4cdn.org/g/pic_17.png', pngBytes);
      });
      addTearDown(() async {
        if (cacheDir.existsSync()) cacheDir.deleteSync(recursive: true);
      });

      final posts = List.generate(
        18,
        (i) => Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '9800',
          postId: '${9800 + i}',
          timestamp: DateTime(2026, 12, 14),
          subject: i == 0 ? 'Media Sync Thread' : null,
          commentText: 'Post body $i',
          isOp: i == 0,
          attachments: (i == 0 || i == 17)
              ? [
                  Attachment(
                    attachmentId: 'att_$i',
                    sourceId: 'fourchan',
                    boardId: 'g',
                    threadId: '9800',
                    postId: '${9800 + i}',
                    filename: 'pic_$i',
                    extension: 'png',
                    mimeType: 'image/png',
                    mediaUrl: 'https://i.4cdn.org/g/pic_$i.png',
                  ),
                ]
              : const [],
        ),
      );
      final sampleThread = Thread(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '9800',
        subject: 'Media Sync Thread',
        replyCount: 17,
        opPost: posts.first,
        posts: posts,
      );

      tester.view.physicalSize = const Size(420, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            cacheDirectoryProvider.overrideWithValue(cacheDir.path),
            diskMediaCacheProvider.overrideWithValue(cache),
            selectedThreadSummaryProvider.overrideWithBuild(
              (_, _) => sampleThread,
            ),
            activeThreadProvider.overrideWith((_) async => sampleThread),
          ],
          child: const MaterialApp(home: Scaffold(body: ThreadPane())),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('No.9800'), findsOneWidget);
      await tester.tap(find.byType(OrbixaCachedImage).first);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump(const Duration(milliseconds: 400));

      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('pic_17.png'), findsOneWidget);
      expect(find.text('2/2'), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('No.9817'), findsOneWidget);
    },
  );

  testWidgets('LinkifiedText detects URLs and strips trailing punctuation', (
    tester,
  ) async {
    final tapped = <String>[];
    const sample =
        'Check (https://example.com/wiki_(test)). and http://foo.bar/baz!';
    final spans = buildLinkifiedSpans(
      sample,
      linkColor: Colors.blue,
      onLinkTap: tapped.add,
    );
    final linkSpans = spans
        .whereType<TextSpan>()
        .where((s) => s.recognizer != null)
        .toList();
    expect(linkSpans.map((s) => s.text), [
      'https://example.com/wiki_(test)',
      'http://foo.bar/baz',
    ]);
    for (final span in linkSpans) {
      (span.recognizer! as dynamic).onTap();
    }
    expect(tapped, ['https://example.com/wiki_(test)', 'http://foo.bar/baz']);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: LinkifiedText(sample, onLinkTap: tapped.add)),
      ),
    );
    expect(
      find.textContaining(
        'https://example.com/wiki_(test)',
        findRichText: true,
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'CatalogPane shows partial and full failure banners for starred boards',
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

      final threadG = Thread(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '101',
        subject: 'Healthy Board Thread',
        opPost: Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '101',
          postId: '101',
          timestamp: DateTime(2026, 12, 14, 10, 0),
          subject: 'Healthy Board Thread',
          commentText: 'Loaded fine.',
          isOp: true,
        ),
      );

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      // Partial failure: 1 of 2 starred boards failed.
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('starred-partial'),
          overrides: [
            databaseProvider.overrideWithValue(db),
            onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
            boardsProvider.overrideWith((_) async => const <Board>[]),
            starredCatalogProvider.overrideWith(
              (_) async => StarredCatalogResult(
                threads: [threadG],
                totalBoards: 2,
                failures: [
                  StarredBoardFailure(
                    sourceId: 'fourchan',
                    boardId: 'v',
                    title: 'Video Games',
                    error: Exception('timeout'),
                  ),
                ],
              ),
            ),
          ],
          child: const OrbixaApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Healthy Board Thread'), findsOneWidget);
      expect(
        find.text("1 of 2 starred boards didn't load (/v/)."),
        findsOneWidget,
      );
      expect(find.widgetWithText(TextButton, 'Retry'), findsOneWidget);

      // Full failure: all starred boards failed.
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('starred-full'),
          overrides: [
            databaseProvider.overrideWithValue(db),
            onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
            boardsProvider.overrideWith((_) async => const <Board>[]),
            starredCatalogProvider.overrideWith(
              (_) async => StarredCatalogResult(
                threads: const <Thread>[],
                totalBoards: 2,
                failures: [
                  StarredBoardFailure(
                    sourceId: 'fourchan',
                    boardId: 'g',
                    title: 'Technology',
                    error: Exception('offline'),
                  ),
                  StarredBoardFailure(
                    sourceId: 'fourchan',
                    boardId: 'v',
                    title: 'Video Games',
                    error: Exception('offline'),
                  ),
                ],
              ),
            ),
          ],
          child: const OrbixaApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Failed to load starred boards'), findsOneWidget);
      expect(
        find.text('All 2 starred boards failed to load (/g/, /v/).'),
        findsOneWidget,
      );
    },
  );

  test(
    'starredCatalogProvider preserves partial failures alongside loaded threads',
    () async {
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

      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          boardThreadServiceProvider.overrideWithValue(
            _PartialFailBoardThreadService(database: db),
          ),
        ],
      );
      addTearDown(container.dispose);

      final result = await container.read(starredCatalogProvider.future);
      expect(result.totalBoards, 2);
      expect(result.threads, hasLength(1));
      expect(result.threads.first.boardId, 'g');
      expect(result.failures, hasLength(1));
      expect(result.failures.first.boardId, 'v');
      expect(result.hasFailures, isTrue);
      expect(result.allFailed, isFalse);
    },
  );

  testWidgets(
    'ThreadPane hides muted poster IDs and keywords with a Show toggle',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      final opPost = Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '888',
        postId: '888',
        timestamp: DateTime(2026, 12, 14, 10, 0),
        subject: 'Filter Test Thread',
        commentText: 'Opening post content.',
        posterId: 'OP111',
        isOp: true,
      );
      final mutedById = Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '888',
        postId: '889',
        timestamp: DateTime(2026, 12, 14, 10, 1),
        commentText: 'Noisy troll reply.',
        posterId: 'BAD999',
      );
      final mutedByKeyword = Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '888',
        postId: '890',
        timestamp: DateTime(2026, 12, 14, 10, 2),
        commentText: 'Buy spamcoin now!',
      );
      final thread = Thread(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '888',
        subject: 'Filter Test Thread',
        opPost: opPost,
        posts: [opPost, mutedById, mutedByKeyword],
      );

      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          activeThreadProvider.overrideWith((_) async => thread),
        ],
      );
      addTearDown(container.dispose);
      container.read(selectedThreadSummaryProvider.notifier).state = thread;
      container.read(mutedKeywordsProvider.notifier).state = [
        'BAD999',
        'spamcoin',
      ];

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: ThreadPane())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Opening post content.'), findsOneWidget);
      expect(find.text('Noisy troll reply.'), findsNothing);
      expect(find.text('Buy spamcoin now!'), findsNothing);
      expect(find.text('2 muted posts hidden'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Show'));
      await tester.pumpAndSettle();

      expect(find.text('Noisy troll reply.'), findsOneWidget);
      expect(find.text('Buy spamcoin now!'), findsOneWidget);
      expect(find.text('Showing 2 muted posts'), findsOneWidget);
    },
  );

  testWidgets('Thread view can open every subscribed board', (tester) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    final thread = Thread(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: '42',
      subject: 'Current thread',
      opPost: Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '42',
        postId: '42',
        timestamp: DateTime(2026, 12, 20),
        subject: 'Current thread',
        commentText: 'Reading now.',
        isOp: true,
      ),
      posts: [
        Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '42',
          postId: '42',
          timestamp: DateTime(2026, 12, 20),
          subject: 'Current thread',
          commentText: 'Reading now.',
          isOp: true,
        ),
      ],
    );
    var leftThread = false;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          activeThreadProvider.overrideWith((_) async => thread),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ThreadPane(onBrowseSubscribedBoard: () => leftThread = true),
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ThreadPane)),
    );
    container.read(favoritesListProvider.notifier).state = [
      Favorite(
        id: 'board:fourchan:g',
        kind: FavoriteKind.board,
        sourceId: 'fourchan',
        boardId: 'g',
        title: '/g/ — Technology',
        createdAt: DateTime(2026, 12, 20),
      ),
      Favorite(
        id: 'board:fourchan:v',
        kind: FavoriteKind.board,
        sourceId: 'fourchan',
        boardId: 'v',
        title: '/v/ — Video Games',
        createdAt: DateTime(2026, 12, 20),
      ),
    ];
    container.read(selectedBoardProvider.notifier).state = const Board(
      sourceId: 'fourchan',
      boardId: 'g',
      title: 'Technology',
    );
    container.read(selectedThreadSummaryProvider.notifier).state = thread;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('All Starred (2)'), findsOneWidget);
    expect(find.text('/g/'), findsWidgets);
    expect(find.text('/v/'), findsWidgets);

    await tester.tap(find.text('/v/').first);
    await tester.pump();

    expect(leftThread, isTrue);
    expect(container.read(selectedBoardProvider)?.boardId, 'v');
    expect(container.read(selectedThreadSummaryProvider), isNull);

    await tester.tap(find.text('All Starred (2)'));
    await tester.pump();

    expect(container.read(selectedBoardProvider), isNull);
    expect(container.read(selectedThreadSummaryProvider), isNull);
  });
}

class _PartialFailBoardThreadService extends BoardThreadService {
  _PartialFailBoardThreadService({required super.database})
    : super(registry: PluginRegistry());

  @override
  Future<List<Thread>> loadCatalog(
    ImageboardSource source,
    Board board, {
    bool offlineOnly = false,
  }) async {
    if (board.boardId == 'v') {
      throw Exception('503 Service Unavailable');
    }
    final op = Post(
      sourceId: source.id,
      boardId: board.boardId,
      threadId: '1',
      postId: '1',
      timestamp: DateTime(2026, 12, 14),
      subject: 'Loaded /${board.boardId}/',
      commentText: 'OK',
      isOp: true,
    );
    return [
      Thread(
        sourceId: source.id,
        boardId: board.boardId,
        threadId: '1',
        subject: op.subject,
        opPost: op,
        posts: [op],
      ),
    ];
  }
}

class _FakePlatformBridge extends PlatformBridge {
  @override
  Future<DownloadLocation?> pickDownloadLocation() async {
    return const DownloadLocation(
      uri: '/storage/emulated/0/Download/Orbixa',
      label: 'Orbixa Saves',
    );
  }
}
