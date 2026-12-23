import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/archives/archives_screen.dart';
import 'package:orbixa/features/browser/orbixa_browser_screen.dart';
import 'package:orbixa/features/media/media_viewer_screen.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:orbixa/features/threads/thread_pane.dart';
import 'package:orbixa/main.dart';
import 'package:orbixa/plugins/built_in/foolfuuka_archive_adapter.dart';
import 'package:orbixa/plugins/built_in/futaba_adapter.dart';
import 'package:orbixa/plugins/built_in/lynxchan_adapter.dart';
import 'package:orbixa/plugins/built_in/textboard_adapter.dart';
import 'package:orbixa/plugins/built_in/vichan_adapter.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CompletedOnboarding extends OnboardingController {
  @override
  bool build() => true;
}

void main() {
  group('Accessibility guideline checks (U4)', () {
    testWidgets('OrbixaShell meets labeled tap target guideline', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      final handle = tester.ensureSemantics();
      try {
        const board = Board(
          sourceId: 'fourchan',
          boardId: 'g',
          title: 'Technology',
        );
        final op = Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '1',
          postId: '1',
          timestamp: DateTime(2026, 12, 14),
          subject: 'Accessible Thread',
          commentText: 'Hello accessible world.',
          isOp: true,
        );
        final thread = Thread(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '1',
          subject: 'Accessible Thread',
          opPost: op,
          posts: [op],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              onboardingCompletedProvider.overrideWith(
                _CompletedOnboarding.new,
              ),
              boardsProvider.overrideWith((_) async => const [board]),
              catalogProvider.overrideWith((_) async => [thread]),
              activeThreadProvider.overrideWith((_) async => thread),
            ],
            child: const OrbixaApp(),
          ),
        );
        await tester.pumpAndSettle();

        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      } finally {
        handle.dispose();
      }
    });

    testWidgets(
      'ThreadPane, ArchivesScreen, and MediaViewerScreen meet labeled tap target guidelines',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);

        final handle = tester.ensureSemantics();
        try {
          const att1 = Attachment(
            attachmentId: 'a1',
            sourceId: 'fourchan',
            boardId: 'g',
            threadId: '1',
            postId: '1',
            filename: 'photo1',
            extension: 'png',
            mimeType: 'image/png',
            mediaUrl: 'https://i.4cdn.org/g/1.png',
            thumbnailUrl: 'https://i.4cdn.org/g/1s.jpg',
            mediaKind: MediaKind.image,
          );
          const att2 = Attachment(
            attachmentId: 'a2',
            sourceId: 'fourchan',
            boardId: 'g',
            threadId: '1',
            postId: '1',
            filename: 'photo2',
            extension: 'png',
            mimeType: 'image/png',
            mediaUrl: 'https://i.4cdn.org/g/2.png',
            thumbnailUrl: 'https://i.4cdn.org/g/2s.jpg',
            mediaKind: MediaKind.image,
          );
          final op = Post(
            sourceId: 'fourchan',
            boardId: 'g',
            threadId: '1',
            postId: '1',
            timestamp: DateTime(2026, 12, 14),
            subject: 'Media Thread',
            commentText: 'Two images attached.',
            attachments: const [att1, att2],
            isOp: true,
          );
          final thread = Thread(
            sourceId: 'fourchan',
            boardId: 'g',
            threadId: '1',
            subject: 'Media Thread',
            opPost: op,
            posts: [op],
          );

          final container = ProviderContainer(
            overrides: [
              databaseProvider.overrideWithValue(db),
              activeThreadProvider.overrideWith((_) async => thread),
            ],
          );
          addTearDown(container.dispose);
          container.read(selectedThreadSummaryProvider.notifier).state = thread;

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: const MaterialApp(home: Scaffold(body: ThreadPane())),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          expect(
            find.bySemanticsLabel('Open image photo1.png'),
            findsOneWidget,
          );

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: const MaterialApp(home: Scaffold(body: ArchivesScreen())),
            ),
          );
          await tester.pumpAndSettle();
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: const MaterialApp(
                home: MediaViewerScreen(attachments: [att1, att2]),
              ),
            ),
          );
          await tester.pump();
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          expect(find.byTooltip('Back'), findsOneWidget);
          expect(find.byTooltip('More media actions'), findsOneWidget);
          expect(find.byTooltip('Download'), findsOneWidget);
        } finally {
          handle.dispose();
        }
      },
    );
  });

  group('Security scoping (A4)', () {
    test('generic adapters scope to source-host instead of wildcard *', () {
      const guard = PluginSecurityGuard();
      final genericPlugins = [
        VichanAdapter().metadata,
        LynxchanAdapter().metadata,
        FutabaAdapter().metadata,
        TextboardAdapter().metadata,
        FoolFuukaArchiveAdapter().metadata,
      ];

      for (final plugin in genericPlugins) {
        expect(plugin.supportedDomains, isNot(contains('*')));
        expect(
          plugin.supportedDomains,
          contains(PluginSecurityGuard.sourceHostScope),
        );
        // Allowed for its registered source host & subdomain.
        expect(
          () => guard.enforceDomainAccess(
            plugin: plugin,
            targetUri: Uri.parse('https://sub.board.example/catalog.json'),
            sourceBaseUrl: 'https://board.example',
          ),
          returnsNormally,
        );
        // Blocked for unrelated third-party domains.
        expect(
          () => guard.enforceDomainAccess(
            plugin: plugin,
            targetUri: Uri.parse('https://unrelated.evil.example/data'),
            sourceBaseUrl: 'https://board.example',
          ),
          throwsA(isA<PluginSecurityException>()),
        );
      }
    });

    testWidgets(
      'OrbixaBrowserScreen upgrades http:// initial URL to https://',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
            child: const MaterialApp(
              home: OrbixaBrowserScreen(initialUrl: 'http://example.org/page'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('https://example.org/page'), findsWidgets);
      },
    );
  });
}
