import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/app/theme.dart';
import 'package:orbixa/features/catalogs/catalog_pane.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:orbixa/features/settings/settings_screen.dart';
import 'package:orbixa/features/threads/thread_pane.dart';
import 'package:orbixa/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CompletedOnboarding extends OnboardingController {
  @override
  bool build() => true;
}

void main() {
  group('Phase 1 UI/UX improvements', () {
    test('Curated themes provide distinct palettes and OrbixaThemeColors', () {
      final dark = OrbixaTheme.forMode(OrbixaThemeMode.dark);
      final light = OrbixaTheme.forMode(OrbixaThemeMode.light);
      final oled = OrbixaTheme.forMode(OrbixaThemeMode.oled);
      final sepia = OrbixaTheme.forMode(OrbixaThemeMode.sepia);

      expect(dark.brightness, Brightness.dark);
      expect(light.brightness, Brightness.light);
      expect(oled.brightness, Brightness.dark);
      expect(oled.scaffoldBackgroundColor, const Color(0xFF000000));
      expect(sepia.brightness, Brightness.light);
      expect(sepia.scaffoldBackgroundColor, const Color(0xFFEBE4D5));

      expect(dark.extension<OrbixaThemeColors>(), isNotNull);
      expect(light.extension<OrbixaThemeColors>(), isNotNull);
      expect(oled.extension<OrbixaThemeColors>(), isNotNull);
      expect(sepia.extension<OrbixaThemeColors>(), isNotNull);
    });

    testWidgets('themeModeProvider persists and updates SettingsScreen', (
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
            onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
          ],
          child: const MaterialApp(home: Scaffold(body: SettingsScreen())),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('OLED • True black'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('OLED • True black'), findsOneWidget);
      expect(find.text('Sepia • Warm low-contrast'), findsOneWidget);

      await tester.tap(find.text('OLED • True black'));
      await tester.pumpAndSettle();

      expect(prefs.getString('orbixa_theme_mode'), 'oled');
    });

    testWidgets('CatalogPane toggles between Dense Grid and Compact List', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      const board = Board(
        sourceId: 'fourchan',
        boardId: 'g',
        title: 'Technology',
      );
      final thread = Thread(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '100',
        subject: 'Masonry Test',
        replyCount: 42,
        imageCount: 12,
        lastModified: DateTime.now().subtract(const Duration(minutes: 15)),
        opPost: Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '100',
          postId: '100',
          timestamp: DateTime.now().subtract(const Duration(hours: 1)),
          subject: 'Masonry Test',
          commentText: 'Testing catalog view modes.',
          isOp: true,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            catalogProvider.overrideWith((_) async => [thread]),
          ],
          child: MaterialApp(
            theme: OrbixaTheme.dark(),
            home: Consumer(
              builder: (context, ref, _) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (ref.read(selectedBoardProvider) == null) {
                    ref.read(selectedBoardProvider.notifier).state = board;
                  }
                });
                return const Scaffold(body: CatalogPane());
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(GridView), findsOneWidget);
      expect(find.text('42'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(find.text('15m'), findsOneWidget);

      await tester.tap(find.byTooltip('Switch to Compact List View'));
      await tester.pumpAndSettle();

      expect(find.byType(ListView), findsOneWidget);
      expect(prefs.getString('orbixa_catalog_view_mode'), 'compactList');
    });

    testWidgets(
      'ThreadPane shows hover popover on desktop and bottom sheet on mobile for >>quotes',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);

        final op = Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '200',
          postId: '200',
          timestamp: DateTime(2026, 12, 16, 10, 0),
          author: 'OP_User',
          subject: 'Quote Preview Thread',
          commentText: '>greentext line\nOriginal post body.',
          isOp: true,
        );
        final reply = Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '200',
          postId: '201',
          timestamp: DateTime(2026, 12, 16, 10, 5),
          author: 'Anon',
          commentText: '>>200\nReplying to OP.',
          replyToIds: const ['200'],
        );
        final thread = Thread(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '200',
          subject: 'Quote Preview Thread',
          opPost: op,
          posts: [op, reply],
        );

        // Desktop viewport: hover triggers OverlayEntry popover
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              onboardingCompletedProvider.overrideWith(
                _CompletedOnboarding.new,
              ),
              activeThreadProvider.overrideWith((_) async => thread),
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
                  return const Scaffold(body: ThreadPane());
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final quoteFinder = find.text('>>200').first;
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);
        await gesture.moveTo(tester.getCenter(quoteFinder));
        await tester.pumpAndSettle();

        expect(find.text('OP_User • No.200'), findsOneWidget);

        // Move away to dismiss popover cleanly
        await gesture.moveTo(Offset.zero);
        await tester.pump(const Duration(milliseconds: 200));

        // Mobile viewport: tap opens bottom sheet with Jump to post
        tester.view.physicalSize = const Size(400, 800);
        await tester.pumpAndSettle();

        await tester.tap(find.text('>>200').first);
        await tester.pumpAndSettle();

        expect(find.byType(BottomSheet), findsOneWidget);
        expect(find.text('Jump to post'), findsOneWidget);
      },
    );

    testWidgets('OrbixaApp renders with themeModeProvider override', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'orbixa_theme_mode': 'sepia'});
      final prefs = await SharedPreferences.getInstance();
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
            boardsProvider.overrideWith((_) async => const []),
          ],
          child: const OrbixaApp(),
        ),
      );
      await tester.pumpAndSettle();

      final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(
        materialApp.theme?.scaffoldBackgroundColor,
        const Color(0xFFEBE4D5),
      );
    });
  });
}
