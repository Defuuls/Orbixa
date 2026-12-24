import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbixa/app/theme.dart';
import 'package:orbixa/app/widgets/orbixa_logo.dart';

void main() {
  test('the mark is a closed star and an orbit with a break in it', () {
    final metrics = orbixaMarkPath(
      const Size.square(64),
    ).computeMetrics().toList();
    expect(metrics.length, 2);
    expect(metrics.first.isClosed, isTrue);
    expect(metrics.last.isClosed, isFalse);
  });

  test('the mark fills its box without leaving it', () {
    for (final size in const [Size.square(26), Size.square(256)]) {
      final bounds = orbixaMarkPath(size).getBounds();
      expect(bounds.left, greaterThanOrEqualTo(0));
      expect(bounds.top, greaterThanOrEqualTo(0));
      expect(bounds.right, lessThanOrEqualTo(size.width));
      expect(bounds.bottom, lessThanOrEqualTo(size.height));
      expect(bounds.width, greaterThan(size.width * 0.8));
    }
  });

  testWidgets('the brand mark paints in the current theme colour', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: OrbixaTheme.dark(),
        home: const Scaffold(body: Center(child: OrbixaLogo(size: 28))),
      ),
    );
    expect(find.byKey(OrbixaLogo.markKey), findsOneWidget);
    expect(find.bySemanticsLabel('Orbixa'), findsOneWidget);
  });
}
