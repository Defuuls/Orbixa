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
import 'orbixa_cached_image.dart';
import 'video_playback_controller.dart';

/// Cross-platform video player powered by libmpv (`media_kit`), supporting
/// WebM (VP8/VP9/AV1), MP4, MKV, and HLS on both iOS and Android.
///
/// Only the currently active video allocates a native `libmpv` [Player] and
/// [VideoController] (serialized through [_nativeLifecycleQueue] with a short
/// scroll-settle debounce) so rapid concurrent scrolling never exhausts native
/// decoders or GPU textures.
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
      headers: const {
        'User-Agent': 'Orbixa/4.0 (Read-Only Imageboard Browser)',
      },
    ),
  );
  static final Map<String, ({Uri uri, DateTime cachedAt})> _resolvedUriCache =
      <String, ({Uri uri, DateTime cachedAt})>{};
  static const Duration _cacheTtl = Duration(seconds: 60);
  static Future<void> _nativeLifecycleQueue = Future<void>.value();

  static Future<T> _runSerialized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _nativeLifecycleQueue = _nativeLifecycleQueue.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// Pre-validates and caches the final redirect-free HTTPS URI (with a short
  /// 60s TTL) so playback can start immediately when the user stops on this video.
  static Future<Uri> resolveSafeUri(Uri initial) async {
    final key = initial.toString();
    final cached = _resolvedUriCache[key];
    if (cached != null &&
        DateTime.now().difference(cached.cachedAt) < _cacheTtl) {
      return cached.uri;
    }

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
    _resolvedUriCache[key] = (uri: current, cachedAt: DateTime.now());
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

class _OrbixaVideoPlayerState extends ConsumerState<OrbixaVideoPlayer>
    with WidgetsBindingObserver {
  late final VideoPlaybackRegistry _registry = ref.read(
    videoPlaybackRegistryProvider,
  );
  Player? _player;
  VideoController? _videoController;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<String>? _errorSub;
  Timer? _initDebounce;
  int _initEpoch = 0;
  bool _initialized = false;
  bool _isPlaying = false;
  bool _disposed = false;
  String? _error;

  bool get _shouldPlay =>
      widget.autoPlay && (ModalRoute.of(context)?.isCurrent ?? true);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.autoPlay) {
      _scheduleInit();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _teardownPlayer();
    } else if (mounted && !_disposed && _shouldPlay && _player == null) {
      _scheduleInit();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncActiveState();
  }

  @override
  void didUpdateWidget(covariant OrbixaVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.attachment.mediaUrl != widget.attachment.mediaUrl) {
      _teardownPlayer();
      _error = null;
      if (_shouldPlay) {
        _scheduleInit();
      }
      return;
    }
    if (oldWidget.autoPlay != widget.autoPlay) {
      _syncActiveState();
    }
  }

  void _syncActiveState() {
    if (!mounted || _disposed) return;
    if (_shouldPlay) {
      if (_player == null && _initDebounce == null) {
        _scheduleInit();
      } else if (_initialized) {
        unawaited(_player?.play());
      }
    } else {
      _teardownPlayer();
    }
  }

  void _scheduleInit() {
    _initDebounce?.cancel();
    final epoch = ++_initEpoch;
    _initDebounce = Timer(const Duration(milliseconds: 120), () {
      _initDebounce = null;
      if (!mounted || _disposed || !_shouldPlay || epoch != _initEpoch) return;
      unawaited(_initController(epoch));
    });
  }

  Future<void> _initController(int epoch) async {
    final registry = _registry;
    if (!registry.isFormatSupported(widget.attachment)) {
      if (mounted) {
        setState(
          () => _error = 'Unsupported format: .${widget.attachment.extension}',
        );
      }
      return;
    }
    final uri = Uri.tryParse(widget.attachment.mediaUrl);
    if (uri == null) {
      if (mounted) setState(() => _error = 'Invalid video URL');
      return;
    }

    try {
      final safeUri = await OrbixaVideoPlayer.resolveSafeUri(uri);
      if (!mounted || _disposed || !_shouldPlay || epoch != _initEpoch) return;

      await OrbixaVideoPlayer._runSerialized<void>(() async {
        if (!mounted || _disposed || !_shouldPlay || epoch != _initEpoch) {
          return;
        }
        final player = Player(
          configuration: const PlayerConfiguration(bufferSize: 4 * 1024 * 1024),
        );
        final controller = VideoController(player);

        if (!mounted || _disposed || !_shouldPlay || epoch != _initEpoch) {
          await player.dispose();
          return;
        }

        _player = player;
        _videoController = controller;
        _playingSub = player.stream.playing.listen((playing) {
          if (!mounted || _disposed) return;
          if (playing && !_shouldPlay) {
            unawaited(player.pause());
            return;
          }
          if (playing != _isPlaying) {
            setState(() => _isPlaying = playing);
          }
        });
        _errorSub = player.stream.error.listen((message) {
          if (!mounted || _disposed || message.isEmpty) return;
          setState(() => _error = message);
        });

        await player.setPlaylistMode(PlaylistMode.single);
        await player.open(Media(safeUri.toString()), play: false);
        if (!mounted || _disposed || !_shouldPlay || epoch != _initEpoch) {
          _playingSub?.cancel();
          _playingSub = null;
          _player = null;
          _videoController = null;
          await player.stop();
          await player.dispose();
          return;
        }

        final saved = registry.getSavedPosition(widget.attachment.attachmentId);
        if (saved > Duration.zero) {
          await player.seek(saved);
        }
        if (!mounted || _disposed || !_shouldPlay || epoch != _initEpoch) {
          _playingSub?.cancel();
          _playingSub = null;
          _player = null;
          _videoController = null;
          await player.stop();
          await player.dispose();
          return;
        }

        _initialized = true;
        await player.play();
        if (mounted && !_disposed) {
          setState(() => _isPlaying = true);
        }
      });
    } catch (e) {
      if (mounted && !_disposed && epoch == _initEpoch) {
        setState(() => _error = e.toString());
      }
    }
  }

  void _teardownPlayer() {
    _initEpoch++;
    _initDebounce?.cancel();
    _initDebounce = null;
    _playingSub?.cancel();
    _playingSub = null;
    _errorSub?.cancel();
    _errorSub = null;

    final player = _player;
    final wasInitialized = _initialized;
    _player = null;
    _videoController = null;
    _initialized = false;
    _isPlaying = false;

    if (player != null) {
      if (wasInitialized) {
        _registry.savePosition(
          widget.attachment.attachmentId,
          player.state.position,
        );
      }
      unawaited(
        OrbixaVideoPlayer._runSerialized<void>(() async {
          await player.stop();
          await player.dispose();
        }),
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _teardownPlayer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final registry = ref.watch(videoPlaybackRegistryProvider);
    if (_error != null || !_initialized || _videoController == null) {
      final thumb = widget.attachment.thumbnailUrl;
      return Stack(
        fit: StackFit.expand,
        children: [
          if (thumb != null && thumb.isNotEmpty)
            OrbixaCachedImage(
              url: thumb,
              fit: BoxFit.contain,
              errorWidget: const SizedBox.shrink(),
            ),
          Center(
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
          ),
        ],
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
