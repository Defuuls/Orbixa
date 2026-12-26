import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/app/theme.dart';
import 'package:orbixa/features/catalogs/catalog_pane.dart';
import 'package:orbixa/features/media/media_viewer_screen.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:orbixa/features/threads/thread_pane.dart';
import 'package:orbixa/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/test_app.dart';

void main() {
  group('Phase 3 Power Features & Polish', () {
    testWidgets(
      'ThreadPane Reading Controls Bar filters media-only posts and isolates reply chains',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);
        tester.view.physicalSize = const Size(390, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);

        const att = Attachment(
          attachmentId: 'a1',
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '300',
          postId: '301',
          filename: 'diagram',
          extension: 'png',
          mimeType: 'image/png',
          mediaUrl: 'https://i.4cdn.org/g/diagram.png',
          thumbnailUrl: 'https://i.4cdn.org/g/diagrams.jpg',
          width: 1600,
          height: 800,
          mediaKind: MediaKind.image,
        );

        final p0 = Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '300',
          postId: '300',
          timestamp: DateTime(2026, 12, 16, 10, 0),
          subject: 'Controls Thread',
          commentText: 'OP post text only.',
          isOp: true,
        );
        final p1 = Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '300',
          postId: '301',
          timestamp: DateTime(2026, 12, 16, 10, 5),
          commentText: 'Post with media.',
          attachments: const [att],
          replyToIds: const ['300'],
        );
        final p2 = Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '300',
          postId: '302',
          timestamp: DateTime(2026, 12, 16, 10, 10),
          commentText: 'Reply to 301.',
          replyToIds: const ['301'],
        );
        final thread = Thread(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '300',
          subject: 'Controls Thread',
          opPost: p0,
          posts: [p0, p1, p2],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              threadProvider.overrideWith((_, _) async => thread),
            ],
            child: MaterialApp(
              theme: OrbixaTheme.dark(),
              home: Consumer(
                builder: (context, ref, _) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (ref.read(selectedThreadSummaryProvider) == null) {
                      ref.read(selectedThreadSummaryProvider.notifier).state =
                          thread;
                    }
                  });
                  return const Scaffold(body: SelectedThreadPane());
                },
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // Full-width attachment reserves 2:1 aspect ratio
        final mediaSize = tester.getSize(
          find.bySemanticsLabel('Open image diagram.png'),
        );
        expect(mediaSize.width, greaterThan(200));
        expect(mediaSize.width / mediaSize.height, closeTo(2.0, 0.1));

        expect(find.text('OP post text only.'), findsOneWidget);
        expect(find.text('Post with media.'), findsOneWidget);
        final reply = find.text('Reply to 301.');
        final list = find.byType(Scrollable).first;
        for (var i = 0; i < 8 && reply.evaluate().isEmpty; i++) {
          await tester.drag(list, const Offset(0, -350));
          await tester.pump();
        }
        expect(reply, findsWidgets);

        // Tap Media only filter
        await tester.tap(find.byTooltip('Media only'));
        await tester.pump();
        expect(find.text('OP post text only.'), findsNothing);
        expect(find.text('Post with media.'), findsOneWidget);
        expect(find.text('Reply to 301.'), findsNothing);

        // Toggle Media only off
        await tester.tap(find.byTooltip('Show all posts'));
        await tester.pump();
        expect(find.text('OP post text only.'), findsOneWidget);

        // Isolate the reply chain on post 301, which has one reply.
        final replyBadge = find.byTooltip('Isolate reply chain').last;
        await tester.ensureVisible(replyBadge);
        await tester.pump();
        await tester.tap(replyBadge);
        await tester.pump();
        expect(find.text('Chain #301'), findsOneWidget);
        expect(find.text('OP post text only.'), findsNothing);
        expect(find.text('Post with media.'), findsOneWidget);
        expect(find.text('Reply to 301.'), findsOneWidget);

        // Exit reply chain via Esc shortcut
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.text('Chain #301'), findsNothing);
        expect(find.text('OP post text only.'), findsOneWidget);
      },
    );

    testWidgets(
      'Desktop shortcuts j/k step posts and Space previews media in ThreadPane',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);

        const att = Attachment(
          attachmentId: 'a9',
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '400',
          postId: '401',
          filename: 'keytest',
          extension: 'png',
          mimeType: 'image/png',
          mediaUrl: 'https://i.4cdn.org/g/keytest.png',
          thumbnailUrl: 'https://i.4cdn.org/g/keytests.jpg',
          mediaKind: MediaKind.image,
        );
        final op = Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '400',
          postId: '400',
          timestamp: DateTime(2026, 12, 16, 10, 0),
          commentText: 'First post.',
          isOp: true,
        );
        final p1 = Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '400',
          postId: '401',
          timestamp: DateTime(2026, 12, 16, 10, 5),
          commentText: 'Second post with media.',
          attachments: const [att],
        );
        final thread = Thread(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '400',
          opPost: op,
          posts: [op, p1],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              threadProvider.overrideWith((_, _) async => thread),
            ],
            child: MaterialApp(
              theme: OrbixaTheme.dark(),
              home: Consumer(
                builder: (context, ref, _) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (ref.read(selectedThreadSummaryProvider) == null) {
                      ref.read(selectedThreadSummaryProvider.notifier).state =
                          thread;
                    }
                  });
                  return const Scaffold(body: SelectedThreadPane());
                },
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // Focus ThreadPane and press j twice, then Space to open MediaViewerScreen
        await tester.tap(find.textContaining('No.400'));
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byType(MediaViewerScreen), findsOneWidget);
      },
    );

    testWidgets(
      'OrbixaShell exposes Offline Mode toggle and / search shortcut',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);

        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        const board = Board(
          sourceId: 'fourchan',
          boardId: 'g',
          title: 'Technology',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              sharedPreferencesProvider.overrideWithValue(prefs),
              onboardingCompletedProvider.overrideWith(CompletedOnboarding.new),
              boardsProvider.overrideWith((_) async => const [board]),
              catalogProvider.overrideWith((_, _) async => const []),
            ],
            child: const OrbixaApp(initialLocation: '/search'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Navigation menu'));
        await tester.pumpAndSettle();
        final offline = find.widgetWithText(SwitchListTile, 'Offline');
        expect(offline, findsOneWidget);
        expect(tester.widget<SwitchListTile>(offline).value, isFalse);
        await tester.tap(offline);
        await tester.pumpAndSettle();
        expect(tester.widget<SwitchListTile>(offline).value, isTrue);
        expect(prefs.getBool('orbixa_offline_only'), isTrue);
        await tester.tapAt(const Offset(1200, 400));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Offline Mode: On'), findsOneWidget);

        // Select board so CatalogPane renders search field, then press '/'
        await tester.tap(find.text('/g/ — Technology'));
        await tester.pumpAndSettle();

        await tester.sendKeyEvent(LogicalKeyboardKey.slash);
        await tester.pump();
        await tester.pump();
        await tester.pump();
        final editable = tester.widget<EditableText>(
          find.descendant(
            of: find.byType(CatalogPane),
            matching: find.byType(EditableText),
          ),
        );
        expect(editable.focusNode.hasFocus, isTrue);
      },
    );

    test(
      'FTS5 indexes archived thread titles, post bodies, and original filenames',
      () {
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);

        const att = Attachment(
          attachmentId: 'att_fts',
          sourceId: 'fourchan',
          boardId: 'wg',
          threadId: '999',
          postId: '999',
          filename: 'celestial_compass_4k',
          extension: 'png',
          mimeType: 'image/png',
          mediaUrl: 'https://i.4cdn.org/wg/123.png',
        );
        final op = Post(
          sourceId: 'fourchan',
          boardId: 'wg',
          threadId: '999',
          postId: '999',
          timestamp: DateTime(2026, 12, 16),
          commentText: 'High resolution desktop backgrounds.',
          attachments: const [att],
          isOp: true,
        );
        final snap = ArchiveSnapshot(
          snapshotId: 'snap:fourchan:wg:999:1',
          sourceId: 'fourchan',
          boardId: 'wg',
          threadId: '999',
          capturedAt: DateTime(2026, 12, 16),
          mode: ArchivePreservationMode.completeLocalArchive,
          postCount: 1,
          attachmentCount: 1,
          title: 'Minimalist Wallpaper Dump',
          posts: [op],
        );

        db.insertArchiveSnapshot(snap);

        final byTitle = db.searchPosts('Minimalist');
        expect(byTitle, hasLength(1));
        expect(byTitle.first.threadId, '999');

        final byBody = db.searchPosts('backgrounds');
        expect(byBody, hasLength(1));

        final byFilename = db.searchPosts('celestial_compass_4k');
        expect(byFilename, hasLength(1));
        expect(byFilename.first.postId, '999');
      },
    );
  });
}
