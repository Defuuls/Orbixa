import 'dart:io';

import 'package:flutter/painting.dart';

/// Scroll and image budgets for the machines Orbixa is tuned for.
///
/// Apple Silicon covers an iPhone 18 Pro Max and an 11-inch iPad with an M4.
/// Android covers a Pixel 10 Pro XL, including GrapheneOS, which has no Play
/// services and a stricter allocator, so its cache is a step smaller.
enum DeviceClass { appleSilicon, applePad, tensorAndroid, debianDesktop, other }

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

  static DeviceClass classify({
    required bool apple,
    required bool android,
    bool pad = false,
    bool linux = false,
    bool appleDesktop = false,
  }) {
    // Large macOS windows share Debian desktop decode/cache budgets.
    if (linux || appleDesktop) return DeviceClass.debianDesktop;
    if (apple && pad) return DeviceClass.applePad;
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
      // 11-inch M4 iPad: more RAM and a wider, taller viewport than the phone.
      DeviceClass.applePad => const DevicePerformance(
        deviceClass: DeviceClass.applePad,
        imageCacheBytes: 384 * 1024 * 1024,
        imageCacheCount: 700,
        scrollCacheExtent: 1800,
        maxDecodeEdge: 2560,
      ),
      DeviceClass.tensorAndroid => const DevicePerformance(
        deviceClass: DeviceClass.tensorAndroid,
        imageCacheBytes: 192 * 1024 * 1024,
        imageCacheCount: 300,
        scrollCacheExtent: 900,
        maxDecodeEdge: 1600,
      ),
      // Debian desktop monitors, including 4K and 5K, decode far past a phone.
      DeviceClass.debianDesktop => const DevicePerformance(
        deviceClass: DeviceClass.debianDesktop,
        imageCacheBytes: 768 * 1024 * 1024,
        imageCacheCount: 800,
        scrollCacheExtent: 1600,
        maxDecodeEdge: 5120,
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

  static DeviceClass? _applied;

  /// A large desktop window (Debian or macOS), not a phone/pad test surface.
  static bool isDebianDesktopViewport(Size logicalSize) {
    return logicalSize.longestSide >= 1400 && logicalSize.shortestSide >= 900;
  }

  static DevicePerformance get current {
    final applied = _applied;
    if (applied != null) return forClass(applied);
    return forClass(
      classify(
        apple: Platform.isIOS || Platform.isMacOS,
        android: Platform.isAndroid,
      ),
    );
  }

  static void applyImageCache() {
    _install(current);
  }

  /// Raises the cache for iPad, large macOS, or Debian desktop viewports.
  ///
  /// Large Apple windows use the same budgets as [DeviceClass.debianDesktop]
  /// so a full-size Mac monitor is not stuck on phone/pad decode caps.
  static void applyForViewport(Size logicalSize) {
    final apple = Platform.isIOS || Platform.isMacOS;
    final desktop = isDebianDesktopViewport(logicalSize);
    final next = classify(
      apple: apple,
      android: Platform.isAndroid,
      pad: apple && logicalSize.shortestSide >= 600,
      linux: Platform.isLinux && desktop,
      appleDesktop: Platform.isMacOS && desktop,
    );
    if (_applied == next) return;
    _applied = next;
    _install(forClass(next));
  }

  static void _install(DevicePerformance profile) {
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
