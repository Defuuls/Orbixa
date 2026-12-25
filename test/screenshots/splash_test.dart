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
      const step = Duration(milliseconds: 16);
      var left = Duration(milliseconds: milliseconds);
      while (left > Duration.zero) {
        final slice = left < step ? left : step;
        await tester.pump(slice);
        left -= slice;
      }
      await expectLater(
        find.byType(OrbixaSplash),
        matchesGoldenFile('goldens/splash_$name.png'),
      );
      await tester.pumpAndSettle();
    }, skip: !Platform.isLinux);
  }

  moment('iPhone_start', 0);
  moment('iPhone_drawing', 1008);
  moment('iPhone_lit', 1824);
  moment('iPhone_opening', 2976);
  moment('iPhone_almost_open', 3312);
  moment('iPhone_still', 525, still: true);
  moment('iPhone_lit_lighter', 1824, glow: SplashGlow.lighter);
  moment('iPhone_opening_lighter', 2976, glow: SplashGlow.lighter);
  moment('desktop_opening', 2976, size: const Size(1280, 900));
}
