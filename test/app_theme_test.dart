import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbixa/app/theme.dart';
import 'package:orbixa/app/widgets/linkified_text.dart';

import 'support/test_app.dart';

void main() {
  final phone = TestLayoutVariant({TestLayout.androidPhone});

  ThemeData shown(WidgetTester tester) =>
      Theme.of(tester.element(find.byType(Scaffold).first));

  Future<void> open(WidgetTester tester, String? saved) => pumpOrbixaApp(
    tester,
    layout: TestLayout.androidPhone,
    savedSettings: {'orbixa_theme_mode': ?saved},
  );

  testWidgets('Device follows the device, also when it changes', (
    tester,
  ) async {
    final device = tester.platformDispatcher;
    device.platformBrightnessTestValue = Brightness.light;
    addTearDown(device.clearPlatformBrightnessTestValue);
    await open(tester, 'system');
    expect(shown(tester).scaffoldBackgroundColor, OrbixaTheme.lightCanvas);

    device.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(shown(tester).scaffoldBackgroundColor, OrbixaTheme.amoled);
  }, variant: phone);

  for (final (saved, brightness) in const [
    (null, Brightness.dark),
    ('dark', Brightness.dark),
    ('amoled', Brightness.dark),
    ('light', Brightness.light),
    ('sepia', Brightness.light),
  ]) {
    testWidgets('saved theme $saved is $brightness on any device', (
      tester,
    ) async {
      final device = tester.platformDispatcher;
      device.platformBrightnessTestValue = brightness == Brightness.dark
          ? Brightness.light
          : Brightness.dark;
      addTearDown(device.clearPlatformBrightnessTestValue);
      await open(tester, saved);
      expect(shown(tester).brightness, brightness);
    }, variant: phone);
  }

  testWidgets('high contrast strengthens the chosen theme', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(highContrast: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await open(tester, 'light');
    expect(shown(tester).colorScheme.onSurface, Colors.black);
  }, variant: phone);

  for (final brightness in Brightness.values) {
    testWidgets('the clock and battery can be read in $brightness', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: OrbixaTheme.forBrightness(brightness),
          home: Scaffold(appBar: AppBar(title: const Text('Home'))),
        ),
      );
      final style = tester
          .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
            find.descendant(
              of: find.byType(AppBar),
              matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
            ),
          )
          .value;
      expect(style.statusBarBrightness, brightness);
      expect(style.statusBarIconBrightness, isNot(brightness));
    });
  }

  test('every text style uses the bundled font', () {
    final text = OrbixaTheme.forBrightness(Brightness.dark).textTheme;
    for (final style in [
      text.titleLarge,
      text.bodyMedium,
      text.bodySmall,
      text.labelLarge,
      text.headlineSmall,
    ]) {
      expect(style?.fontFamily, OrbixaTheme.fontFamily);
    }
  });

  test('a highlighted keyword keeps the colour of the text around it', () {
    for (final color in const [Colors.black, Colors.white]) {
      final spans = buildLinkifiedSpans(
        'two drives',
        baseStyle: TextStyle(color: color),
        linkColor: Colors.blue,
        onLinkTap: (_) {},
        highlightKeywords: const ['drives'],
      );
      final style = (spans.last as TextSpan).style!;
      expect(style.color, color);
      expect(style.backgroundColor, isNotNull);
    }
  });
}
