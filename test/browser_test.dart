import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/app/widgets/linkified_text.dart';
import 'package:orbixa/features/browser/adblocker.dart';
import 'package:orbixa/features/browser/us_blocklists.dart';
import 'package:orbixa/features/browser/orbixa_browser_screen.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'AdblockerEngine blocks ad/tracker domains & subdomains and allows normal sites',
    () {
      final engine = AdblockerEngine();

      expect(
        engine.isBlockedUrl(
          'https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js',
        ),
        isTrue,
      );
      expect(
        engine.isBlockedUrl(
          'https://securepubads.g.doubleclick.net/tag/js/gpt.js',
        ),
        isTrue,
      );
      expect(engine.isBlockedUrl('https://popads.net/pop.js'), isTrue);
      expect(engine.isBlockedUrl('https://orbixa.app/docs'), isFalse);
      expect(
        engine.isBlockedUrl('https://en.wikipedia.org/wiki/Imageboard'),
        isFalse,
      );

      final blockers = engine.buildContentBlockers();
      expect(blockers.length, greaterThan(50));
      expect(engine.listCount, 5);

      engine.applyRemoteLists({
        'easylist': {'ads.example-network.test'},
        'easyprivacy': {'tracker.example-network.test'},
      });
      expect(
        engine.isBlockedUrl('https://cdn.ads.example-network.test/banner.js'),
        isTrue,
      );
      expect(
        engine.isBlockedUrl('https://tracker.example-network.test/pixel.gif'),
        isTrue,
      );
      expect(
        engine.isBlockedUrl('https://en.wikipedia.org/wiki/Imageboard'),
        isFalse,
      );
    },
  );

  test('parseBlocklist reads EasyList rules, hosts lines, and exceptions', () {
    const body = '''
! Title: sample
||pagead2.example.net^
||skip.example.net/ads.js
@@||allowed.example.net^
0.0.0.0 metrics.example.net
127.0.0.1 localhost
# comment
plain.example.net
##.adsbygoogle
''';

    final parsed = parseBlocklist(body);
    expect(parsed.blocked, contains('pagead2.example.net'));
    expect(parsed.blocked, contains('metrics.example.net'));
    expect(parsed.blocked, contains('plain.example.net'));
    expect(parsed.blocked, isNot(contains('skip.example.net')));
    expect(parsed.blocked, isNot(contains('allowed.example.net')));
    expect(parsed.blocked, isNot(contains('localhost')));
  });

  test(
    'AdblockListUpdater merges several US lists and reuses a fresh cache',
    () async {
      final dir = Directory.systemTemp.createTempSync('orbixa-blocklists');
      addTearDown(() => dir.deleteSync(recursive: true));
      final cache = File('${dir.path}/us_blocklists.json');
      final fetches = <String>[];
      Future<String> fakeFetch(Uri url) async {
        fetches.add(url.host);
        return switch (url.host) {
          'easylist-downloads.adblockplus.org'
              when url.path.endsWith('easylist.txt') =>
            '||from-easylist.example^',
          'easylist-downloads.adblockplus.org' => '||from-easyprivacy.example^',
          'pgl.yoyo.org' => '0.0.0.0 from-lowe.example',
          'adguardteam.github.io' => '||from-adguard.example^',
          'someonewhocares.org' => '0.0.0.0 from-pollock.example',
          _ => throw StateError(url.host),
        };
      }

      final engine = AdblockerEngine();
      final updater = AdblockListUpdater(
        fetcher: fakeFetch,
        cacheFile: cache,
        now: () => DateTime.utc(2026, 12, 19),
      );
      expect(await updater.refresh(engine), isTrue);
      expect(fetches, hasLength(5));
      expect(
        engine.isBlockedUrl('https://from-easylist.example/ad.js'),
        isTrue,
      );
      expect(
        engine.isBlockedUrl('https://from-easyprivacy.example/t.js'),
        isTrue,
      );
      expect(engine.isBlockedUrl('https://from-lowe.example/a.js'), isTrue);
      expect(engine.isBlockedUrl('https://from-adguard.example/a.js'), isTrue);
      expect(engine.isBlockedUrl('https://from-pollock.example/a.js'), isTrue);
      expect(engine.isBlockedUrl('https://doubleclick.net/ad'), isTrue);

      fetches.clear();
      final again = AdblockerEngine();
      final cached = AdblockListUpdater(
        fetcher: fakeFetch,
        cacheFile: cache,
        now: () => DateTime.utc(2026, 12, 19, 1),
      );
      expect(await cached.ensureLoaded(again), isTrue);
      expect(fetches, isEmpty);
      expect(again.isBlockedUrl('https://from-pollock.example/a.js'), isTrue);
    },
  );

  test(
    'Browser persistence memory survives ProviderContainer restart',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final c1 = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(c1.dispose);

      expect(c1.read(browserAdblockEnabledProvider), isTrue);
      c1.read(browserAdblockEnabledProvider.notifier).state = false;
      c1.read(browserLastUrlProvider.notifier).state =
          'https://orbixa.app/guide';
      c1
          .read(browserScrollPositionsProvider.notifier)
          .saveScrollY('https://orbixa.app/guide', 420);
      c1
          .read(browserBookmarksProvider.notifier)
          .add('https://orbixa.app/guide');
      c1
          .read(browserHistoryProvider.notifier)
          .recordVisit('https://orbixa.app/guide', title: 'Orbixa Guide');

      final c2 = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(c2.dispose);

      expect(c2.read(browserAdblockEnabledProvider), isFalse);
      expect(c2.read(browserLastUrlProvider), 'https://orbixa.app/guide');
      expect(
        c2
            .read(browserScrollPositionsProvider.notifier)
            .getScrollY('https://orbixa.app/guide'),
        420,
      );
      expect(c2.read(browserBookmarksProvider), ['https://orbixa.app/guide']);
      expect(c2.read(browserHistoryProvider).single.title, 'Orbixa Guide');
    },
  );

  testWidgets(
    'OrbixaBrowserScreen rejects private initial URLs before first load',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'orbixa_browser_last_url': 'https://127.0.0.1/admin',
      });
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const MaterialApp(home: OrbixaBrowserScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('https://example.com'), findsWidgets);
      expect(find.textContaining('127.0.0.1'), findsNothing);
    },
  );

  testWidgets(
    'OrbixaBrowserScreen restores last URL, toggles adblock & bookmarks',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'orbixa_browser_last_url': 'https://example.org/restored',
      });
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const MaterialApp(home: OrbixaBrowserScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('https://example.org/restored'), findsWidgets);
      expect(find.text('Internal Browser • Adblocker Active'), findsOneWidget);

      await tester.tap(find.byTooltip('Bookmark Page'));
      await tester.pumpAndSettle();
      expect(prefs.getStringList('orbixa_browser_bookmarks'), [
        'https://example.org/restored',
      ]);

      await tester.tap(find.byTooltip('Adblocker On (0 blocked)'));
      await tester.pumpAndSettle();
      expect(find.text('Internal Browser • Adblocker Paused'), findsOneWidget);
      expect(prefs.getBool('orbixa_browser_adblock_enabled'), isFalse);
    },
  );

  testWidgets('openOrbixaHyperlink pushes OrbixaBrowserScreen', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () {
                    openOrbixaHyperlink(context, 'https://orbixa.app/wiki');
                  },
                  child: const Text('Open Link'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Link'));
    await tester.pumpAndSettle();

    expect(find.byType(OrbixaBrowserScreen), findsOneWidget);
    expect(find.text('https://orbixa.app/wiki'), findsWidgets);
  });
}
