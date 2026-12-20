import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';

/// Playback state and position restoration registry for inline & fullscreen video.
class VideoPlaybackRegistry {
  final Map<String, Duration> _positions = <String, Duration>{};

  Duration getSavedPosition(String attachmentId) =>
      _positions[attachmentId] ?? Duration.zero;

  void savePosition(String attachmentId, Duration position) {
    _positions[attachmentId] = position;
  }

  /// Reports the native backend used on the current platform (Section 2 & 9).
  String get nativeBackendName {
    if (kIsWeb) return 'HTML5 Video';
    if (Platform.isIOS || Platform.isMacOS || Platform.isAndroid) {
      return 'libmpv (media_kit)';
    }
    return 'libmpv Desktop';
  }

  /// True when libmpv can try this container. A later track probe confirms
  /// that a video stream actually decoded.
  bool isFormatSupported(Attachment attachment) {
    final ext = attachment.extension.toLowerCase().replaceAll('.', '');
    if (MediaInspector.imageExtensions.contains(ext)) return false;
    if (MediaInspector.videoExtensions.contains(ext)) return true;
    return attachment.mimeType.toLowerCase().startsWith('video/');
  }
}

/// libmpv reports placeholder ids `auto` and `no` until a real track exists.
bool hasDecodableVideoTrack(Iterable<String> trackIds) {
  for (final id in trackIds) {
    if (id.isEmpty || id == 'auto' || id == 'no') continue;
    return true;
  }
  return false;
}
