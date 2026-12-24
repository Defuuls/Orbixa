import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbixa/app/theme.dart';
import 'package:orbixa/app/widgets/orbixa_logo.dart';

void main() {
  test('the mark is a closed star and an orbit with a break in it', () {
    const size = Size.square(64);
    expect(orbixaStarPath(size).computeMetrics().single.isClosed, isTrue);
    expect(orbixaOrbitPath(size).computeMetrics().single.isClosed, isFalse);
  });

  test('the break runs along the orbit and comes back around', () {
    const size = Size.square(64);
    Offset start(double turn) => orbixaOrbitPath(
      size,
      turn: turn,
    ).computeMetrics().single.getTangentForOffset(0)!.position;
    expect((start(0.5) - start(0)).distance, greaterThan(10));
    expect((start(1) - start(0)).distance, lessThan(0.01));
  });

  test('the mark fills its box without leaving it', () {
    for (final size in const [Size.square(26), Size.square(256)]) {
      final bounds = orbixaStarPath(
        size,
      ).getBounds().expandToInclude(orbixaOrbitPath(size).getBounds());
      expect(bounds.left, greaterThanOrEqualTo(0));
      expect(bounds.top, greaterThanOrEqualTo(0));
      expect(bounds.right, lessThanOrEqualTo(size.width));
      expect(bounds.bottom, lessThanOrEqualTo(size.height));
      expect(bounds.width, greaterThan(size.width * 0.8));
    }
  });

  testWidgets('the brand mark is pink and violet in both themes', (
    tester,
  ) async {
    for (final theme in [OrbixaTheme.dark(), OrbixaTheme.light()]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(body: Center(child: OrbixaLogo(size: 28))),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Orbixa'), findsOneWidget);
      final colors = orbixaMarkColors(theme.brightness);
      // The glow under each tube shows in the dark theme only.
      final mark = paints;
      for (final color in [colors.orbit, colors.star]) {
        if (colors.glows) mark.path(color: color.withValues(alpha: 0.35));
        mark.path(color: color);
      }
      expect(
        find.descendant(
          of: find.byKey(OrbixaLogo.markKey),
          matching: find.byType(CustomPaint),
        ),
        mark,
      );
      final page = theme.colorScheme.surface.computeLuminance();
      for (final color in [colors.star, colors.orbit]) {
        final tube = color.computeLuminance();
        final contrast =
            (math.max(tube, page) + 0.05) / (math.min(tube, page) + 0.05);
        expect(contrast, greaterThan(4.5), reason: '$color');
      }
    }
  });
}
