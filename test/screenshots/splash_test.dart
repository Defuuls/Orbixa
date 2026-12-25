@Tags(['screenshot'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbixa/app/widgets/orbixa_splash.dart';

/// Moments of the opening splash, over a plain page in place of the app. Update
/// them the same way as `screens_test.dart`.
void main() {
  void moment(
    String name,
    int milliseconds, {
    Size size = const Size(393, 852),
    bool still = false,
    SplashGlow glow = SplashGlow.full,
  }) {
    testWidgets('splash $name', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = size;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(reduceMotion: still);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpWidget(
        OrbixaSplash(
          glow: glow,
          child: const ColoredBox(color: Color(0xFFFFFFFF)),
        ),
      );
      await tester.pump();
      await tester.pump(Duration(milliseconds: milliseconds));
      await expectLater(
        find.byType(OrbixaSplash),
        matchesGoldenFile('goldens/splash_$name.png'),
      );
      await tester.pumpAndSettle();
    }, skip: !Platform.isLinux);
  }

  moment('iPhone_start', 0);
  moment('iPhone_drawing', 420);
  moment('iPhone_lit', 760);
  moment('iPhone_opening', 1240);
  moment('iPhone_almost_open', 1380);
  moment('iPhone_still', 300, still: true);
  moment('iPhone_lit_lighter', 760, glow: SplashGlow.lighter);
  moment('iPhone_opening_lighter', 1240, glow: SplashGlow.lighter);
  moment('desktop_opening', 1240, size: const Size(1280, 900));
}
