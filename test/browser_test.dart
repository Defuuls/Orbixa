import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/app/widgets/linkified_text.dart';
import 'package:orbixa/features/browser/adblocker.dart';
import 'package:orbixa/features/browser/orbixa_browser_screen.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'AdblockerEngine blocks ad/tracker domains & subdomains and allows normal sites',
    () {
      const engine = AdblockerEngine();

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
