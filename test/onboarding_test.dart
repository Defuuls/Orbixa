import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/orbixa_shell.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:orbixa/features/onboarding/onboarding_screen.dart';
import 'package:orbixa/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('First launch shows OnboardingScreen and transitions to shell', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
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

    // Initial Welcome screen
    expect(find.byType(OnboardingScreen), findsOneWidget);
    expect(
      find.text('Chart every board. Preserve every thread.'),
      findsOneWidget,
    );

    // Step through all 6 onboarding pages
    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();
    expect(find.text('Universal Sources'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Privacy & Safety'), findsOneWidget);
    expect(find.text('Highlighted Keywords'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Add keyword to highlight...'),
      'flutter',
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('release'));
    await tester.pumpAndSettle();
    expect(
      prefs.getStringList('orbixa_highlighted_keywords'),
      containsAll(['flutter', 'release']),
    );

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Internal Browser'), findsOneWidget);
    expect(find.text('Ad & Tracker Blocker'), findsOneWidget);
    await tester.tap(find.text('DuckDuckGo'));
    await tester.pumpAndSettle();
    expect(
      prefs.getString('orbixa_browser_last_url'),
      'https://duckduckgo.com',
    );
    await tester.tap(find.text('Ad & Tracker Blocker'));
    await tester.pumpAndSettle();
    expect(prefs.getBool('orbixa_browser_adblock_enabled'), isFalse);
    await tester.tap(find.text('Ad & Tracker Blocker'));
    await tester.pumpAndSettle();
    expect(prefs.getBool('orbixa_browser_adblock_enabled'), isTrue);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Icon & Controls Guide'), findsOneWidget);
    expect(find.text('Navigation & Panes'), findsOneWidget);
    expect(find.text('Download All Media'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Offline Archiving & Media'), findsOneWidget);

    await tester.ensureVisible(find.text('Start Browsing'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start Browsing'));
    await tester.pumpAndSettle();

    expect(find.byType(OnboardingScreen), findsNothing);
    expect(find.byType(OrbixaShell), findsOneWidget);
    expect(prefs.getBool(onboardingCompletedKey), isTrue);
  });

  testWidgets('Skip button completes onboarding immediately', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
          boardsProvider.overrideWith((ref) async => const []),
        ],
        child: const OrbixaApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(OnboardingScreen), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();

    expect(find.byType(OrbixaShell), findsOneWidget);
    expect(prefs.getBool(onboardingCompletedKey), isTrue);
    expect(prefs.getString(onboardingCompletedVersionKey), kDefaultAppVersion);
  });

  testWidgets('App update forces user to redo onboarding', (tester) async {
    SharedPreferences.setMockInitialValues({
      onboardingCompletedKey: true,
      onboardingCompletedVersionKey: '11.0.0+1100',
    });
    final prefs = await SharedPreferences.getInstance();
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);

    // Same version skips onboarding.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
          appVersionProvider.overrideWithValue('11.0.0+1100'),
          boardsProvider.overrideWith((ref) async => const []),
        ],
        child: const OrbixaApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingScreen), findsNothing);
    expect(find.byType(OrbixaShell), findsOneWidget);

    // Updated version forces onboarding again.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
          appVersionProvider.overrideWithValue('12.0.0+1200'),
          boardsProvider.overrideWith((ref) async => const []),
        ],
        child: const OrbixaApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingScreen), findsOneWidget);

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.byType(OrbixaShell), findsOneWidget);
    expect(prefs.getString(onboardingCompletedVersionKey), '12.0.0+1200');
  });

  testWidgets(
    'Legacy completed flag without version forces onboarding on update',
    (tester) async {
      SharedPreferences.setMockInitialValues({onboardingCompletedKey: true});
      final prefs = await SharedPreferences.getInstance();
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            boardsProvider.overrideWith((ref) async => const []),
          ],
          child: const OrbixaApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(OnboardingScreen), findsOneWidget);
    },
  );
}
