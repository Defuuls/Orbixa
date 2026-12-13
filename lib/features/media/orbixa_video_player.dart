import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../../app/providers.dart';
import '../../app/theme.dart';

/// Cross-platform video player powered by libmpv (`media_kit`), supporting
/// WebM (VP8/VP9/AV1), MP4, MKV, and HLS on both iOS and Android.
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

  Player? _player;
  VideoController? _videoController;
  StreamSubscription<bool>? _playingSub;
  bool _initialized = false;
  bool _isPlaying = false;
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
      final player = Player();
      final controller = VideoController(player);
      _player = player;
      _videoController = controller;

      _playingSub = player.stream.playing.listen((playing) {
        if (mounted && playing != _isPlaying) {
          setState(() => _isPlaying = playing);
        }
      });

      await player.setPlaylistMode(PlaylistMode.single);
      await player.open(Media(safeUri.toString()), play: widget.autoPlay);

      final saved = registry.getSavedPosition(widget.attachment.attachmentId);
      if (saved > Duration.zero) {
        await player.seek(saved);
      }

      if (mounted) {
        setState(() {
          _initialized = true;
          _isPlaying = widget.autoPlay;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    }
  }

  @override
  void dispose() {
    _playingSub?.cancel();
    final player = _player;
    if (player != null) {
      if (_initialized) {
        ref
            .read(videoPlaybackRegistryProvider)
            .savePosition(
              widget.attachment.attachmentId,
              player.state.position,
            );
      }
      unawaited(player.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final registry = ref.watch(videoPlaybackRegistryProvider);
    if (_error != null || !_initialized || _videoController == null) {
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

    return GestureDetector(
      onTap: () => _player?.playOrPause(),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Video(controller: _videoController!, controls: NoVideoControls),
          if (!_isPlaying)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.play_arrow_rounded,
                size: 46,
                color: OrbixaTheme.celestialGold,
              ),
            ),
        ],
      ),
    );
  }
}
