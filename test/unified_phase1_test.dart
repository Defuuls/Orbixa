import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/app/theme.dart';
import 'package:orbixa/features/media/hover_scrub_video_thumbnail.dart';
import 'package:orbixa/features/media/media_viewer_screen.dart';
import 'package:orbixa/features/media/pinned_media_overlay.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:orbixa/features/threads/thread_pane.dart';
import 'package:orbixa/main.dart';
import 'package:orbixa/plugins/registry/plugin_registry.dart';
import 'package:orbixa/services/archive_service.dart';
import 'package:orbixa/services/download_service.dart';
import 'package:orbixa/services/vault_service.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/test_app.dart';

void main() {
  group('Unified Roadmap Phase 1', () {
    testWidgets(
      'Pinned Reference Media renders floating PiP on wide and phone layouts',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);

        const att = Attachment(
          attachmentId: 'pin1',
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '10',
          postId: '10',
          filename: 'ref_sheet',
          extension: 'png',
          mimeType: 'image/png',
          mediaUrl: 'https://i.4cdn.org/g/ref_sheet.png',
          width: 1200,
          height: 800,
          mediaKind: MediaKind.image,
        );

        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              onboardingCompletedProvider.overrideWith(CompletedOnboarding.new),
              boardsProvider.overrideWith((_) async => const []),
            ],
            child: const OrbixaApp(),
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(OrbixaApp)),
        );
        container.read(pinnedMediaProvider.notifier).state = att;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.byType(PinnedMediaPipWindow), findsOneWidget);
        expect(find.text('ref_sheet.png'), findsOneWidget);

        // Mobile: PiP Window
        tester.view.physicalSize = const Size(400, 800);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.byType(PinnedMediaPipWindow), findsOneWidget);
        expect(find.text('ref_sheet.png'), findsOneWidget);

        await tester.tap(find.byTooltip('Unpin reference media'));
        await tester.pump();
        expect(container.read(pinnedMediaProvider), isNull);
      },
    );

    testWidgets(
      'HoverScrubVideoThumbnail scrubs horizontally and displays timestamp HUD',
      (tester) async {
        const att = Attachment(
          attachmentId: 'vid1',
          sourceId: 'fourchan',
          boardId: 'wsg',
          threadId: '55',
          postId: '55',
          filename: 'clip',
          extension: 'webm',
          mimeType: 'video/webm',
          mediaUrl: 'https://i.4cdn.org/wsg/clip.webm',
          thumbnailUrl: 'https://i.4cdn.org/wsg/clips.jpg',
          durationSeconds: 20,
          mediaKind: MediaKind.video,
        );

        // Wide surface so touch drag scrub remains enabled.
        tester.view.physicalSize = const Size(800, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          const ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 200,
                  height: 120,
                  child: HoverScrubVideoThumbnail(
                    attachment: att,
                    width: 200,
                    height: 120,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        await tester.drag(
          find.byType(HoverScrubVideoThumbnail),
          const Offset(80, 0),
        );
        // During drag, scrub label should have been rendered; test drag start/update via TestGesture:
        final gesture = await tester.startGesture(
          tester.getCenter(find.byType(HoverScrubVideoThumbnail)),
        );
        await gesture.moveBy(const Offset(50, 0));
        await tester.pump();
        expect(find.textContaining('/ 0:20'), findsOneWidget);
        expect(find.textContaining('Keyframe'), findsNothing);
        await gesture.up();
        await tester.pump();
      },
    );

    testWidgets(
      'HoverScrubVideoThumbnail shows Preview not Keyframe without duration',
      (tester) async {
        const att = Attachment(
          attachmentId: 'vid2',
          sourceId: 'fourchan',
          boardId: 'wsg',
          threadId: '56',
          postId: '56',
          filename: 'clip',
          extension: 'webm',
          mimeType: 'video/webm',
          mediaUrl: 'https://i.4cdn.org/wsg/clip2.webm',
          thumbnailUrl: 'https://i.4cdn.org/wsg/clip2s.jpg',
          mediaKind: MediaKind.video,
        );

        tester.view.physicalSize = const Size(800, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          const ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 200,
                  height: 120,
                  child: HoverScrubVideoThumbnail(
                    attachment: att,
                    width: 200,
                    height: 120,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final gesture = await tester.startGesture(
          tester.getCenter(find.byType(HoverScrubVideoThumbnail)),
        );
        await gesture.moveBy(const Offset(60, 0));
        await tester.pump();
        expect(find.text('Preview'), findsOneWidget);
        expect(find.textContaining('Keyframe'), findsNothing);
        await gesture.up();
        await tester.pump();
      },
    );

    testWidgets(
      'HoverScrubVideoThumbnail disables touch drag scrub on narrow layouts',
      (tester) async {
        const att = Attachment(
          attachmentId: 'vid3',
          sourceId: 'fourchan',
          boardId: 'wsg',
          threadId: '57',
          postId: '57',
          filename: 'clip',
          extension: 'webm',
          mimeType: 'video/webm',
          mediaUrl: 'https://i.4cdn.org/wsg/clip3.webm',
          thumbnailUrl: 'https://i.4cdn.org/wsg/clip3s.jpg',
          durationSeconds: 12,
          mediaKind: MediaKind.video,
        );

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          const ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 200,
                  height: 120,
                  child: HoverScrubVideoThumbnail(
                    attachment: att,
                    width: 200,
                    height: 120,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final gesture = await tester.startGesture(
          tester.getCenter(find.byType(HoverScrubVideoThumbnail)),
        );
        await gesture.moveBy(const Offset(80, 0));
        await tester.pump();
        expect(find.textContaining('/ 0:12'), findsNothing);
        await gesture.up();
        await tester.pump();
      },
    );

    testWidgets(
      'MediaViewerScreen exposes Pin Reference Media and Slide-Up Inspector with aspect ratio',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);

        const att = Attachment(
          attachmentId: 'm1',
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '1',
          postId: '1',
          filename: 'wide',
          extension: 'png',
          mimeType: 'image/png',
          mediaUrl: 'https://i.4cdn.org/g/wide.png',
          width: 1920,
          height: 1080,
          fileSizeBytes: 2048000,
          mediaKind: MediaKind.image,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              theme: OrbixaTheme.dark(),
              home: const MediaViewerScreen(attachments: [att]),
            ),
          ),
        );
        await tester.pump();

        await tester.tap(find.byTooltip('More media actions'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('Pin Reference Media'), findsOneWidget);
        await tester.tap(find.text('Media Metadata'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.textContaining('Aspect 1.78'), findsOneWidget);
      },
    );

    test('DownloadService.resolveTemplatePath formats sanitized paths', () {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);
      final root = Directory.systemTemp.createTempSync('orbixa_tpl_');
      addTearDown(() => root.deleteSync(recursive: true));

      final svc = DownloadService(database: db, downloadsDirectory: root.path);
      const att = Attachment(
        attachmentId: '123',
        sourceId: 'fourchan',
        boardId: 'wg',
        threadId: '9876',
        postId: '9876',
        filename: 'mountain_view',
        extension: 'png',
        mimeType: 'image/png',
        mediaUrl: 'https://i.4cdn.org/wg/123.png',
      );

      final resolved = svc.resolveTemplatePath(
        template: '{board}/{thread_id}/{original_filename}.{ext}',
        attachment: att,
      );
      expect(
        resolved,
        p.join(p.canonicalize(root.path), 'wg', '9876', 'mountain_view.png'),
      );
    });

    test(
      'ArchiveService.preserveThread skipHeavyVideos excludes heavy videos',
      () async {
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);
        final svc = ArchiveService(database: db, registry: PluginRegistry());

        const img = Attachment(
          attachmentId: 'i1',
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '1',
          postId: '1',
          filename: 'pic',
          extension: 'png',
          mimeType: 'image/png',
          mediaUrl: 'https://i.4cdn.org/g/pic.png',
          fileSizeBytes: 500000,
          mediaKind: MediaKind.image,
        );
        const heavyVid = Attachment(
          attachmentId: 'v1',
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '1',
          postId: '1',
          filename: 'heavy',
          extension: 'webm',
          mimeType: 'video/webm',
          mediaUrl: 'https://i.4cdn.org/g/heavy.webm',
          fileSizeBytes: 12 * 1024 * 1024,
          mediaKind: MediaKind.video,
        );
        final thread = Thread(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '1',
          opPost: Post(
            sourceId: 'fourchan',
            boardId: 'g',
            threadId: '1',
            postId: '1',
            timestamp: DateTime(2026, 12, 16),
            attachments: const [img, heavyVid],
            isOp: true,
          ),
        );

        final snap = await svc.preserveThread(
          thread,
          mode: ArchivePreservationMode.threadSnapshot,
          skipHeavyVideos: true,
        );
        expect(snap.attachmentCount, 1);
      },
    );

    test(
      'OrbixaDatabase.enforceStorageQuotaLru prunes oldest unstarred media and protects favorites',
      () {
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);
        final t1 = DateTime(2026, 12, 1);
        final t2 = DateTime(2026, 12, 10);

        const starAtt = Attachment(
          attachmentId: 's1',
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '1',
          postId: '1',
          filename: 's',
          extension: 'png',
          mimeType: 'image/png',
          mediaUrl: 'https://i.4cdn.org/g/s.png',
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
              timestamp: t1,
              attachments: const [starAtt],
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
            title: 'Fav',
            createdAt: t1,
          ),
        );
        db.upsertMediaFile(
          MediaFile(
            id: 'mf_star',
            attachmentId: 's1',
            sourceId: 'fourchan',
            localPath: '/tmp/s.png',
            mimeType: 'image/png',
            fileSizeBytes: 600,
            sha256Hash: 'a',
            createdAt: t1,
          ),
        );
        db.upsertMediaFile(
          MediaFile(
            id: 'mf_old',
            attachmentId: 'u1',
            sourceId: 'fourchan',
            localPath: '/tmp/u1.png',
            mimeType: 'image/png',
            fileSizeBytes: 600,
            sha256Hash: 'b',
            createdAt: t1,
          ),
        );
        db.upsertMediaFile(
          MediaFile(
            id: 'mf_new',
            attachmentId: 'u2',
            sourceId: 'fourchan',
            localPath: '/tmp/u2.png',
            mimeType: 'image/png',
            fileSizeBytes: 400,
            sha256Hash: 'c',
            createdAt: t2,
          ),
        );

        final est = db.estimateMediaQuotaPruning(maxBytes: 1000);
        expect(est.count, 1);
        expect(est.totalBytes, 600);

        final removed = db.enforceStorageQuotaLru(maxBytes: 1000);
        expect(removed, ['/tmp/u1.png']);
        expect(db.getMediaFiles().map((m) => m.id).toSet(), {
          'mf_star',
          'mf_new',
        });
      },
    );

    test(
      'VaultService exports and imports favorites, snapshots, and prefs',
      () async {
        SharedPreferences.setMockInitialValues({'orbixa_theme_mode': 'oled'});
        final prefs1 = await SharedPreferences.getInstance();
        final db1 = OrbixaDatabase.openInMemory();
        addTearDown(db1.close);

        db1.upsertFavorite(
          Favorite(
            id: 'fourchan:g',
            kind: FavoriteKind.board,
            sourceId: 'fourchan',
            boardId: 'g',
            title: 'Technology',
            createdAt: DateTime(2026, 12, 16),
          ),
        );

        final jsonStr = const VaultService().exportVaultJson(
          database: db1,
          prefs: prefs1,
        );
        expect(
          VaultService.suggestedExportFilename(DateTime.utc(2026, 12, 21, 12)),
          'orbixa-vault-2026-12-21T12-00-00-000Z.json',
        );

        SharedPreferences.setMockInitialValues({});
        final prefs2 = await SharedPreferences.getInstance();
        final db2 = OrbixaDatabase.openInMemory();
        addTearDown(db2.close);

        final res = await const VaultService().importVaultJson(
          jsonStr,
          database: db2,
          prefs: prefs2,
        );
        expect(res.favoritesRestored, 1);
        expect(res.prefsRestored, 1);
        expect(prefs2.getString('orbixa_theme_mode'), 'oled');
        expect(db2.getFavorites().first.boardId, 'g');
      },
    );

    test('VaultService import ignores non-orbixa preference keys', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      const malicious = '''
{
  "vaultVersion": 1,
  "preferences": {
    "orbixa_theme_mode": "oled",
    "flutter.something": "injected",
    "proxy_host": "evil.example"
  },
  "favorites": [],
  "snapshots": []
}
''';
      final res = await const VaultService().importVaultJson(
        malicious,
        database: db,
        prefs: prefs,
      );
      expect(res.prefsRestored, 1);
      expect(prefs.getString('orbixa_theme_mode'), 'oled');
      expect(prefs.getString('flutter.something'), isNull);
      expect(prefs.getString('proxy_host'), isNull);
    });

    testWidgets(
      'ThreadPane shows Live state pill, upfront download cost, and disables Refresh when Offline',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);

        const att = Attachment(
          attachmentId: 'a1',
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '888',
          postId: '888',
          filename: 'big',
          extension: 'png',
          mimeType: 'image/png',
          mediaUrl: 'https://i.4cdn.org/g/big.png',
          fileSizeBytes: 1572864, // 1.5 MB
          mediaKind: MediaKind.image,
        );
        final thread = Thread(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '888',
          subject: 'State Clarity',
          opPost: Post(
            sourceId: 'fourchan',
            boardId: 'g',
            threadId: '888',
            postId: '888',
            timestamp: DateTime(2026, 12, 16),
            attachments: const [att],
            isOp: true,
          ),
          posts: [
            Post(
              sourceId: 'fourchan',
              boardId: 'g',
              threadId: '888',
              postId: '888',
              timestamp: DateTime(2026, 12, 16),
              attachments: const [att],
              isOp: true,
            ),
          ],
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

        expect(find.textContaining('· Live'), findsOneWidget);
        await tester.tap(find.byTooltip('Thread tools'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Archive Thread (1.5 MB)'), findsOneWidget);
        await tester.tapAt(const Offset(5, 5));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.byTooltip('Thread tools'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Refresh Thread'), findsOneWidget);
        await tester.tapAt(const Offset(5, 5));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        // Toggle offlineOnlyProvider to true
        final container = ProviderScope.containerOf(
          tester.element(find.byType(ThreadPane)),
        );
        container.read(offlineOnlyProvider.notifier).state = true;
        await tester.pump();

        await tester.tap(find.byTooltip('Thread tools'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(
          find.text('Refresh unavailable in Offline Mode'),
          findsOneWidget,
        );
      },
    );
  });
}
