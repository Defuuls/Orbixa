import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';

/// Drops decoded images so a deleted thumbnail cannot stay on screen.
void evictDecodedImages() {
  final images = PaintingBinding.instance.imageCache;
  images.clear();
  images.clearLiveImages();
}

/// Deletes cached images, thumbnails, and videos, including ones still on screen.
Future<void> clearOrbixaMediaCache(WidgetRef ref) async {
  await ref.read(diskMediaCacheProvider).clear();
  ref.read(hoverScrubFrameCacheProvider).clear();
  evictDecodedImages();
  ref.read(mediaCacheGenerationProvider.notifier).state++;
}
