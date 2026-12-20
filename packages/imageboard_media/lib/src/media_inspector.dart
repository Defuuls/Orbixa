import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:imageboard_models/imageboard_models.dart';

/// Shared media inspection, magic-byte verification, and hashing utilities.
class MediaInspector {
  const MediaInspector();

  static const Set<String> imageExtensions = {
    'jpg',
    'jpeg',
    'png',
    'gif',
    'webp',
    'bmp',
    'avif',
  };

  /// Containers libmpv (media_kit) can demux. Playback still waits for a
  /// decoded video track, so an unrecognized codec fails closed.
  static const Set<String> videoExtensions = {
    'mp4',
    'm4v',
    'mov',
    'webm',
    'mkv',
    'm3u8',
    'gifv',
    'avi',
    'wmv',
    'asf',
    'mpeg',
    'mpg',
    'ts',
    'm2ts',
    'mts',
    'flv',
    'ogv',
    '3gp',
    '3g2',
    'vob',
  };

  static const Set<String> audioExtensions = {
    'mp3',
    'ogg',
    'opus',
    'flac',
    'wav',
    'aac',
  };

  MediaKind classifyExtension(String extension) {
    final ext = extension.toLowerCase().replaceAll('.', '');
    if (imageExtensions.contains(ext)) return MediaKind.image;
    if (videoExtensions.contains(ext)) return MediaKind.video;
    if (audioExtensions.contains(ext)) return MediaKind.audio;
    if (ext == 'pdf' || ext == 'txt') return MediaKind.document;
    return MediaKind.unknown;
  }

  /// Computes SHA-256 hex digest for deduplication and integrity manifest.
  String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

  /// Identifies file signature from magic bytes; returns null if unrecognized.
  String? detectFileSignature(Uint8List bytes) {
    if (bytes.length < 4) return null;

    // PNG: 89 50 4E 47
    if (bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    // JPEG: FF D8 FF
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    // GIF: 47 49 46 38
    if (bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x38) {
      return 'image/gif';
    }
    // WEBP: RIFF....WEBP
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    // WebM / Matroska: 1A 45 DF A3
    if (bytes[0] == 0x1A &&
        bytes[1] == 0x45 &&
        bytes[2] == 0xDF &&
        bytes[3] == 0xA3) {
      return 'video/webm';
    }
    // ASF / WMV: 30 26 B2 75
    if (bytes[0] == 0x30 &&
        bytes[1] == 0x26 &&
        bytes[2] == 0xB2 &&
        bytes[3] == 0x75) {
      return 'video/x-ms-wmv';
    }
    // FLV: 46 4C 56
    if (bytes[0] == 0x46 && bytes[1] == 0x4C && bytes[2] == 0x56) {
      return 'video/x-flv';
    }
    // MPEG program stream: 00 00 01 BA
    if (bytes[0] == 0x00 &&
        bytes[1] == 0x00 &&
        bytes[2] == 0x01 &&
        bytes[3] == 0xBA) {
      return 'video/mpeg';
    }
    // AVI: RIFF....AVI
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x41 &&
        bytes[9] == 0x56 &&
        bytes[10] == 0x49 &&
        bytes[11] == 0x20) {
      return 'video/x-msvideo';
    }
    // MP4 / ISO BMFF: ....ftyp
    if (bytes.length >= 8 &&
        bytes[4] == 0x66 &&
        bytes[5] == 0x74 &&
        bytes[6] == 0x79 &&
        bytes[7] == 0x70) {
      if (bytes.length >= 12) {
        final brand = String.fromCharCodes(bytes.sublist(8, 12));
        if (brand == 'avif' || brand == 'avis') {
          return 'image/avif';
        }
        if (brand == 'heic' || brand == 'heix' || brand == 'mif1') {
          return 'image/heic';
        }
      }
      return 'video/mp4';
    }
    return null;
  }

  /// Checks whether magic bytes are compatible with expected MIME type.
  bool signatureMatchesMime(Uint8List bytes, String expectedMime) {
    final detected = detectFileSignature(bytes);
    if (detected == null) return false;
    final norm = expectedMime.toLowerCase().split(';').first.trim();
    if (detected == norm) return true;
    if (detected == 'image/jpeg' && norm == 'image/jpg') return true;
    return false;
  }

  /// Rejects executable binaries (ELF, PE/MZ, Mach-O) and active script/HTML payloads.
  bool isDangerousExecutableOrScript(Uint8List bytes) {
    if (bytes.length >= 4) {
      // ELF: 7F 45 4C 46
      if (bytes[0] == 0x7F &&
          bytes[1] == 0x45 &&
          bytes[2] == 0x4C &&
          bytes[3] == 0x46) {
        return true;
      }
      // Mach-O: FE ED FA CE / FE ED FA CF / CF FA ED FE / CA FE BA BE
      if ((bytes[0] == 0xFE && bytes[1] == 0xED && bytes[2] == 0xFA) ||
          (bytes[0] == 0xCF && bytes[1] == 0xFA && bytes[2] == 0xED) ||
          (bytes[0] == 0xCA &&
              bytes[1] == 0xFE &&
              bytes[2] == 0xBA &&
              bytes[3] == 0xBE)) {
        return true;
      }
    }
    // PE/MZ: 4D 5A
    if (bytes.length >= 2 && bytes[0] == 0x4D && bytes[1] == 0x5A) {
      return true;
    }
    // Shebang (#!)
    if (bytes.length >= 2 && bytes[0] == 0x23 && bytes[1] == 0x21) {
      return true;
    }
    // HTML/SVG/XML masquerading as media (strip optional UTF-8 BOM)
    final prefixLen = bytes.length < 256 ? bytes.length : 256;
    var start = 0;
    if (prefixLen >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      start = 3;
    }
    final head = String.fromCharCodes(
      bytes.sublist(start, prefixLen),
    ).trimLeft().toLowerCase();
    if (head.startsWith('<!doctype html') ||
        head.startsWith('<html') ||
        head.startsWith('<script') ||
        head.startsWith('<svg') ||
        head.startsWith('<?xml')) {
      return true;
    }
    return false;
  }
}

/// Bounded in-memory LRU cache for thumbnails & metadata.
class BoundedMediaCache<K, V> {
  BoundedMediaCache({this.maxEntries = 256});

  final int maxEntries;
  final Map<K, V> _entries = <K, V>{};

  int get length => _entries.length;

  V? get(K key) {
    final value = _entries.remove(key);
    if (value != null) {
      _entries[key] = value;
    }
    return value;
  }

  void put(K key, V value) {
    _entries.remove(key);
    _entries[key] = value;
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  void clear() => _entries.clear();
}
