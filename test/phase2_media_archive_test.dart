import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/app/theme.dart';
import 'package:orbixa/features/catalogs/catalog_pane.dart';
import 'package:orbixa/features/media/media_viewer_screen.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:orbixa/features/settings/settings_screen.dart';
import 'package:orbixa/features/threads/thread_pane.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/test_app.dart';

void main() {
  group('Phase 2 Media & Archiving UX', () {
    testWidgets('MediaViewerScreen shows filmstrip and toggles Grid Overview', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      const attachments = [
        Attachment(
          attachmentId: 'a1',
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '10',
          postId: '10',
          filename: 'first',
          extension: 'png',
          mimeType: 'image/png',
          mediaUrl: 'https://i.4cdn.org/g/first.png',
          thumbnailUrl: 'https://i.4cdn.org/g/firsts.jpg',
          mediaKind: MediaKind.image,
        ),
        Attachment(
          attachmentId: 'a2',
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '10',
          postId: '11',
          filename: 'second',
          extension: 'jpg',
          mimeType: 'image/jpeg',
          mediaUrl: 'https://i.4cdn.org/g/second.jpg',
          thumbnailUrl: 'https://i.4cdn.org/g/seconds.jpg',
          mediaKind: MediaKind.image,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: OrbixaTheme.dark(),
            home: const MediaViewerScreen(attachments: attachments),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('first.png (1/2)'), findsOneWidget);
      expect(find.byTooltip('Download'), findsOneWidget);
      expect(find.byTooltip('More media actions'), findsOneWidget);

      await tester.tap(find.byTooltip('More media actions'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('Grid Overview'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.byType(GridView), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Open second.jpg in lightbox'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byType(GridView), findsNothing);
      expect(find.text('second.jpg (2/2)'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Toggle media controls for second.jpg'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Toggle media controls for first.png'),
        findsNothing,
      );
    });

    test('videoMutedProvider persists mute preference', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final c1 = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      expect(c1.read(videoMutedProvider), isFalse);
      c1.read(videoMutedProvider.notifier).state = true;
      c1.dispose();

      final c2 = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      expect(c2.read(videoMutedProvider), isTrue);
      c2.dispose();
    });

    testWidgets(
      'ThreadPane single-tap Archive Thread runs in background with collapsible progress pill and updates CatalogPane indicator',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);

        const board = Board(
          sourceId: 'fourchan',
          boardId: 'g',
          title: 'Technology',
        );
        final op = Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '500',
          postId: '500',
          timestamp: DateTime(2026, 12, 16, 12, 0),
          subject: 'Archive UX Thread',
          commentText: 'Archive me cleanly.',
          isOp: true,
        );
        final thread = Thread(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '500',
          subject: 'Archive UX Thread',
          opPost: op,
          posts: [op],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              catalogProvider.overrideWith((_, _) async => [thread]),
              threadProvider.overrideWith((_, _) async => thread),
            ],
            child: MaterialApp(
              theme: OrbixaTheme.dark(),
              home: Consumer(
                builder: (context, ref, _) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (ref.read(selectedBoardProvider) == null) {
                      ref.read(selectedBoardProvider.notifier).state = board;
                    }
                    if (ref.read(selectedThreadSummaryProvider) == null) {
                      ref.read(selectedThreadSummaryProvider.notifier).state =
                          thread;
                    }
                  });
                  return const Scaffold(
                    body: Row(
                      children: [
                        Expanded(child: SelectedCatalogPane()),
                        Expanded(child: SelectedThreadPane()),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Archived'), findsNothing);
        expect(find.text('Saved'), findsNothing);

        await tester.tap(find.byTooltip('Thread tools'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Archive Thread'));
        await tester.pumpAndSettle();

        expect(find.text('Thread archived'), findsOneWidget);
        expect(find.textContaining('· Archived'), findsOneWidget);
        expect(find.text('Saved'), findsOneWidget);

        // Collapse and expand progress pill
        await tester.tap(find.byTooltip('Collapse archive status'));
        await tester.pumpAndSettle();
        expect(find.text('Thread archived'), findsNothing);

        await tester.tap(find.byTooltip('Expand archive status'));
        await tester.pumpAndSettle();
        expect(find.text('Thread archived'), findsOneWidget);

        await tester.tap(find.byTooltip('Dismiss archive status'));
        await tester.pumpAndSettle();
        expect(find.text('Thread archived'), findsNothing);
      },
    );

    test(
      'OrbixaDatabase.pruneUnstarredMediaFiles removes >30d unstarred media and keeps starred/recent media',
      () {
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);

        final now = DateTime(2026, 12, 16);
        final oldTime = now.subtract(const Duration(days: 45));
        final recentTime = now.subtract(const Duration(days: 5));

        const starredAtt = Attachment(
          attachmentId: 'att_star',
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '1',
          postId: '1',
          filename: 'star',
          extension: 'png',
          mimeType: 'image/png',
          mediaUrl: 'https://i.4cdn.org/g/star.png',
        );
        const oldUnstarredAtt = Attachment(
          attachmentId: 'att_old',
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '2',
          postId: '2',
          filename: 'old',
          extension: 'png',
          mimeType: 'image/png',
          mediaUrl: 'https://i.4cdn.org/g/old.png',
        );
        const recentUnstarredAtt = Attachment(
          attachmentId: 'att_recent',
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '3',
          postId: '3',
          filename: 'recent',
          extension: 'png',
          mimeType: 'image/png',
          mediaUrl: 'https://i.4cdn.org/g/recent.png',
        );

        db.cacheThread(
          Thread(
            sourceId: 'fourchan',
            boardId: 'g',
            threadId: '1',
            opPost: Post(
              sourceId: 'fourchan',
              boardId: 'g',
              threadId: '1',
              postId: '1',
              timestamp: oldTime,
              attachments: const [starredAtt],
              isOp: true,
            ),
          ),
        );
        db.cacheThread(
          Thread(
            sourceId: 'fourchan',
            boardId: 'g',
            threadId: '2',
            opPost: Post(
              sourceId: 'fourchan',
              boardId: 'g',
              threadId: '2',
              postId: '2',
              timestamp: oldTime,
              attachments: const [oldUnstarredAtt],
              isOp: true,
            ),
          ),
        );
        db.cacheThread(
          Thread(
            sourceId: 'fourchan',
            boardId: 'g',
            threadId: '3',
            opPost: Post(
              sourceId: 'fourchan',
              boardId: 'g',
              threadId: '3',
              postId: '3',
              timestamp: recentTime,
              attachments: const [recentUnstarredAtt],
              isOp: true,
            ),
          ),
        );
        db.upsertFavorite(
          Favorite(
            id: 'fourchan:g:1',
            kind: FavoriteKind.thread,
            sourceId: 'fourchan',
            boardId: 'g',
            threadId: '1',
            title: 'Starred Thread',
            createdAt: oldTime,
          ),
        );

        db.upsertMediaFile(
          MediaFile(
            id: 'mf_star',
            attachmentId: 'att_star',
            sourceId: 'fourchan',
            localPath: '/tmp/star.png',
            mimeType: 'image/png',
            fileSizeBytes: 100,
            sha256Hash: 'h1',
            createdAt: oldTime,
          ),
        );
        db.upsertMediaFile(
          MediaFile(
            id: 'mf_old',
            attachmentId: 'att_old',
            sourceId: 'fourchan',
            localPath: '/tmp/old.png',
            mimeType: 'image/png',
            fileSizeBytes: 200,
            sha256Hash: 'h2',
            createdAt: oldTime,
          ),
        );
        db.upsertMediaFile(
          MediaFile(
            id: 'mf_recent',
            attachmentId: 'att_recent',
            sourceId: 'fourchan',
            localPath: '/tmp/recent.png',
            mimeType: 'image/png',
            fileSizeBytes: 300,
            sha256Hash: 'h3',
            createdAt: recentTime,
          ),
        );

        final prunedPaths = db.pruneUnstarredMediaFiles(
          olderThan: const Duration(days: 30),
          now: now,
        );

        expect(prunedPaths, ['/tmp/old.png']);
        final remainingIds = db.getMediaFiles().map((m) => m.id).toSet();
        expect(remainingIds, {'mf_star', 'mf_recent'});
      },
    );

    testWidgets('SettingsScreen renders Storage Dashboard and Prune 30d+', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      final tempDir = Directory.systemTemp.createTempSync('orbixa_storage_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            downloadsDirectoryProvider.overrideWithValue(tempDir.path),
            cacheDirectoryProvider.overrideWithValue(tempDir.path),
            onboardingCompletedProvider.overrideWith(CompletedOnboarding.new),
          ],
          child: const MaterialApp(home: Scaffold(body: SettingsScreen())),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Privacy'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Storage Dashboard'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('SQLite Database'), findsOneWidget);
      expect(find.text('Media & Cache'), findsOneWidget);
      expect(find.text('Prune 30d+'), findsOneWidget);

      await tester.tap(find.text('Prune 30d+'));
      await tester.pumpAndSettle();

      expect(
        find.text('No unstarred media older than 30 days.'),
        findsOneWidget,
      );
    });
  });
}
