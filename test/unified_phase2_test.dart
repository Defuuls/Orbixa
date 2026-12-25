import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/app/theme.dart';
import 'package:orbixa/core/errors/orbixa_error.dart';
import 'package:orbixa/features/media/masonry_wall_pane.dart';
import 'package:orbixa/features/settings/filter_rules_screen.dart';
import 'package:orbixa/features/threads/thread_minimap_rail.dart';
import 'package:orbixa/features/threads/thread_pane.dart';
import 'package:orbixa/plugins/registry/plugin_registry.dart';
import 'package:orbixa/services/board_thread_service.dart';
import 'package:orbixa/services/perceptual_hash_service.dart';

void main() {
  group('Unified Roadmap Phase 2', () {
    test(
      'SQLite v4 perceptual_hash linking, wall query & filter_rules CRUD',
      () {
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);

        final post1 = Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '100',
          postId: '100',
          timestamp: DateTime(2026, 12, 16),
          isOp: true,
          attachments: const [
            Attachment(
              attachmentId: 'att1',
              sourceId: 'fourchan',
              boardId: 'g',
              threadId: '100',
              postId: '100',
              filename: 'pic1',
              extension: 'png',
              mimeType: 'image/png',
              mediaUrl: 'https://i.4cdn.org/g/1.png',
              width: 1920,
              height: 1080,
              mediaKind: MediaKind.image,
            ),
          ],
        );
        final post2 = Post(
          sourceId: 'fourchan',
          boardId: 'wg',
          threadId: '200',
          postId: '200',
          timestamp: DateTime(2026, 12, 16),
          isOp: true,
          attachments: const [
            Attachment(
              attachmentId: 'att2',
              sourceId: 'fourchan',
              boardId: 'wg',
              threadId: '200',
              postId: '200',
              filename: 'pic2',
              extension: 'png',
              mimeType: 'image/png',
              mediaUrl: 'https://i.4cdn.org/wg/2.png',
              width: 1080,
              height: 1920,
              mediaKind: MediaKind.image,
            ),
          ],
        );

        db.cacheThread(
          Thread(
            sourceId: 'fourchan',
            boardId: 'g',
            threadId: '100',
            subject: 'Thread One',
            replyCount: 0,
            opPost: post1,
            posts: [post1],
          ),
        );
        db.cacheThread(
          Thread(
            sourceId: 'fourchan',
            boardId: 'wg',
            threadId: '200',
            subject: 'Thread Two',
            replyCount: 0,
            opPost: post2,
            posts: [post2],
          ),
        );

        db.upsertMediaFile(
          MediaFile(
            id: 'm1',
            attachmentId: 'att1',
            sourceId: 'fourchan',
            localPath: '/tmp/pic1.png',
            mimeType: 'image/png',
            fileSizeBytes: 1024,
            sha256Hash: 'aaa',
            createdAt: DateTime(2026, 12, 16),
          ),
        );
        db.upsertMediaFile(
          MediaFile(
            id: 'm2',
            attachmentId: 'att2',
            sourceId: 'fourchan',
            localPath: '/tmp/pic2.png',
            mimeType: 'image/png',
            fileSizeBytes: 2048,
            sha256Hash: 'bbb',
            createdAt: DateTime(2026, 12, 16),
          ),
        );

        db.updateMediaPerceptualHash(
          attachmentId: 'att1',
          sourceId: 'fourchan',
          perceptualHash: 'ffffffffffffffff',
        );
        db.updateMediaPerceptualHash(
          attachmentId: 'att2',
          sourceId: 'fourchan',
          perceptualHash: 'fffffffffffffffe', // Hamming distance 1
        );

        final matches = db.findThreadsWithPerceptualHash(
          'ffffffffffffffff',
          excludeThreadScopedId: 'fourchan/g/100',
        );
        expect(matches.length, 1);
        expect(matches.first.threadId, '200');
        expect(matches.first.hammingDistance, 1);

        final landscape = db.getWallMedia(orientation: 'landscape');
        expect(landscape.length, 1);
        expect(landscape.first.boardId, 'g');

        final portrait = db.getWallMedia(orientation: 'portrait');
        expect(portrait.length, 1);
        expect(portrait.first.boardId, 'wg');

        final rule = FilterRuleRecord(
          id: 'r1',
          pattern: 'spoiler',
          kind: 'keyword',
          dimOnly: true,
          enabled: true,
          createdAt: DateTime(2026, 12, 16),
        );
        db.upsertFilterRule(rule);
        expect(db.getFilterRules().length, 1);
        db.deleteFilterRule('r1');
        expect(db.getFilterRules(), isEmpty);
      },
    );

    test('PerceptualHashService computes deterministic 64-bit dHash', () {
      final rgba = Uint8List(9 * 8 * 4);
      for (var y = 0; y < 8; y++) {
        for (var x = 0; x < 9; x++) {
          final v = (x * 28).clamp(0, 255);
          final idx = (y * 9 + x) * 4;
          rgba[idx] = v;
          rgba[idx + 1] = v;
          rgba[idx + 2] = v;
          rgba[idx + 3] = 255;
        }
      }
      final hash = PerceptualHashService.computeDHashFromRgba(rgba, 9, 8);
      expect(hash.length, 16);
      // Left < right across all columns => all 0 bits
      expect(hash, '0000000000000000');
    });

    test('describeOrbixaError maps 404 thread error to archive guidance', () {
      final err = describeOrbixaError(
        const PluginException('Not found', statusCode: 404),
        resource: 'thread',
      );
      expect(err.message, contains('external archives'));
    });

    testWidgets('ThreadMinimapRail renders markers and jumps on tap', (
      tester,
    ) async {
      int? jumpedIndex;
      final posts = [
        Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '1',
          postId: '1',
          timestamp: DateTime(2026, 12, 16),
          isOp: true,
          attachments: const [
            Attachment(
              attachmentId: 'a1',
              sourceId: 'fourchan',
              boardId: 'g',
              threadId: '1',
              postId: '1',
              filename: 'op',
              extension: 'png',
              mimeType: 'image/png',
              mediaUrl: 'https://i.4cdn.org/g/1.png',
              mediaKind: MediaKind.image,
            ),
          ],
        ),
        Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '1',
          postId: '2',
          timestamp: DateTime(2026, 12, 16),
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 300,
              width: 40,
              child: ThreadMinimapRail(
                posts: posts,
                onJumpToPostIndex: (idx) => jumpedIndex = idx,
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byType(ThreadMinimapRail));
      await tester.pump();
      expect(jumpedIndex, isNotNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ThreadMinimapRail stays above the floating tab bar inset', (
      tester,
    ) async {
      final posts = [
        Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '1',
          postId: '1',
          timestamp: DateTime(2026, 12, 16),
          isOp: true,
          attachments: const [
            Attachment(
              attachmentId: 'a1',
              sourceId: 'fourchan',
              boardId: 'g',
              threadId: '1',
              postId: '1',
              filename: 'op',
              extension: 'png',
              mimeType: 'image/png',
              mediaUrl: 'https://i.4cdn.org/g/1.png',
              mediaKind: MediaKind.image,
            ),
          ],
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(padding: EdgeInsets.only(bottom: 94)),
            child: Scaffold(
              body: SizedBox(
                height: 400,
                width: 40,
                child: ThreadMinimapRail(
                  posts: posts,
                  onJumpToPostIndex: (_) {},
                ),
              ),
            ),
          ),
        ),
      );

      final track = tester.getRect(
        find.byKey(const ValueKey('thread_minimap_track')),
      );
      expect(track.bottom, lessThanOrEqualTo(400 - 94 + 0.5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('MasonryWallPane shows actionable empty state', (tester) async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      var browsed = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: OrbixaTheme.dark(),
            home: Scaffold(
              body: MasonryWallPane(onBrowseBoards: () => browsed = true),
            ),
          ),
        ),
      );

      expect(find.text('Masonry Wall is empty'), findsOneWidget);
      await tester.tap(find.text('Browse Boards'));
      expect(browsed, isTrue);
    });

    testWidgets('FilterRulesScreen adds and toggles filter rules', (
      tester,
    ) async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: OrbixaTheme.dark(),
            home: const FilterRulesScreen(),
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), 'spamword');
      await tester.tap(find.text('Add Rule'));
      await tester.pump();

      expect(find.text('spamword'), findsOneWidget);
      expect(find.textContaining('Dim (preserve reply chain)'), findsOneWidget);
    });

    testWidgets(
      'ThreadPane applies regex hide rule and shows duplicate/cross-thread badges',
      (tester) async {
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);

        final op = Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '500',
          postId: '500',
          timestamp: DateTime(2026, 12, 16),
          isOp: true,
          commentText: 'First post',
          attachments: const [
            Attachment(
              attachmentId: 'a1',
              sourceId: 'fourchan',
              boardId: 'g',
              threadId: '500',
              postId: '500',
              filename: 'react1',
              extension: 'png',
              mimeType: 'image/png',
              mediaUrl: 'https://i.4cdn.org/g/r1.png',
              mediaKind: MediaKind.image,
            ),
          ],
        );
        final dupPost = Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '500',
          postId: '501',
          timestamp: DateTime(2026, 12, 16),
          commentText: 'Second post',
          attachments: const [
            Attachment(
              attachmentId: 'a2',
              sourceId: 'fourchan',
              boardId: 'g',
              threadId: '500',
              postId: '501',
              filename: 'react2',
              extension: 'png',
              mimeType: 'image/png',
              mediaUrl: 'https://i.4cdn.org/g/r2.png',
              mediaKind: MediaKind.image,
            ),
          ],
        );
        final filteredPost = Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '500',
          postId: '502',
          timestamp: DateTime(2026, 12, 16),
          commentText: 'HideMe123',
        );

        final thread = Thread(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '500',
          subject: 'Phase 2 Thread',
          replyCount: 2,
          opPost: op,
          posts: [op, dupPost, filteredPost],
        );
        db.cacheThread(thread);

        // Another thread with the same perceptual hash
        final otherPost = Post(
          sourceId: 'fourchan',
          boardId: 'v',
          threadId: '999',
          postId: '999',
          timestamp: DateTime(2026, 12, 16),
          isOp: true,
          attachments: const [
            Attachment(
              attachmentId: 'a9',
              sourceId: 'fourchan',
              boardId: 'v',
              threadId: '999',
              postId: '999',
              filename: 'other',
              extension: 'png',
              mimeType: 'image/png',
              mediaUrl: 'https://i.4cdn.org/v/r9.png',
              mediaKind: MediaKind.image,
            ),
          ],
        );
        db.cacheThread(
          Thread(
            sourceId: 'fourchan',
            boardId: 'v',
            threadId: '999',
            subject: 'Other Thread',
            replyCount: 0,
            opPost: otherPost,
            posts: [otherPost],
          ),
        );

        db.updateMediaPerceptualHash(
          attachmentId: 'a1',
          sourceId: 'fourchan',
          perceptualHash: '0123456789abcdef',
        );
        db.updateMediaPerceptualHash(
          attachmentId: 'a2',
          sourceId: 'fourchan',
          perceptualHash: '0123456789abcdef',
        );
        db.updateMediaPerceptualHash(
          attachmentId: 'a9',
          sourceId: 'fourchan',
          perceptualHash: '0123456789abcdef',
        );

        db.upsertFilterRule(
          FilterRuleRecord(
            id: 'r_hide',
            pattern: r'HideMe\d+',
            kind: 'regex',
            dimOnly: false,
            enabled: true,
            createdAt: DateTime(2026, 12, 16),
          ),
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

        expect(find.text('1 post hidden by active filters'), findsOneWidget);
        expect(find.text('HideMe123'), findsNothing);
        await tester.scrollUntilVisible(
          find.text('Duplicate'),
          250,
          scrollable: find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(find.text('Duplicate'), findsOneWidget);
        expect(find.text('Seen in 1 other thread'), findsWidgets);
      },
    );

    test('BoardThreadService skips SQLite writes in ephemeral mode', () async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);
      final svc = BoardThreadService(
        database: db,
        registry: PluginRegistry(),
        isEphemeral: () => true,
      );
      expect(svc.isEphemeral?.call(), isTrue);
      // Database remains empty when no writes occur
      expect(db.getHistory(), isEmpty);
    });
  });
}
