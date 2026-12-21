import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'orbixa_video_player.dart';
import 'video_playback_controller.dart';

/// Fixed-count keyframe strip used for catalog/Reels hover scrub.
@immutable
class ScrubFrameStrip {
  const ScrubFrameStrip({
    required this.mediaUrl,
    required this.frames,
    required this.complete,
  });

  final String mediaUrl;
  final List<Uint8List> frames;
  final bool complete;

  int get frameCount => frames.length;

  bool get hasFrames => frames.isNotEmpty;

  /// 1-based index for HUD copy when [hasFrames].
  int keyframeIndex(double progress) {
    if (frames.isEmpty) return 1;
    final maxIndex = frames.length - 1;
    return (progress.clamp(0.0, 1.0) * maxIndex).round() + 1;
  }

  Uint8List? frameAt(double progress) {
    if (frames.isEmpty) return null;
    final maxIndex = frames.length - 1;
    final index = (progress.clamp(0.0, 1.0) * maxIndex).round();
    return frames[index];
  }
}

/// Produces JPEG (or PNG) keyframe bytes for [attachment].
typedef ScrubFrameGenerator =
    Future<List<Uint8List>?> Function(
      Attachment attachment, {
      required int frameCount,
      required DiskMediaCache? diskCache,
      void Function(List<Uint8List> partial)? onPartial,
      bool Function()? isCancelled,
    });

/// In-memory LRU of scrub strips, with optional disk persistence via
/// [DiskMediaCache] and a pluggable [generator] (media_kit by default).
class HoverScrubFrameCache extends ChangeNotifier {
  HoverScrubFrameCache({
    this.frameCount = defaultFrameCount,
    this.maxCachedStrips = 24,
    DiskMediaCache? diskCache,
    ScrubFrameGenerator? generator,
  }) : _diskCache = diskCache,
       _generator = generator ?? mediaKitScrubFrameGenerator;

  static const int defaultFrameCount = 10;
  static const String _diskKeyPrefix = 'orbixa-scrub-v1:';

  final int frameCount;
  final int maxCachedStrips;
  final DiskMediaCache? _diskCache;
  final ScrubFrameGenerator _generator;

  final LinkedHashMap<String, ScrubFrameStrip> _strips =
      LinkedHashMap<String, ScrubFrameStrip>();
  final Map<String, Future<ScrubFrameStrip?>> _inflight =
      <String, Future<ScrubFrameStrip?>>{};
  int _generationEpoch = 0;

  ScrubFrameStrip? peek(String mediaUrl) => _strips[mediaUrl];

  /// Returns a cached strip, loads from disk, or generates via [_generator].
  Future<ScrubFrameStrip?> ensureFrames(
    Attachment attachment, {
    void Function(ScrubFrameStrip partial)? onPartial,
  }) {
    final url = attachment.mediaUrl;
    final cached = _strips[url];
    if (cached != null && cached.complete) {
      _touch(url, cached);
      return Future<ScrubFrameStrip?>.value(cached);
    }

    final existing = _inflight[url];
    if (existing != null) {
      return existing;
    }

    final future = _loadOrGenerate(attachment, onPartial: onPartial);
    _inflight[url] = future;
    return future.whenComplete(() {
      _inflight.remove(url);
    });
  }

  Future<ScrubFrameStrip?> _loadOrGenerate(
    Attachment attachment, {
    void Function(ScrubFrameStrip partial)? onPartial,
  }) async {
    final url = attachment.mediaUrl;
    final fromDisk = await _readDiskStrip(url);
    if (fromDisk != null && fromDisk.complete) {
      _put(fromDisk);
      onPartial?.call(fromDisk);
      return fromDisk;
    }

    final epoch = _generationEpoch;
    bool isCancelled() => epoch != _generationEpoch;

    try {
      final frames = await _generator(
        attachment,
        frameCount: frameCount,
        diskCache: _diskCache,
        isCancelled: isCancelled,
        onPartial: (partial) {
          if (partial.isEmpty) return;
          final strip = ScrubFrameStrip(
            mediaUrl: url,
            frames: List<Uint8List>.from(partial),
            complete: false,
          );
          _put(strip);
          onPartial?.call(strip);
        },
      );
      if (frames == null || frames.isEmpty) {
        return _strips[url];
      }
      final strip = ScrubFrameStrip(
        mediaUrl: url,
        frames: frames,
        complete: frames.length >= frameCount,
      );
      _put(strip);
      unawaited(_writeDiskStrip(strip));
      onPartial?.call(strip);
      return strip;
    } catch (error, stack) {
      if (kDebugMode) {
        debugPrint('HoverScrubFrameCache: generate failed: $error\n$stack');
      }
      return _strips[url];
    }
  }

  void invalidate(String mediaUrl) {
    if (_strips.remove(mediaUrl) != null) {
      notifyListeners();
    }
  }

  void clear() {
    _generationEpoch++;
    _strips.clear();
    _inflight.clear();
    notifyListeners();
  }

  void _touch(String url, ScrubFrameStrip strip) {
    _strips.remove(url);
    _strips[url] = strip;
  }

  void _put(ScrubFrameStrip strip) {
    _strips.remove(strip.mediaUrl);
    _strips[strip.mediaUrl] = strip;
    while (_strips.length > maxCachedStrips) {
      _strips.remove(_strips.keys.first);
    }
    notifyListeners();
  }

  String _metaKey(String mediaUrl) => '$_diskKeyPrefix$mediaUrl#meta';
  String _frameKey(String mediaUrl, int index) =>
      '$_diskKeyPrefix$mediaUrl#f=$index';

