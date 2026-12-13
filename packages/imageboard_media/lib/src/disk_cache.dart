import 'dart:async';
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
  int _writesSinceEvict = 0;
  DateTime _lastEvictCheck = DateTime.fromMillisecondsSinceEpoch(0);
  bool _evicting = false;

  String _keyForUrl(String url) => sha256.convert(url.codeUnits).toString();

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
    await file.writeAsBytes(bytes);
    _writesSinceEvict++;
    final now = DateTime.now();
    if (!_evicting &&
        (_writesSinceEvict >= 30 ||
            now.difference(_lastEvictCheck) > const Duration(seconds: 30))) {
      _writesSinceEvict = 0;
      _lastEvictCheck = now;
      await _evictIfNeeded();
    }
    return file;
  }

  Future<int> currentSizeBytes() async {
    final dir = Directory(cacheDirectory);
    if (!await dir.exists()) return 0;
    var total = 0;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File) {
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
  }

  Future<void> _evictIfNeeded() async {
    if (_evicting) return;
    _evicting = true;
    try {
      final dir = Directory(cacheDirectory);
      if (!await dir.exists()) return;

      final entries = <({File file, int size, DateTime modified})>[];
      var total = 0;

      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File) {
          final stat = await entity.stat();
          total += stat.size;
          entries.add((file: entity, size: stat.size, modified: stat.modified));
        }
      }

      if (total <= maxBytes) return;

      entries.sort((a, b) => a.modified.compareTo(b.modified));
      for (final entry in entries) {
        if (total <= maxBytes) break;
        await entry.file.delete();
        total -= entry.size;
      }
    } finally {
      _evicting = false;
    }
  }
}
