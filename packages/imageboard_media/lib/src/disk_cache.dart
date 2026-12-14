import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

/// Bounded filesystem cache for thumbnails and full-resolution media.
class DiskMediaCache {
  DiskMediaCache({
    required this.cacheDirectory,
    this.maxBytes = 128 * 1024 * 1024, // 128 MB default cap
  });

  final String cacheDirectory;
  final int maxBytes;
  int? _trackedBytes;
  bool _evicting = false;
  bool _evictAgain = false;
  int _tempCounter = 0;

  String _keyForUrl(String url) => sha256.convert(utf8.encode(url)).toString();

  Future<File?> getFile(String url) async {
    final file = File('$cacheDirectory/${_keyForUrl(url)}');
    if (await file.exists()) {
      // Touch modified time only if stale, without blocking cache hit return.
      unawaited(
        file
            .lastModified()
            .then((modified) {
              final now = DateTime.now();
              if (now.difference(modified) > const Duration(minutes: 5)) {
                return file.setLastModified(now);
              }
              return null;
            })
            .catchError((_) => null),
      );
      return file;
    }
    return null;
  }

  Future<Uint8List?> getBytes(String url) async {
    final file = await getFile(url);
    if (file == null) return null;
    return file.readAsBytes();
  }

  Future<File> putBytes(String url, List<int> bytes) async {
    final dir = Directory(cacheDirectory);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final file = File('$cacheDirectory/${_keyForUrl(url)}');
    final existingSize = await file.exists() ? await file.length() : 0;
    final tmp = File('${file.path}.tmp.${_tempCounter++}');
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(file.path);
    } catch (_) {
      if (await tmp.exists()) {
        await tmp.delete();
      }
      rethrow;
    }
    if (_trackedBytes == null) {
      _trackedBytes = await currentSizeBytes();
    } else {
      _trackedBytes = (_trackedBytes! - existingSize + bytes.length).clamp(
        0,
        1 << 62,
      );
    }
    if (_trackedBytes! > maxBytes) {
      await _evictIfNeeded();
    }
    return file;
  }

  Future<int> currentSizeBytes() async {
    final dir = Directory(cacheDirectory);
    if (!await dir.exists()) return 0;
    var total = 0;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File && !entity.path.contains('.tmp.')) {
        total += await entity.length();
      }
    }
    return total;
  }

  Future<void> clear() async {
    final dir = Directory(cacheDirectory);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
    _trackedBytes = 0;
  }

  Future<void> _evictIfNeeded() async {
    if (_evicting) {
      _evictAgain = true;
      return;
    }
    _evicting = true;
    try {
      do {
        _evictAgain = false;
        final dir = Directory(cacheDirectory);
        if (!await dir.exists()) {
          _trackedBytes = 0;
          return;
        }

        final entries = <({File file, int size, DateTime modified})>[];
        var total = 0;

        await for (final entity in dir.list(followLinks: false)) {
          if (entity is File && !entity.path.contains('.tmp.')) {
            final stat = await entity.stat();
            total += stat.size;
            entries.add((
              file: entity,
              size: stat.size,
              modified: stat.modified,
            ));
          }
        }

        if (total <= maxBytes) {
          _trackedBytes = total;
          continue;
        }

        entries.sort((a, b) => a.modified.compareTo(b.modified));
        for (final entry in entries) {
          if (total <= maxBytes) break;
          if (await entry.file.exists()) {
            await entry.file.delete();
            total -= entry.size;
          }
        }
        _trackedBytes = total;
      } while (_evictAgain);
    } finally {
      _evicting = false;
    }
  }
}
