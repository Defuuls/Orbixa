import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

img.Image _png(String path) => img.decodePng(File(path).readAsBytesSync())!;

void main() {
  test('every iPhone and iPad icon is there, at its size, and opaque', () {
    const folder = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
    final contents =
        jsonDecode(File('$folder/Contents.json').readAsStringSync())
            as Map<String, dynamic>;
    for (final entry
        in (contents['images'] as List).cast<Map<String, dynamic>>()) {
      final points = double.parse((entry['size'] as String).split('x').first);
      final scale = int.parse((entry['scale'] as String).replaceAll('x', ''));
      final icon = _png('$folder/${entry['filename']}');
      expect(icon.width, (points * scale).round(), reason: '$entry');
      expect(icon.height, icon.width, reason: '$entry');
      // The App Store turns down a transparent icon.
      expect(icon.hasAlpha, isFalse, reason: '$entry');
    }
  });

  test('every Android density has its icon', () {
    const res = 'android/app/src/main/res';
    const densities = {
      'mdpi': 1.0,
      'hdpi': 1.5,
      'xhdpi': 2.0,
      'xxhdpi': 3.0,
      'xxxhdpi': 4.0,
    };
    for (final MapEntry(key: name, value: scale) in densities.entries) {
      expect(
        _png('$res/mipmap-$name/ic_launcher.png').width,
        (48 * scale).round(),
      );
      expect(
        _png('$res/mipmap-$name/ic_launcher_background.png').width,
        (108 * scale).round(),
      );
    }
    expect(
      File('$res/mipmap-anydpi-v26/ic_launcher.xml').readAsStringSync(),
      allOf(
        contains('@mipmap/ic_launcher_background'),
        contains('@drawable/ic_launcher_monochrome'),
      ),
    );
    expect(
      File('$res/drawable/ic_launcher_monochrome.xml').existsSync(),
      isTrue,
    );
  });

  test('the Linux and docs icons are at the size in their name', () {
    final named = RegExp(r'orbixa-(\d+)\.png$');
    for (final folder in ['assets/icons', 'docs/assets']) {
      final files = Directory(
        folder,
      ).listSync().where((file) => named.hasMatch(file.path));
      expect(files, isNotEmpty);
      for (final file in files) {
        expect(
          _png(file.path).width,
          int.parse(named.firstMatch(file.path)![1]!),
          reason: file.path,
        );
      }
    }
  });
}
