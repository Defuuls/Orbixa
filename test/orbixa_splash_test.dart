import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/app/theme.dart';
import 'package:orbixa/app/widgets/orbixa_splash.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:orbixa/features/settings/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Counts how often it starts, to show that the app is never rebuilt from
/// scratch.
class _App extends StatefulWidget {
  const _App(this.log);

  final List<String> log;

  @override
  State<_App> createState() => _AppState();
}

class _AppState extends State<_App> {
  @override
  void initState() {
    super.initState();
    widget.log.add('start');
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () => widget.log.add('press'),
          child: const Text('Open a board'),
        ),
      ),
    ),
  );
}

void main() {
  final overlay = find.byKey(OrbixaSplash.overlayKey);
  final button = find.text('Open a board');

  Future<List<String>> open(
    WidgetTester tester, {
    SplashGlow glow = SplashGlow.full,
  }) async {
    final log = <String>[];
    await tester.pumpWidget(OrbixaSplash(glow: glow, child: _App(log)));
    return log;
  }

  /// Plays the splash in frame-sized steps. One long pump is a stall, and a
  /// stall must not skip the star.
  Future<void> play(WidgetTester tester, Duration duration) async {
    const step = Duration(milliseconds: 16);
    var left = duration;
    while (left > Duration.zero) {
      final slice = left < step ? left : step;
      await tester.pump(slice);
      left -= slice;
    }
  }

  testWidgets('plays once, then hands over the running app', (tester) async {
    final log = await open(tester);
    expect(overlay, findsOneWidget);
    expect(button, findsOneWidget, reason: 'the app loads underneath');

    await tester.pump();
    await play(tester, const Duration(milliseconds: 900));
    final mid = tester.widget<CustomPaint>(
      find.descendant(of: overlay, matching: find.byType(CustomPaint)),
    );
    expect((mid.painter! as OrbixaSplashPainter).progress, greaterThan(0.1));
    await play(
      tester,
      OrbixaSplash.duration - const Duration(milliseconds: 920),
    );
    expect(overlay, findsOneWidget);
    await play(tester, const Duration(milliseconds: 40));
    await tester.pump();
    expect(overlay, findsNothing);
    expect(tester.hasRunningAnimations, isFalse);

    await tester.tap(button);
    expect(log, ['start', 'press']);

    await tester.pumpWidget(OrbixaSplash(child: _App(log)));
    await tester.pump();
    expect(overlay, findsNothing, reason: 'it does not play again');
  });

  testWidgets('a tap skips it without pressing what is behind', (tester) async {
    final log = await open(tester);
    await tester.pump();
    await play(tester, const Duration(milliseconds: 300));

    await tester.tap(button, warnIfMissed: false);
    await tester.pump();
    expect(overlay, findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
    expect(log, ['start']);

    await tester.tap(button);
    expect(log, ['start', 'press']);
  });

  testWidgets('a tap before the first animated frame skips it too', (
    tester,
  ) async {
    await open(tester);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(overlay, findsNothing);
  });

  testWidgets('a stalled frame does not skip the star', (tester) async {
    await open(tester);
    await tester.pump();
    // A cold start can sit on one frame for seconds. That stall must not
    // jump the opening past the star.
    await tester.pump(const Duration(seconds: 2));
    final mid = tester.widget<CustomPaint>(
      find.descendant(of: overlay, matching: find.byType(CustomPaint)),
    );
    expect((mid.painter! as OrbixaSplashPainter).progress, lessThan(0.2));
    expect(overlay, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('closing the app halfway leaves nothing running', (tester) async {
    await open(tester);
    await tester.pump();
    await play(tester, const Duration(milliseconds: 300));
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets('screen readers get the app right away', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.bySemanticsLabel('Open a board'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the status bar is light over the dark splash', (tester) async {
    await open(tester);
    await tester.pump();
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.light);
    await tester.pumpAndSettle();
  });

  for (final (name, features) in const [
    ('iPhone', FakeAccessibilityFeatures(reduceMotion: true)),
    ('Android', FakeAccessibilityFeatures(disableAnimations: true)),
  ]) {
    testWidgets('reduced motion on $name shows a still mark', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = features;
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await open(tester);
      await tester.pump();
      final paint = tester.widget<CustomPaint>(
        find.descendant(of: overlay, matching: find.byType(CustomPaint)),
      );
      expect((paint.painter! as OrbixaSplashPainter).still, isTrue);

      // It stays long enough to be seen, and is shorter than the animation.
      await play(tester, const Duration(milliseconds: 1200));
      expect(overlay, findsOneWidget);
      await play(tester, const Duration(milliseconds: 220));
      await tester.pump();
      expect(overlay, findsNothing);
    });
  }

  testWidgets('the lighter glow is blurred once and freed after', (
    tester,
  ) async {
    final log = await open(tester, glow: SplashGlow.lighter);
    await tester.pump();
    SplashGlowPictures? pictures() =>
        (tester
                    .widget<CustomPaint>(
                      find.descendant(
                        of: overlay,
                        matching: find.byType(CustomPaint),
                      ),
                    )
                    .painter!
                as OrbixaSplashPainter)
            .pictures;
    final first = pictures()!;
    await play(tester, const Duration(milliseconds: 1000));
    expect(pictures(), same(first));

    await tester.pumpAndSettle();
    expect(overlay, findsNothing);
    expect(log, ['start']);
    await tester.pumpWidget(const SizedBox());
    expect(first.star.debugDisposed, isTrue);
    expect(first.orbit.debugDisposed, isTrue);
  });

  testWidgets('the glow choice in Settings is saved and read back', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'orbixa_splash_glow': 'unknown'});
    final prefs = await SharedPreferences.getInstance();
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    final overrides = [
      databaseProvider.overrideWithValue(db),
      sharedPreferencesProvider.overrideWithValue(prefs),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: const MaterialApp(home: Scaffold(body: SettingsScreen())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'splash');
    await tester.pumpAndSettle();

    final choice = find.byType(SegmentedButton<SplashGlow>);
    await tester.ensureVisible(choice);
    await tester.pumpAndSettle();
    expect(tester.widget<SegmentedButton<SplashGlow>>(choice).selected, {
      SplashGlow.full,
    }, reason: 'a value it does not know falls back to Full');

    await tester.tap(find.text('Lighter'));
    await tester.pumpAndSettle();
    expect(prefs.getString('orbixa_splash_glow'), 'lighter');

    final restarted = ProviderContainer(overrides: overrides);
    addTearDown(restarted.dispose);
    expect(restarted.read(splashGlowProvider), SplashGlow.lighter);
  });

  test('the open star clears every corner of any screen', () {
    for (final size in const [
      Size(320, 568),
      Size(393, 852),
      Size(852, 393),
      Size(1024, 1366),
      Size(1280, 900),
      Size(3440, 1080),
      Size(200, 1600),
    ]) {
      final star = OrbixaSplashPainter.openingStar(size, open: 1);
      final screen = (Offset.zero & size).deflate(0.5);
      for (final corner in [
        screen.topLeft,
        screen.topRight,
        screen.bottomLeft,
        screen.bottomRight,
      ]) {
        expect(star.contains(corner), isTrue, reason: '$corner of $size');
      }
    }
  });

  test('the star only ever grows as it opens', () {
    var last = 0.0;
    for (var i = 0; i <= 20; i++) {
      final width = OrbixaSplashPainter.openingStar(
        const Size(393, 852),
        open: i / 20,
      ).getBounds().width;
      expect(width, greaterThan(last));
      last = width;
    }
  });

  test('the launch screens have the color the splash starts on', () {
    const ground = OrbixaTheme.splashGround;
    const res = 'android/app/src/main/res';
    final hex = ground.toARGB32().toRadixString(16).padLeft(8, '0');
    expect(
      File('$res/values/colors.xml').readAsStringSync(),
      contains('<color name="splash_ground">#${hex.toUpperCase()}</color>'),
    );
    for (final (file, use) in const [
      ('drawable/launch_background.xml', '@color/splash_ground'),
      ('values/styles.xml', '@drawable/launch_background'),
      ('values/styles.xml', '@color/splash_ground'),
      ('values-night/styles.xml', '@color/splash_ground'),
      (
        'values-v31/styles.xml',
        'windowSplashScreenBackground">@color/splash_ground',
      ),
    ]) {
      expect(
        File('$res/$file').readAsStringSync(),
        contains(use),
        reason: file,
      );
    }

    final storyboard = File(
      'ios/Runner/Base.lproj/LaunchScreen.storyboard',
    ).readAsStringSync();
    final color = RegExp(
      r'key="backgroundColor" red="([\d.]+)" green="([\d.]+)" blue="([\d.]+)"',
    ).firstMatch(storyboard)!;
    for (final (i, channel) in [ground.r, ground.g, ground.b].indexed) {
      expect(double.parse(color[i + 1]!), closeTo(channel, 0.001));
    }
  });
}
