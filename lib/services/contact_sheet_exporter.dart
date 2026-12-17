import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:imageboard_database/imageboard_database.dart';

/// Locally renders a clean contact sheet / moodboard PNG from selected
/// archived media entries using Flutter's `dart:ui.PictureRecorder`.
class ContactSheetExporter {
  static Future<File> exportPng({
    required List<WallMediaEntry> entries,
    required String outputPath,
    bool includeFilenames = true,
    bool includeTimestamps = false,
    int columns = 4,
  }) async {
    final safeEntries = entries.isEmpty ? const <WallMediaEntry>[] : entries;
    final cols = columns.clamp(1, 6);
    final rows = safeEntries.isEmpty ? 1 : (safeEntries.length / cols).ceil();
    const tileWidth = 320.0;
    const tileHeight = 240.0;
    const gap = 16.0;
    const pad = 24.0;
    final captionHeight = (includeFilenames || includeTimestamps) ? 36.0 : 0.0;
    const headerHeight = 44.0;

    final totalWidth = pad * 2 + cols * tileWidth + (cols - 1) * gap;
    final totalHeight =
        pad * 2 +
        headerHeight +
        rows * (tileHeight + captionHeight) +
        (rows - 1) * gap;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, totalWidth, totalHeight));

    // Dark moodboard background
    canvas.drawRect(
      Rect.fromLTWH(0, 0, totalWidth, totalHeight),
      Paint()..color = const Color(0xFF121418),
    );

    // Header
    final headerPainter = TextPainter(
      text: TextSpan(
        text: 'Orbixa Contact Sheet • ${safeEntries.length} items',
        style: const TextStyle(
          color: Color(0xFFE6E1D9),
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: totalWidth - pad * 2);
    headerPainter.paint(canvas, const Offset(pad, pad));

    for (var i = 0; i < safeEntries.length; i++) {
      final entry = safeEntries[i];
      final col = i % cols;
      final row = i ~/ cols;
      final x = pad + col * (tileWidth + gap);
      final y = pad + headerHeight + row * (tileHeight + captionHeight + gap);
      final tileRect = Rect.fromLTWH(x, y, tileWidth, tileHeight);

      canvas.drawRRect(
        RRect.fromRectAndRadius(tileRect, const Radius.circular(10)),
        Paint()..color = const Color(0xFF1E2229),
      );

      final file = File(entry.localPath);
      if (file.existsSync()) {
        try {
          final bytes = await file.readAsBytes();
          final codec = await ui.instantiateImageCodec(
            bytes,
            targetWidth: tileWidth.toInt(),
          );
          final frame = await codec.getNextFrame();
          final img = frame.image;
          canvas.save();
          canvas.clipRRect(
            RRect.fromRectAndRadius(tileRect, const Radius.circular(10)),
          );
          paintImage(
            canvas: canvas,
            rect: tileRect,
            image: img,
            fit: BoxFit.cover,
          );
          canvas.restore();
          img.dispose();
          codec.dispose();
        } catch (_) {
          // Leave clean tile placeholder if image decoding fails.
        }
      }

      if (captionHeight > 0) {
        final parts = <String>[
          if (includeFilenames)
            entry.extension.isEmpty
                ? entry.filename
                : '${entry.filename}.${entry.extension}',
          if (includeTimestamps)
            entry.createdAt.toIso8601String().substring(0, 16),
        ];
        final captionPainter = TextPainter(
          text: TextSpan(
            text: parts.join(' • '),
            style: const TextStyle(
              color: Color(0xFF9EA6B2),
              fontSize: 11.5,
            ),
          ),
          maxLines: 1,
          ellipsis: '...',
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: tileWidth);
        captionPainter.paint(canvas, Offset(x + 2, y + tileHeight + 6));
      }
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(totalWidth.toInt(), totalHeight.toInt());
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();

    final outFile = File(outputPath);
    await outFile.parent.create(recursive: true);
    await outFile.writeAsBytes(byteData!.buffer.asUint8List(), flush: true);
    return outFile;
  }
}
