import 'dart:async';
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
    if (Platform.isIOS || Platform.isMacOS || Platform.isAndroid) {
      return 'libmpv (media_kit)';
    }
    return 'libmpv Desktop';
  }

  /// Checks whether the attachment extension/MIME is supported by device capabilities.
  bool isFormatSupported(Attachment attachment) {
    final ext = attachment.extension.toLowerCase().replaceAll('.', '');
    return ext == 'mp4' ||
        ext == 'm4v' ||
        ext == 'mov' ||
        ext == 'm3u8' ||
        ext == 'webm' ||
        ext == 'mkv' ||
        ext == 'gifv';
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