  Future<ScrubFrameStrip?> _readDiskStrip(String mediaUrl) async {
    final disk = _diskCache;
    if (disk == null) return null;
    try {
      final meta = await disk.getBytes(_metaKey(mediaUrl));
      if (meta == null || meta.isEmpty) return null;
      final count = int.tryParse(String.fromCharCodes(meta));
      if (count == null || count <= 0) return null;
      final frames = <Uint8List>[];
      for (var i = 0; i < count; i++) {
        final bytes = await disk.getBytes(_frameKey(mediaUrl, i));
        if (bytes == null || bytes.isEmpty) {
          return frames.isEmpty
              ? null
              : ScrubFrameStrip(
                  mediaUrl: mediaUrl,
                  frames: frames,
                  complete: false,
                );
        }
        frames.add(bytes);
      }
      return ScrubFrameStrip(
        mediaUrl: mediaUrl,
        frames: frames,
        complete: true,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeDiskStrip(ScrubFrameStrip strip) async {
    final disk = _diskCache;
    if (disk == null || !strip.complete) return;
    try {
      for (var i = 0; i < strip.frames.length; i++) {
        await disk.putBytes(_frameKey(strip.mediaUrl, i), strip.frames[i]);
      }
      await disk.putBytes(
        _metaKey(strip.mediaUrl),
        strip.frames.length.toString().codeUnits,
      );
    } catch (_) {
      // Disk cache is best-effort; memory strip remains usable.
    }
  }
}

final PlaybackTurnQueue _scrubNativeQueue = PlaybackTurnQueue();

/// Default generator: seek a muted media_kit [Player] and screenshot frames.
Future<List<Uint8List>?> mediaKitScrubFrameGenerator(
  Attachment attachment, {
  required int frameCount,
  required DiskMediaCache? diskCache,
  void Function(List<Uint8List> partial)? onPartial,
  bool Function()? isCancelled,
}) {
  return _scrubNativeQueue.run(() async {
    if (isCancelled?.call() ?? false) return null;
    if (kIsWeb) return null;
    // Widget/unit tests do not initialize libmpv; skip native capture.
    if (Platform.environment.containsKey('FLUTTER_TEST')) return null;

    Player? player;
    try {
      final safeUri = await resolveScrubMediaUri(attachment, diskCache);
      if (isCancelled?.call() ?? false) return null;

      player = Player(
        configuration: const PlayerConfiguration(
          muted: true,
          bufferSize: 2 * 1024 * 1024,
        ),
      );
      // Attach a controller so libmpv has a video output for screenshots.
      VideoController(
        player,
        configuration: const VideoControllerConfiguration(
          enableHardwareAcceleration: true,
        ),
      );

      await player.setVolume(0);
      await player.open(Media(safeUri.toString()), play: false);
      if (isCancelled?.call() ?? false) return null;

      var duration = Duration.zero;
      for (var attempt = 0; attempt < 40; attempt++) {
        if (isCancelled?.call() ?? false) return null;
        duration = player.state.duration;
        if (duration > Duration.zero) break;
        final tracks = player.state.tracks.video.map((t) => t.id);
        if (hasDecodableVideoTrack(tracks) &&
            attachment.durationSeconds != null &&
            attachment.durationSeconds! > 0) {
          duration = Duration(
            milliseconds: (attachment.durationSeconds! * 1000).round(),
          );
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      if (duration <= Duration.zero &&
          attachment.durationSeconds != null &&
          attachment.durationSeconds! > 0) {
        duration = Duration(
          milliseconds: (attachment.durationSeconds! * 1000).round(),
        );
      }
      if (duration <= Duration.zero) return null;

      final frames = <Uint8List>[];
      final last = (frameCount - 1).clamp(1, 512);
      for (var i = 0; i < frameCount; i++) {
        if (isCancelled?.call() ?? false) {
          return frames.isEmpty ? null : frames;
        }
        final ms = ((duration.inMilliseconds * i) / last).round().clamp(
          0,
          duration.inMilliseconds,
        );
        await player.seek(Duration(milliseconds: ms));
        // Allow the decoder to settle on the seek target.
        await Future<void>.delayed(const Duration(milliseconds: 60));
        if (isCancelled?.call() ?? false) {
          return frames.isEmpty ? null : frames;
        }
        final shot = await player.screenshot(format: 'image/jpeg');
        if (shot == null || shot.isEmpty) {
          // Keep any frames already captured; partial strips still help scrub.
          break;
        }
        frames.add(shot);
        onPartial?.call(List<Uint8List>.from(frames));
      }
      return frames.isEmpty ? null : frames;
    } on Object {
      return null;
    } finally {
      final active = player;
      if (active != null) {
        try {
          await active.dispose();
        } catch (_) {}
      }
    }
  });
}

/// Prefer a local cached file when the full media is already on disk.
Future<Uri> resolveScrubMediaUri(
  Attachment attachment,
  DiskMediaCache? diskCache,
) async {
  final cached = await diskCache?.getFile(attachment.mediaUrl);
  if (cached != null && await cached.exists()) {
    return Uri.file(cached.path);
  }
  // Also accept absolute local paths (archives / masonry wall).
  if (!kIsWeb &&
      attachment.mediaUrl.isNotEmpty &&
      !attachment.mediaUrl.contains('://')) {
    final file = File(attachment.mediaUrl);
    if (await file.exists()) {
      return Uri.file(file.path);
    }
  }
  final parsed = Uri.parse(attachment.mediaUrl);
  return OrbixaVideoPlayer.resolveSafeUri(parsed);
}
