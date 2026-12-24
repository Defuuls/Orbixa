import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:imageboard_media/imageboard_media.dart';
import 'package:orbixa/app/orbixa_icons.dart';
import 'package:orbixa/app/theme.dart';

/// Loads the app's font, and the Material icons from the pinned Flutter SDK, so
/// text in screenshots is readable and the same on every machine.
Future<void> loadScreenshotFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) throw StateError('Run screenshots with `flutter test`.');
  Future<ByteData> font(String path) async =>
      ByteData.sublistView(await File(path).readAsBytes());

  final inter = FontLoader(OrbixaTheme.fontFamily);
  for (final weight in const ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    inter.addFont(font('assets/fonts/Inter-$weight.otf'));
  }
  await inter.load();
  await (FontLoader(
    OrbixaIcons.fontFamily,
  )..addFont(rootBundle.load('assets/fonts/OrbixaIcons.ttf'))).load();
  await (FontLoader('MaterialIcons')..addFont(
        font(
          '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
        ),
      ))
      .load();
}

/// Puts a plain gradient picture in [cache] for each URL, so nothing is
/// downloaded.
Future<void> seedPictures(DiskMediaCache cache, List<String> urls) async {
  const tints = [(230, 120, 80), (120, 190, 160), (110, 130, 220)];
  for (final (i, url) in urls.indexed) {
    final (r, g, b) = tints[i % tints.length];
    final picture = img.Image(width: 160, height: 100);
    for (final pixel in picture) {
      final fade = 0.35 + 0.65 * pixel.y / picture.height;
      final hill = 60 + 15 * math.sin(pixel.x / 18 + i);
      final shade = pixel.y > hill ? 0.3 : fade;
      pixel.setRgb(r * shade, g * shade, b * shade);
    }
    await cache.putBytes(url, img.encodePng(picture));
  }
}

/// Lets pictures load for real and animations finish.
///
/// Waits for the pictures themselves, because loading takes longer on a busy
/// machine and a blank tile would fail the comparison.
Future<void> settleScreen(WidgetTester tester, {bool Function()? until}) async {
  bool loading() =>
      !(until?.call() ?? true) ||
      find.byType(CircularProgressIndicator).evaluate().isNotEmpty ||
      tester.widgetList<RawImage>(find.byType(RawImage)).any((i) {
        return i.image == null;
      });

  for (var i = 0; i < 100 && (i < 6 || loading()); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pump(const Duration(milliseconds: 200));
  }
  expect(loading(), isFalse, reason: 'the screen never finished loading');
  await tester.pump(const Duration(milliseconds: 400));
}
