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

    expect(find.byType(OnboardingScreen), findsOneWidget);
    expect(find.text('Sources'), findsOneWidget);
    expect(find.text('Keep offline copies'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Reading'), findsOneWidget);
    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();
    expect(prefs.getString('orbixa_theme_mode'), 'light');
    await tester.tap(find.text('List'));
    await tester.pumpAndSettle();
    expect(prefs.getString('orbixa_catalog_view_mode'), 'compactList');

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
    expect(find.text('Browser'), findsOneWidget);
    expect(
      find.textContaining('Boards and archives come first'),
      findsOneWidget,
    );
    expect(find.text('Ad & Tracker Blocker'), findsOneWidget);
    expect(find.text('DuckDuckGo'), findsNothing);
    expect(find.text('Default Start Page'), findsNothing);
    await tester.tap(find.text('Ad & Tracker Blocker'));
    await tester.pumpAndSettle();
    expect(prefs.getBool('orbixa_browser_adblock_enabled'), isFalse);
    await tester.tap(find.text('Ad & Tracker Blocker'));
    await tester.pumpAndSettle();
    expect(prefs.getBool('orbixa_browser_adblock_enabled'), isTrue);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(find.byType(OnboardingScreen), findsNothing);
    expect(find.byType(OrbixaShell), findsOneWidget);
    expect(prefs.getBool(onboardingCompletedKey), isTrue);
  });

  testWidgets('Onboarding can set up more than one site', (tester) async {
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

    expect(find.text('Sources'), findsOneWidget);
    expect(db.getSources().where((s) => s.isEnabled).length, greaterThan(1));

    Future<void> tapSource(String name) async {
      final finder = find.text(name, skipOffstage: false);
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tapSource('420chan');
    await tapSource('8kun (Vichan)');

    final afterOff = {for (final s in db.getSources()) s.id: s.isEnabled};
    expect(afterOff['420chan'], isFalse);
    expect(afterOff['8kun'], isFalse);
    expect(afterOff['fourchan'], isTrue);

    await tapSource('420chan');
    final afterOn = {for (final s in db.getSources()) s.id: s.isEnabled};
    expect(afterOn['420chan'], isTrue);
    expect(afterOn['fourchan'], isTrue);
    expect(afterOn['8kun'], isFalse);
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

  testWidgets(
    'App update does not force onboarding again and offers dismissible What\'s New notice',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        onboardingCompletedKey: true,
        onboardingSchemaVersionKey: kOnboardingSchemaVersion,
        onboardingCompletedVersionKey: '17.0.0+1700',
        lastSeenAppVersionKey: '17.0.0+1700',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      // Same version skips onboarding and shows no update banner.
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('same-ver'),
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            appVersionProvider.overrideWithValue('17.0.0+1700'),
            boardsProvider.overrideWith((ref) async => const []),
          ],
          child: const OrbixaApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(OnboardingScreen), findsNothing);
      expect(find.byType(OrbixaShell), findsOneWidget);
      expect(find.textContaining('Updated to Orbixa'), findsNothing);

      // Point/major update skips onboarding and displays dismissible What's New banner.
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('updated-ver'),
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            appVersionProvider.overrideWithValue('17.1.0+1701'),
            boardsProvider.overrideWith((ref) async => const []),
          ],
          child: const OrbixaApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(OnboardingScreen), findsNothing);
      expect(find.byType(OrbixaShell), findsOneWidget);
      expect(find.textContaining('Updated to Orbixa 17.1.0'), findsOneWidget);
      expect(find.text("What's New"), findsOneWidget);

      await tester.tap(find.text("What's New"));
      await tester.pumpAndSettle();
      expect(find.textContaining("What's New in Orbixa"), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Updated to Orbixa 17.1.0'), findsOneWidget);

      await tester.tap(find.text('Dismiss'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Updated to Orbixa'), findsNothing);
      expect(prefs.getString(lastSeenAppVersionKey), '17.1.0+1701');
    },
  );

  testWidgets('Older onboarding schema version re-triggers onboarding', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      onboardingCompletedKey: true,
      onboardingSchemaVersionKey: 0,
      onboardingCompletedVersionKey: '17.0.0+1700',
    });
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

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Reading'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.byType(OrbixaShell), findsOneWidget);
    expect(prefs.getInt(onboardingSchemaVersionKey), kOnboardingSchemaVersion);
  });

  testWidgets(
    'Legacy completed flag without version or schema triggers onboarding once',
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
