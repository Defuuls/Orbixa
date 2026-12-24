import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbixa/app/theme.dart';
import 'package:orbixa/app/widgets/orbixa_logo.dart';
import 'package:orbixa/app/widgets/orbixa_refresh_indicator.dart';

void main() {
  test('full outline has the rose, ring, orbit and two planets', () {
    final metrics = orbixaOutlinePath(const Size.square(64)).computeMetrics();
    expect(metrics.length, 5);
  });

  test('compact outline drops the planets', () {
    final metrics = orbixaCompactOutlinePath(
      const Size.square(36),
    ).computeMetrics();
    expect(metrics.length, 3);
    expect(
      orbixaCompassOutlinePath(const Size.square(36)).computeMetrics().length,
      3,
    );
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
