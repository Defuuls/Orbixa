import 'dart:io';
import 'package:flutter/foundation.dart';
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
    if (Platform.isAndroid) return 'Media3 / ExoPlayer';
    if (Platform.isIOS || Platform.isMacOS) return 'AVPlayer';
    return 'Native Desktop Player';
  }

  /// Checks whether the attachment extension/MIME is supported by device capabilities.
  bool isFormatSupported(Attachment attachment) {
    final ext = attachment.extension.toLowerCase();
    if (ext == 'mp4' || ext == 'm4v' || ext == 'mov' || ext == 'm3u8') {
      return true;
    }
    if (ext == 'webm') {
      // Android Media3 & desktop support WebM natively; iOS requires VP9/AV1 or software decode.
      return !Platform.isIOS;
    }
    return false;
  }
}
