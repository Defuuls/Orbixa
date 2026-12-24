import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbixa/app/orbixa_icons.dart';
import 'package:orbixa/app/theme.dart';

const _size = 48;

/// The alpha of every pixel of the character [codePoint] in the icon font.
Future<Uint8List> _draw(int codePoint) async {
  final builder =
      ui.ParagraphBuilder(
          ui.ParagraphStyle(
            fontFamily: OrbixaIcons.fontFamily,
            fontSize: _size.toDouble(),
          ),
        )
        ..pushStyle(ui.TextStyle(color: const Color(0xFFFFFFFF)))
        ..addText(String.fromCharCode(codePoint));
  final paragraph = builder.build()
    ..layout(const ui.ParagraphConstraints(width: 200));
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawParagraph(paragraph, Offset.zero);
  final image = await recorder.endRecording().toImage(_size, _size);
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  return Uint8List.fromList([
    for (var i = 3; i < bytes.length; i += 4) bytes[i],
  ]);
}

Iterable<File> _appSources() => Directory('lib')
    .listSync(recursive: true)
    .whereType<File>()
    .where((file) => file.path.endsWith('.dart'));

double _contrast(Color a, Color b) {
  final (la, lb) = (a.computeLuminance(), b.computeLuminance());
  final (hi, lo) = la > lb ? (la, lb) : (lb, la);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  testWidgets('every icon has its own drawing in the font', (tester) async {
    await tester.runAsync(() async {
      final font = File('assets/fonts/OrbixaIcons.ttf').readAsBytesSync();
      await (FontLoader(
        OrbixaIcons.fontFamily,
      )..addFont(Future.value(ByteData.sublistView(font)))).load();

      final seen = <String, String>{};
      for (final MapEntry(key: name, value: icon) in OrbixaIcons.all.entries) {
        final pixels = await _draw(icon.codePoint);
        final ink = pixels.where((alpha) => alpha > 128).length;
        expect(ink, greaterThan(40), reason: '$name is blank');
        expect(
          ink,
          lessThan(_size * _size * 0.6),
          reason: '$name is a solid block',
        );
        final twin = seen[pixels.join(',')];
        expect(twin, isNull, reason: '$name looks the same as $twin');
        seen[pixels.join(',')] = name;
      }
    });
  });

  test('the app uses no stock icons', () {
    final stock = RegExp(r'\b(Cupertino)?Icons\.\w+');
    final found = [
      for (final file in _appSources())
        for (final match in stock.allMatches(file.readAsStringSync()))
          '${file.path}: ${match[0]}',
    ];
    expect(found, isEmpty);
  });

  test('every icon in the font is used by the app', () {
    final used = {
      for (final file in _appSources())
        if (!file.path.endsWith('orbixa_icons.dart'))
          for (final match in RegExp(
            r'OrbixaIcons\.(\w+)',
          ).allMatches(file.readAsStringSync()))
            match[1],
    };
    expect(OrbixaIcons.all.keys.where((name) => !used.contains(name)), isEmpty);
  });

  test('the selected tab stands out from the page in both themes', () {
    for (final theme in [OrbixaTheme.dark(), OrbixaTheme.light()]) {
      final scheme = theme.colorScheme;
      final icon = OrbixaTheme.neonIcon(scheme.brightness);
      expect(_contrast(icon.color!, scheme.surface), greaterThan(4.5));
    }
  });

  test('the selected tab glows only on black', () {
    expect(OrbixaTheme.neonIcon(Brightness.dark).shadows, isNotEmpty);
    expect(OrbixaTheme.neonIcon(Brightness.light).shadows, isNull);
  });
}
