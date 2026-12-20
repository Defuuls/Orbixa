import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:orbixa/features/media/clear_media_cache.dart';

const _png = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'clearing the cache deletes thumbnail files and decoded images',
    () async {
      final dir = await Directory.systemTemp.createTemp('orbixa_thumb_clear_');
      addTearDown(() async {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final cache = DiskMediaCache(cacheDirectory: dir.path);
      const thumbUrl = 'https://cdn.example.com/thumb.jpg';
      final stored = await cache.putBytes(thumbUrl, _png);

      final completer = Completer<void>();
      final stream = FileImage(
        stored,
      ).resolve(const ImageConfiguration(size: Size(68, 68)));
      late ImageInfo info;
      final listener = ImageStreamListener((image, _) {
        info = image;
        if (!completer.isCompleted) completer.complete();
      }, onError: completer.completeError);
      stream.addListener(listener);
      await completer.future;
      expect(PaintingBinding.instance.imageCache.currentSize, greaterThan(0));
      expect(await cache.currentSizeBytes(), greaterThan(0));

      await cache.clear();
      evictDecodedImages();
      info.dispose();
      stream.removeListener(listener);

      expect(await cache.getFile(thumbUrl), isNull);
      expect(await cache.currentSizeBytes(), 0);
      expect(PaintingBinding.instance.imageCache.currentSize, 0);
    },
  );
}
