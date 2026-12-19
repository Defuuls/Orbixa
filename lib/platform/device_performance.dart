import 'dart:io';

import 'package:flutter/painting.dart';

/// Scroll and image budgets for the machines Orbixa is tuned for.
///
/// Apple Silicon covers an iPhone 18 Pro Max and an 11-inch iPad with an M4.
/// Android covers a Pixel 10 Pro XL, including GrapheneOS, which has no Play
/// services and a stricter allocator, so its cache is a step smaller.
enum DeviceClass { appleSilicon, tensorAndroid, other }

class DevicePerformance {
  const DevicePerformance({
    required this.deviceClass,
    required this.imageCacheBytes,
    required this.imageCacheCount,
    required this.scrollCacheExtent,
    required this.maxDecodeEdge,
  });

  final DeviceClass deviceClass;
  final int imageCacheBytes;
  final int imageCacheCount;

  /// Extra logical pixels built ahead of the viewport so a 120 Hz fling
  /// already has the next cards decoded.
  final double scrollCacheExtent;

  /// Longest edge, in pixels, used when decoding a list or thread image.
  final int maxDecodeEdge;

  static DeviceClass classify({required bool apple, required bool android}) {
    if (apple) return DeviceClass.appleSilicon;
    if (android) return DeviceClass.tensorAndroid;
    return DeviceClass.other;
  }

  static DevicePerformance forClass(DeviceClass deviceClass) {
    return switch (deviceClass) {
      DeviceClass.appleSilicon => const DevicePerformance(
        deviceClass: DeviceClass.appleSilicon,
        imageCacheBytes: 256 * 1024 * 1024,
        imageCacheCount: 400,
        scrollCacheExtent: 1200,
        maxDecodeEdge: 2048,
      ),
      DeviceClass.tensorAndroid => const DevicePerformance(
        deviceClass: DeviceClass.tensorAndroid,
        imageCacheBytes: 192 * 1024 * 1024,
        imageCacheCount: 300,
        scrollCacheExtent: 900,
        maxDecodeEdge: 1600,
      ),
      DeviceClass.other => const DevicePerformance(
        deviceClass: DeviceClass.other,
        imageCacheBytes: 100 * 1024 * 1024,
        imageCacheCount: 200,
        scrollCacheExtent: 400,
        maxDecodeEdge: 1280,
      ),
    };
  }

  static DevicePerformance get current {
    return forClass(
      classify(
        apple: Platform.isIOS || Platform.isMacOS,
        android: Platform.isAndroid,
      ),
    );
  }

  static void applyImageCache() {
    final profile = current;
    final cache = PaintingBinding.instance.imageCache;
    cache.maximumSize = profile.imageCacheCount;
    cache.maximumSizeBytes = profile.imageCacheBytes;
  }

  /// Caps a decode dimension so a thumbnail never becomes a full photo.
  int capDecode(int pixels) {
    if (pixels <= 0) return pixels;
    return pixels > maxDecodeEdge ? maxDecodeEdge : pixels;
  }
}
