import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:video_player/video_player.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';

/// Native-backed video player (Media3/ExoPlayer on Android, AVPlayer on iOS)
/// with playback controls and position restoration.
class OrbixaVideoPlayer extends ConsumerStatefulWidget {
  const OrbixaVideoPlayer({
    super.key,
    required this.attachment,
    this.autoPlay = false,
  });

  final Attachment attachment;
  final bool autoPlay;

  @override
  ConsumerState<OrbixaVideoPlayer> createState() => _OrbixaVideoPlayerState();
}

class _OrbixaVideoPlayerState extends ConsumerState<OrbixaVideoPlayer> {
  static const PluginSecurityGuard _guard = PluginSecurityGuard();
  static const int _maxRedirects = 5;
  VideoPlayerController? _controller;
  bool _initialized = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initController();
  }

  Future<Uri> _resolveSafeRedirectTarget(Uri initial) async {
    final dio = Dio();
    var current = initial;
    for (var hop = 0; hop <= _maxRedirects; hop++) {
      _guard.validateRemoteUri(current);
      await _guard.validateResolvedHost(current);
      final head = await dio.head<dynamic>(
        current.toString(),
        options: Options(
          followRedirects: false,
          validateStatus: (s) => s != null && s < 500,
        ),
      );
      final status = head.statusCode ?? 0;
      if (status >= 300 && status < 400) {
        final location = head.headers.value('location');
        if (location == null || location.isEmpty) return current;
        if (hop == _maxRedirects) {
          throw const PluginSecurityException('Too many redirects.');
        }
        current = current.resolve(location);
        continue;
      }
      return current;
    }
    return current;
  }

  Future<void> _initController() async {
    final registry = ref.read(videoPlaybackRegistryProvider);
    final uri = Uri.tryParse(widget.attachment.mediaUrl);
    if (uri == null) {
      setState(() => _error = 'Invalid video URL');
      return;
    }

    try {
      final safeUri = await _resolveSafeRedirectTarget(uri);
      final ctrl = VideoPlayerController.networkUrl(safeUri);
      _controller = ctrl;
      await ctrl.initialize();
      final saved = registry.getSavedPosition(widget.attachment.attachmentId);
      if (saved > Duration.zero && saved < ctrl.value.duration) {
        await ctrl.seekTo(saved);
      }
      await ctrl.setLooping(true);
      if (widget.autoPlay) {
        await ctrl.play();
      }
      if (mounted) {
        setState(() => _initialized = true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    }
  }

  @override
  void dispose() {
    final ctrl = _controller;
    if (ctrl != null) {
      if (_initialized) {
        ref
            .read(videoPlaybackRegistryProvider)
            .savePosition(widget.attachment.attachmentId, ctrl.value.position);
      }
      ctrl.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final registry = ref.watch(videoPlaybackRegistryProvider);
    if (_error != null || !_initialized || _controller == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.play_circle_outline,
              size: 68,
              color: OrbixaTheme.celestialGold,
            ),
            const SizedBox(height: 10),
            Text(
              widget.attachment.fullFilename,
              style: const TextStyle(color: Colors.white),
            ),
            const SizedBox(height: 4),
            Text(
              _error != null
                  ? '${registry.nativeBackendName} (preview unavailable)'
                  : 'Loading ${registry.nativeBackendName}...',
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ],
        ),
      );
    }

    final ctrl = _controller!;
    return GestureDetector(
      onTap: () {
        setState(() {
          ctrl.value.isPlaying ? ctrl.pause() : ctrl.play();
        });
      },
      child: Stack(
        alignment: Alignment.center,
        children: [
          AspectRatio(
            aspectRatio: ctrl.value.aspectRatio > 0
                ? ctrl.value.aspectRatio
                : 16 / 9,
            child: VideoPlayer(ctrl),
          ),
          if (!ctrl.value.isPlaying)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.play_arrow_rounded,
                size: 48,
                color: OrbixaTheme.celestialGold,
              ),
            ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 12,
            child: VideoProgressIndicator(
              ctrl,
              allowScrubbing: true,
              colors: const VideoProgressColors(
                playedColor: OrbixaTheme.celestialGold,
                bufferedColor: Colors.white30,
                backgroundColor: Colors.white12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
