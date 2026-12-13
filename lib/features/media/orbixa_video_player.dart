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

  static const PluginSecurityGuard _guard = PluginSecurityGuard();
  static const int _maxRedirects = 5;
  static final Dio _sharedDio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 4),
      receiveTimeout: const Duration(seconds: 4),
    ),
  );
  static final Map<String, Uri> _resolvedUriCache = <String, Uri>{};

  /// Pre-validates and caches the final redirect-free HTTPS URI so playback
  /// can start immediately when the user swipes to this video.
  static Future<Uri> resolveSafeUri(Uri initial) async {
    final key = initial.toString();
    final cached = _resolvedUriCache[key];
    if (cached != null) return cached;

    var current = initial;
    for (var hop = 0; hop <= _maxRedirects; hop++) {
      _guard.validateRemoteUri(current);
      await _guard.validateResolvedHost(current);
      final head = await _sharedDio.head<dynamic>(
        current.toString(),
        options: Options(
          followRedirects: false,
          validateStatus: (s) => s != null && s < 500,
        ),
      );
      final status = head.statusCode ?? 0;
      if (status >= 300 && status < 400) {
        final location = head.headers.value('location');
        if (location == null || location.isEmpty) break;
        if (hop == _maxRedirects) {
          throw const PluginSecurityException('Too many redirects.');
        }
        current = current.resolve(location);
        continue;
      }
      break;
    }

    if (_resolvedUriCache.length >= 128) {
      _resolvedUriCache.remove(_resolvedUriCache.keys.first);
    }
    _resolvedUriCache[key] = current;
    return current;
  }

  /// Fire-and-forget pre-validation for upcoming videos in a feed.
  static void prewarm(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    unawaited(resolveSafeUri(uri).catchError((_) => uri));
  }

  @override
  ConsumerState<OrbixaVideoPlayer> createState() => _OrbixaVideoPlayerState();
}

class _OrbixaVideoPlayerState extends ConsumerState<OrbixaVideoPlayer> {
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

  @override
  void didUpdateWidget(covariant OrbixaVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.attachment.mediaUrl != widget.attachment.mediaUrl) {
      _disposePlayer();
      _initialized = false;
      _isPlaying = false;
      _error = null;
      _initController();
      return;
    }
    if (oldWidget.autoPlay != widget.autoPlay && _initialized) {
      if (widget.autoPlay) {
        unawaited(_player?.play());
      } else {
        unawaited(_player?.pause());
      }
    }
  }

  Future<void> _initController() async {
    final registry = ref.read(videoPlaybackRegistryProvider);
    final uri = Uri.tryParse(widget.attachment.mediaUrl);
    if (uri == null) {
      setState(() => _error = 'Invalid video URL');
      return;
    }

    try {
      final safeUri = await OrbixaVideoPlayer.resolveSafeUri(uri);
      if (!mounted) return;

      final player = Player(
        configuration: const PlayerConfiguration(bufferSize: 8 * 1024 * 1024),
      );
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

  void _disposePlayer() {
    _playingSub?.cancel();
    _playingSub = null;
    final player = _player;
    _player = null;
    _videoController = null;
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
  }

  @override
  void dispose() {
    _disposePlayer();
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
