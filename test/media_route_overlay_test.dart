import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/orbixa_shell.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/catalogs/catalog_pane.dart';
import 'package:orbixa/features/media/media_route.dart';
import 'package:orbixa/features/media/media_viewer_screen.dart';
import 'package:orbixa/features/media/orbixa_cached_image.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:orbixa/features/threads/thread_pane.dart';
import 'package:orbixa/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/test_app.dart';

void main() {
  const board = Board(sourceId: 'fourchan', boardId: 'g', title: 'Technology');

  Attachment attachment(String id, String postId, {String threadId = '9800'}) {
    return Attachment(
      attachmentId: id,
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: threadId,
      postId: postId,
      filename: 'pic_$id',
      extension: 'png',
      mimeType: 'image/png',
      mediaUrl: 'https://i.4cdn.org/g/pic_$id.png',
      thumbnailUrl: 'https://i.4cdn.org/g/pic_${id}s.png',
      mediaKind: MediaKind.image,
    );
  }

  Thread mediaThread({
    String threadId = '9800',
    String subject = 'Media Route',
  }) {
    final posts = <Post>[
      Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: threadId,
        postId: threadId,
        timestamp: DateTime(2026, 12, 14),
        subject: subject,
        commentText: 'OP body',
        isOp: true,
        attachments: [attachment('op', threadId, threadId: threadId)],
      ),
      for (var i = 1; i <= 16; i++)
        Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: threadId,
          postId: '${int.parse(threadId) + i}',
          timestamp: DateTime(2026, 12, 14, 0, i),
          commentText: 'Reply $i with enough text to take vertical space.',
          attachments: i == 16
              ? [
                  attachment(
                    'tail',
                    '${int.parse(threadId) + i}',
                    threadId: threadId,
                  ),
                ]
              : const [],
        ),
    ];
    return Thread(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: threadId,
      subject: subject,
      replyCount: 16,
      opPost: posts.first,
      posts: posts,
    );
  }

  List<Thread> catalogThreads() {
    return [
      mediaThread(),
      for (var i = 0; i < 18; i++)
        mediaThread(threadId: '${9900 + i}', subject: 'Catalog row $i'),
    ];
  }

  Future<void> pumpApp(
    WidgetTester tester, {
    required OrbixaDatabase db,
    required Thread thread,
    String initialLocation = '/search',
    List<Thread>? catalog,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          onboardingCompletedProvider.overrideWith(CompletedOnboarding.new),
          boardsProvider.overrideWith((_) async => const [board]),
          catalogProvider.overrideWith(
            (_, _) async => catalog ?? catalogThreads(),
          ),
          threadProvider.overrideWith((_, _) async => thread),
        ],
        child: OrbixaApp(initialLocation: initialLocation),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> openBoardAndThread(WidgetTester tester, Thread thread) async {
    await tester.tap(find.text('/g/ — Technology'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text(thread.subject ?? thread.threadId).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(ThreadPane), findsOneWidget);
    expect(find.textContaining('No.${thread.threadId}'), findsWidgets);
  }

  Finder threadThumbs() {
    return find.descendant(
      of: find.byType(ThreadPane),
      matching: find.byType(OrbixaCachedImage),
    );
  }

  ScrollableState scrollingState(WidgetTester tester, Finder pane) {
    final finder = find.descendant(
      of: pane,
      matching: find.byType(Scrollable, skipOffstage: false),
      skipOffstage: false,
    );
    for (final element in finder.evaluate()) {
      final state = (element as StatefulElement).state as ScrollableState;
      if (state.position.hasPixels && state.position.maxScrollExtent > 0) {
        return state;
      }
    }
    fail('No scrollable with extent under $pane');
  }

  test('media path uses the attachment id and stays stable for encoding', () {
    expect(
      orbixaMediaLocation(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '9800',
        attachmentId: 'op',
      ),
      '/thread/fourchan/g/9800/media/op',
    );
    expect(
      orbixaMediaLocation(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '9800',
        attachmentId: 'id/with space',
      ),
      '/thread/fourchan/g/9800/media/id%2Fwith%20space',
    );
  });

  test('attachment id wins over a numeric index when both could match', () {
    final attachments = [attachment('0', '9800'), attachment('1', '9801')];
    expect(mediaIndexForAttachmentId(attachments, '1'), 1);
    expect(mediaIndexForAttachmentId(attachments, 'missing'), 0);
  });

  test('cached attachment lookup returns the board and thread scope', () {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    db.cacheThread(mediaThread());
    expect(
      db.findCachedAttachmentScope(attachmentId: 'tail', sourceId: 'fourchan'),
      (boardId: 'g', threadId: '9800'),
    );
  });

  testWidgets(
    'opening thread media uses the route and keeps catalog and thread mounted',
    (tester) async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);
      final thread = mediaThread();
      db.cacheThread(thread);

      await pumpApp(tester, db: db, thread: thread);
      await openBoardAndThread(tester, thread);

      expect(find.byType(CatalogPane, skipOffstage: false), findsOneWidget);
      expect(find.byType(ThreadPane), findsOneWidget);
      expect(find.byType(OrbixaCachedImage), findsWidgets);

      await tester.tap(threadThumbs().first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(MediaViewerScreen), findsOneWidget);
      expect(find.byType(CatalogPane, skipOffstage: false), findsOneWidget);
      expect(find.byType(ThreadPane, skipOffstage: false), findsOneWidget);
      expect(find.byType(OrbixaShell, skipOffstage: false), findsOneWidget);

      final router = GoRouter.of(
        tester.element(find.byType(MediaViewerScreen)),
      );
      expect(router.state.uri.path, '/thread/fourchan/g/9800/media/op');
    },
  );

  testWidgets(
    'catalog and thread scroll stay put after opening and closing media',
    (tester) async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);
      final thread = mediaThread();
      db.cacheThread(thread);

      await pumpApp(tester, db: db, thread: thread);
      await openBoardAndThread(tester, thread);

      final catalogScroll = scrollingState(
        tester,
        find.byType(CatalogPane, skipOffstage: false),
      );
      final threadScroll = scrollingState(tester, find.byType(ThreadPane));

      catalogScroll.position.jumpTo(180);
      threadScroll.position.jumpTo(220);
      await tester.pump();

      expect(threadThumbs(), findsWidgets);
      await tester.ensureVisible(threadThumbs().first);
      await tester.pump();

      final catalogOffset = catalogScroll.position.pixels;
      final threadOffset = threadScroll.position.pixels;
      expect(catalogOffset, greaterThan(0));
      expect(threadOffset, greaterThan(0));

      await tester.tap(threadThumbs().first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(MediaViewerScreen), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(MediaViewerScreen), findsNothing);
      expect(find.byType(CatalogPane, skipOffstage: false), findsOneWidget);
      expect(find.byType(ThreadPane), findsOneWidget);

      expect(catalogScroll.position.pixels, catalogOffset);
      expect(threadScroll.position.pixels, threadOffset);

      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(CatalogPane), findsOneWidget);
      expect(catalogScroll.position.pixels, catalogOffset);
    },
  );

  testWidgets(
    'direct media path builds the viewer from the cached thread attachments',
    (tester) async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);
      db.cacheThread(mediaThread());

      await pumpApp(
        tester,
        db: db,
        thread: mediaThread(),
        initialLocation: '/thread/fourchan/g/9800/media/tail',
      );

      expect(find.byType(MediaViewerScreen), findsOneWidget);
      expect(
        find.bySemanticsLabel('Toggle media controls for pic_tail.png'),
        findsOneWidget,
      );
    },
  );

  testWidgets('Esc and swipe-back pop only the media route', (tester) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    final thread = mediaThread();
    db.cacheThread(thread);

    await pumpApp(tester, db: db, thread: thread);
    await openBoardAndThread(tester, thread);
    await tester.tap(threadThumbs().first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(MediaViewerScreen), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(MediaViewerScreen), findsNothing);
    expect(find.byType(ThreadPane), findsOneWidget);
    expect(find.byType(ThreadPane), findsOneWidget);
    expect(find.textContaining('No.${thread.threadId}'), findsWidgets);

    await tester.tap(threadThumbs().first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(MediaViewerScreen), findsOneWidget);

    await tester.fling(
      find.byType(MediaViewerScreen),
      const Offset(0, 300),
      1000,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(MediaViewerScreen), findsNothing);
    expect(find.byType(CatalogPane, skipOffstage: false), findsOneWidget);
    expect(find.byType(ThreadPane, skipOffstage: false), findsOneWidget);
  });
}
