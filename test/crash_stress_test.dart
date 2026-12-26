import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/app/theme.dart';
import 'package:orbixa/features/browser/us_blocklists.dart';
import 'package:orbixa/features/media/media_viewer_screen.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:orbixa/main.dart';
import 'package:orbixa/services/vault_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/test_app.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('hostile blocklist text does not throw', () {
    final body = StringBuffer()
      ..writeln('not a list')
      ..writeln('||')
      ..writeln('0.0.0.0')
      ..writeln('#')
      ..writeln('@@||')
      ..writeln('||||^^^^');
    for (var i = 0; i < 5000; i++) {
      body.writeln('||ok$i.example^');
      body.writeln('0.0.0.0 junk$i.example');
      body.writeln('@@@ broken $i');
    }
    final parsed = parseBlocklist(body.toString());
    expect(parsed.blocked, contains('ok0.example'));
    expect(parsed.blocked.length, greaterThan(1000));
  });

  testWidgets('corrupt saved settings do not crash the settings screen', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'orbixa_cache_retention_days': 3,
      'orbixa_storage_quota_mb': 999,
      'orbixa_max_concurrent_downloads': 99,
      'orbixa_swipe_left_action': 'explode',
      'orbixa_swipe_right_action': 'explode',
      'orbixa_proxy_type': 'ftp',
      'orbixa_proxy_enabled': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);

    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
          onboardingCompletedProvider.overrideWith(CompletedOnboarding.new),
          boardsProvider.overrideWith((_) async => const <Board>[]),
        ],
        child: const OrbixaApp(),
      ),
    );
    await tester.pumpAndSettle();

    await openSettings(tester);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Privacy'));
    await tester.pumpAndSettle();
    expect(find.text('Cache & Search Retention'), findsOneWidget);
    expect(find.text('30 days'), findsWidgets);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Network'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Max Simultaneous Downloads'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'large catalog and thread survive flings, tabs, and theme flips',
    (tester) async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      const board = Board(
        sourceId: 'fourchan',
        boardId: 'g',
        title: 'Technology',
      );
      final threads = List<Thread>.generate(120, (i) {
        final post = Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '$i',
          postId: '$i',
          timestamp: DateTime(2026, 12, 1),
          subject: 'Stress thread $i',
          commentText: 'Body $i https://example.com/$i',
          isOp: true,
        );
        return Thread(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '$i',
          subject: 'Stress thread $i',
          replyCount: 40,
          opPost: post,
          posts: [post],
        );
      });
      final heavyPosts = List<Post>.generate(60, (i) {
        return Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '0',
          postId: '$i',
          timestamp: DateTime(2026, 12, 1).add(Duration(minutes: i)),
          subject: i == 0 ? 'Stress thread 0' : null,
          commentText: 'Reply $i >>${i == 0 ? 0 : i - 1}',
          isOp: i == 0,
        );
      });
      final heavy = Thread(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '0',
        subject: 'Stress thread 0',
        replyCount: heavyPosts.length - 1,
        opPost: heavyPosts.first,
        posts: heavyPosts,
      );

      tester.view.physicalSize = const Size(440 * 3, 956 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            onboardingCompletedProvider.overrideWith(CompletedOnboarding.new),
            boardsProvider.overrideWith((_) async => const [board]),
            catalogProvider.overrideWith((_, _) async => threads),
            threadProvider.overrideWith((_, _) async => heavy),
          ],
          child: const OrbixaApp(initialLocation: '/search'),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('/g/ — Technology'));
      await tester.pumpAndSettle();
      expect(find.text('Stress thread 0'), findsWidgets);
      expect(tester.takeException(), isNull);

      final catalogList = find.byType(Scrollable).first;
      for (var i = 0; i < 6; i++) {
        await tester.fling(catalogList, const Offset(0, -900), 4000);
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
      }

      await tester.tap(find.text('Stress thread 0').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final threadList = find.byType(Scrollable).last;
      for (var i = 0; i < 4; i++) {
        await tester.fling(threadList, const Offset(0, -700), 3000);
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
      }

      final container = ProviderScope.containerOf(
        tester.element(find.byType(OrbixaApp)),
      );
      for (final mode in [OrbixaThemeMode.light, OrbixaThemeMode.dark]) {
        container.read(themeModeProvider.notifier).state = mode;
        await tester.pump();
        expect(tester.takeException(), isNull);
      }

      // Search stays available in the collapsed bar and brings every tab back.
      await tapAppTab(tester, 'Search');
      await tester.pumpAndSettle();

      for (var i = 0; i < 8; i++) {
        await tester.tap(appTab(i.isEven ? 'Media' : 'Search'));
        await tester.pump();
        expect(tester.takeException(), isNull);
      }

      await tapAppTab(tester, 'Media');
      await tester.pumpAndSettle();
      await openSettings(tester);
      expect(tester.takeException(), isNull);
    },
  );

  test('a broken favorite does not abort a vault import', () async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    const raw = '''
{
  "favorites": [
    {"kind": "board"},
    {"id": "fourchan:g", "kind": "board", "sourceId": "fourchan", "boardId": "g", "title": "Technology"}
  ]
}
''';
    final res = await const VaultService().importVaultJson(raw, database: db);
    expect(res.favoritesRestored, 1);
    expect(db.getFavorites().single.boardId, 'g');
  });

  testWidgets('empty media viewer does not crash', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: MediaViewerScreen(attachments: [])),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
