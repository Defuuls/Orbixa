import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbixa/app/orbixa_icons.dart';
import 'package:orbixa/features/media/library_video_poster.dart';
import 'package:orbixa/features/media/orbixa_local_image.dart';
import 'package:orbixa/platform/device_performance.dart';

void main() {
  test('library video poster path is a sidecar next to the video', () {
    expect(
      libraryVideoPosterPath('/tmp/clip.webm'),
      '/tmp/clip.webm.poster.jpg',
    );
  });

  testWidgets(
    'OrbixaLocalImage shows refresh badge when the local file is missing',
    (tester) async {
      final missing = File(
        '${Directory.systemTemp.path}/orbixa_missing_local_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OrbixaLocalImage(
              file: missing,
              width: 120,
              height: 120,
              errorWidget: const Text('missing'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('missing'), findsOneWidget);
      expect(find.byIcon(OrbixaIcons.refresh), findsOneWidget);
      expect(find.byTooltip('Tap to retry'), findsOneWidget);
    },
  );

  testWidgets('OrbixaLocalImage retry keeps the affordance when still missing', (
    tester,
  ) async {
    final missing = File(
      '${Directory.systemTemp.path}/orbixa_still_missing_${DateTime.now().microsecondsSinceEpoch}.png',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OrbixaLocalImage(
            file: missing,
            width: 64,
            height: 64,
            errorWidget: const Text('gone'),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('gone'), findsOneWidget);

    await tester.tap(find.byIcon(OrbixaIcons.refresh));
    await tester.pump();
    expect(find.text('gone'), findsOneWidget);
    expect(find.byIcon(OrbixaIcons.refresh), findsOneWidget);
  });

  test('DevicePerformance still caps local decode edges', () {
    final profile = DevicePerformance.forClass(DeviceClass.debianDesktop);
    expect(profile.capDecode(9000), 5120);
  });
}
