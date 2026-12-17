import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Lightweight 64-bit difference hash (dHash) utility for visual similarity
/// and duplicate reaction-image detection without external image packages.
class PerceptualHashService {
  /// Computes a 16-character hex 64-bit dHash from an encoded image file
  /// (PNG, JPEG, WebP, GIF) using Flutter's native `dart:ui` codec.
  static Future<String?> computeDHashFromFile(String filePath) async {
    try {
      final file = File(filePath);
      if (!file.existsSync()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      return await computeDHashFromBytes(bytes);
    } catch (_) {
      return null;
    }
  }

  /// Computes a 16-character hex 64-bit dHash from encoded image bytes.
  static Future<String?> computeDHashFromBytes(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 9,
        targetHeight: 8,
      );
      final frame = await codec.getNextFrame();
      final byteData = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      frame.image.dispose();
      codec.dispose();
      if (byteData == null) return null;
      return computeDHashFromRgba(
        byteData.buffer.asUint8List(),
        9,
        8,
      );
    } catch (_) {
      return null;
    }
  }

  /// Pure-Dart 64-bit dHash on raw RGBA bytes (9x8 or arbitrary dimensions).
  /// Compares each pixel's luminance to its right neighbor across an 8x8 grid.
  static String computeDHashFromRgba(Uint8List rgba, int width, int height) {
    if (width < 2 || height < 1 || rgba.length < width * height * 4) {
      return '0000000000000000';
    }

    // Sample onto 9x8 grid if caller passed larger dimensions.
    final lum = List<double>.filled(9 * 8, 0.0);
    for (var y = 0; y < 8; y++) {
      final srcY = (y * height / 8).floor().clamp(0, height - 1);
      for (var x = 0; x < 9; x++) {
        final srcX = (x * width / 9).floor().clamp(0, width - 1);
        final idx = (srcY * width + srcX) * 4;
        final r = rgba[idx];
        final g = rgba[idx + 1];
        final b = rgba[idx + 2];
        lum[y * 9 + x] = 0.299 * r + 0.587 * g + 0.114 * b;
      }
    }

    final nibbles = StringBuffer();
    var currentNibble = 0;
    var bitInNibble = 0;
    for (var y = 0; y < 8; y++) {
      for (var x = 0; x < 8; x++) {
        final left = lum[y * 9 + x];
        final right = lum[y * 9 + x + 1];
        final bit = left > right ? 1 : 0;
        currentNibble = (currentNibble << 1) | bit;
        bitInNibble++;
        if (bitInNibble == 4) {
          nibbles.write(currentNibble.toRadixString(16));
          currentNibble = 0;
          bitInNibble = 0;
        }
      }
    }
    return nibbles.toString();
  }
}
