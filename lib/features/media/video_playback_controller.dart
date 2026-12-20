import 'dart:async';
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

/// One-at-a-time playback turns. A failed clip does not cancel the clips
/// queued behind it, so a fast swipe never leaves a hole in the sequence.
class PlaybackTurnQueue {
  Future<void> _tail = Future<void>.value();

  Future<T> run<T>(Future<T> Function() action) {
    final done = Completer<T>();
    _tail = _tail.catchError((Object _) {}).then((_) async {
      try {
        final value = await action();
        if (!done.isCompleted) done.complete(value);
      } catch (error, stack) {
        if (!done.isCompleted) done.completeError(error, stack);
      }
    });
    return done.future;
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
