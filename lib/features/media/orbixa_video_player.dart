import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../../app/orbixa_icons.dart';
import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/errors/orbixa_error.dart';
import '../../core/networking/http_coordinator.dart';
import 'orbixa_cached_image.dart';
import 'video_playback_controller.dart';

/// Linux libmpv decoder. Other platforms keep media_kit's own default.
/// `auto-safe` uses VA-API, NVDEC, or Vulkan on a dedicated GPU and falls
/// back to the CPU when that GPU cannot decode the clip.
String? videoHardwareDecoder({required bool linux, required bool enabled}) {
  if (!linux) return null;
  return enabled ? 'auto-safe' : 'no';
}

/// One queue for the whole app, so only one native player starts or stops at
/// a time.
final videoPlaybackTurnsProvider = Provider<PlaybackTurnQueue>(
  (ref) => PlaybackTurnQueue(),
);

/// A native player together with the widget that shows its picture.
typedef VideoPlayback = ({Player player, Widget picture});

/// Creates the native player for one clip. Tests replace it, because libmpv
/// is not available to them.
final videoPlaybackFactoryProvider =
    Provider<VideoPlayback Function({required bool hardwareDecode})>((ref) {
      return ({required hardwareDecode}) {
        final player = Player(
          configuration: const PlayerConfiguration(bufferSize: 4 * 1024 * 1024),
        );
        final controller = VideoController(
          player,
          configuration: VideoControllerConfiguration(
            enableHardwareAcceleration: hardwareDecode,
            hwdec: videoHardwareDecoder(
              linux: Platform.isLinux,
              enabled: hardwareDecode,
            ),
          ),
        );
        return (
          player: player,
          picture: Video(
            controller: controller,
            controls: NoVideoControls,
            fit: BoxFit.contain,
          ),
        );
      };
    });

/// Cross-platform video player powered by libmpv (`media_kit`).
///
/// It opens MP4, MOV, WebM, MKV, AVI, WMV, MPEG, FLV, and the other containers
/// in [MediaInspector.videoExtensions], then waits until libmpv reports a real
/// video track. A container that demuxes without a decodable picture fails
/// with an explicit codec error instead of a blank frame.
///
/// Only the currently active video allocates a native `libmpv` [Player] and
/// [VideoController] (serialized through [videoPlaybackTurnsProvider] with a short
/// scroll-settle debounce) so rapid concurrent scrolling never exhausts native
/// decoders or GPU textures.
class OrbixaVideoPlayer extends ConsumerStatefulWidget {
  const OrbixaVideoPlayer({
    super.key,
    required this.attachment,
    this.autoPlay = false,
    this.advanceOnComplete = false,
    this.onCompleted,
    this.onDownload,
    this.controlsBottomInset = 0,
    this.controlsVisible,
    this.onSurfaceTap,
  });

  final Attachment attachment;
  final bool autoPlay;

  /// Play this clip once, then call [onCompleted] at the end.
  final bool advanceOnComplete;
  final VoidCallback? onCompleted;
  final VoidCallback? onDownload;

  /// Space kept clear under the playback controls.
  ///
  /// The media viewer paints its filmstrip and file actions over the bottom of
  /// the video. Without this inset those controls cover the timeline, and a
  /// drag there never reaches the seek bar.
  final double controlsBottomInset;

  /// When set, the media viewer owns whether the seek HUD is on screen.
  ///
  /// A standalone player hides its own HUD after a few seconds of playback.
  /// Inside the viewer that hide left the filmstrip covering an empty bottom
  /// edge, so seek, play, mute, and timestamps disappeared while chrome stayed.
  final bool? controlsVisible;

  /// Viewer tap handler. When set, a tap toggles viewer chrome instead of only
  /// the player's own HUD.
  final VoidCallback? onSurfaceTap;

  static const PluginSecurityGuard _guard = PluginSecurityGuard();
  static final Map<String, ({Uri uri, DateTime cachedAt})> _resolvedUriCache =
      <String, ({Uri uri, DateTime cachedAt})>{};
  static const Duration _cacheTtl = Duration(seconds: 60);

  /// Pre-validates and caches the HTTPS URI and DNS resolution (60s TTL)
  /// without blocking playback on an extra network HEAD round-trip.
  static Future<Uri> resolveSafeUri(Uri initial) async {
    if (initial.scheme == 'file') {
      return initial;
    }
    final key = initial.toString();
    final cached = _resolvedUriCache[key];
    if (cached != null &&
        DateTime.now().difference(cached.cachedAt) < _cacheTtl) {
      return cached.uri;
    }

    _guard.validateRemoteUri(initial);
    await _guard.validateResolvedHost(
      initial,
      lookup: OrbixaHttpCoordinator.shared.resolveHost,
    );

    if (_resolvedUriCache.length >= 128) {
      _resolvedUriCache.remove(_resolvedUriCache.keys.first);
    }
    _resolvedUriCache[key] = (uri: initial, cachedAt: DateTime.now());
    return initial;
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

class _VideoCodecException implements Exception {
  const _VideoCodecException(this.message);
  final String message;
}

class _OrbixaVideoPlayerState extends ConsumerState<OrbixaVideoPlayer>
    with WidgetsBindingObserver {
  static const List<double> _speedOptions = <double>[0.5, 1.0, 1.5, 2.0];

  late final VideoPlaybackRegistry _registry = ref.read(
    videoPlaybackRegistryProvider,
  );
  late final PlaybackTurnQueue _turns = ref.read(videoPlaybackTurnsProvider);
  Player? _player;
  Widget? _picture;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<String>? _errorSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  Timer? _initDebounce;
  Timer? _hudTimer;
  int _initEpoch = 0;
  bool _initialized = false;
  bool _isPlaying = false;
  bool _disposed = false;
  bool _manualPlayRequested = false;
  bool _showHud = true;
  bool _isMuted = false;
  bool _isLooping = true;
  bool _isScrubbing = false;
  double _playbackSpeed = 1.0;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration _scrubPosition = Duration.zero;
  String? _error;
  bool _advanceFired = false;

  bool _pausedByRouteOrLifecycle = false;

  bool get _wantsPlayback => widget.autoPlay || _manualPlayRequested;
  bool get _isRouteCurrent => ModalRoute.of(context)?.isCurrent ?? true;
  bool get _shouldPlay => _wantsPlayback && _isRouteCurrent;
  bool get _hudVisible => widget.controlsVisible ?? _showHud;

  @override
  void initState() {
    super.initState();
    _isMuted = ref.read(videoMutedProvider);
    _isLooping = ref.read(videoAutoLoopProvider);
    WidgetsBinding.instance.addObserver(this);
    if (widget.autoPlay) {
      _scheduleInit();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      if (_initialized && _isPlaying) {
        _pausedByRouteOrLifecycle = true;
        unawaited(_player?.pause());
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _teardownPlayer();
    } else if (state == AppLifecycleState.resumed &&
        mounted &&
        !_disposed &&
        _shouldPlay) {
      if (_player == null && _initDebounce == null && _error == null) {
        _scheduleInit();
      } else if (_initialized && _pausedByRouteOrLifecycle) {
        _pausedByRouteOrLifecycle = false;
        unawaited(_player?.play());
      }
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
      _teardownPlayer(saveAsAttachmentId: oldWidget.attachment.attachmentId);
      _error = null;
      _advanceFired = false;
      _manualPlayRequested = false;
      _pausedByRouteOrLifecycle = false;
      _position = Duration.zero;
      _duration = Duration.zero;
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
    if (!_wantsPlayback) {
      _pausedByRouteOrLifecycle = false;
      _teardownPlayer();
      return;
    }
    if (!_isRouteCurrent) {
      if (_initialized && _isPlaying) {
        _pausedByRouteOrLifecycle = true;
        unawaited(_player?.pause());
      }
      return;
    }
    if (_player == null && _initDebounce == null && _error == null) {
      _scheduleInit();
    } else if (_initialized && _pausedByRouteOrLifecycle) {
      _pausedByRouteOrLifecycle = false;
      unawaited(_player?.play());
    }
  }

  void _scheduleInit() {
    _initDebounce?.cancel();
    final epoch = ++_initEpoch;
    _initDebounce = Timer(const Duration(milliseconds: 40), () {
      _initDebounce = null;
      if (!mounted || _disposed || !_shouldPlay || epoch != _initEpoch) return;
      unawaited(_initController(epoch));
    });
  }

  void _resetHudTimer() {
    _hudTimer?.cancel();
    if (widget.controlsVisible != null) return;
    if (!_isPlaying || _isScrubbing) return;
    _hudTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && !_disposed && _isPlaying && !_isScrubbing) {
        setState(() => _showHud = false);
      }
    });
  }

  void _toggleHud() {
    final surfaceTap = widget.onSurfaceTap;
    if (surfaceTap != null) {
      surfaceTap();
      return;
    }
    setState(() => _showHud = !_showHud);
    if (_showHud) {
      _resetHudTimer();
    } else {
      _hudTimer?.cancel();
    }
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

      await _turns.run<void>(() async {
        if (!mounted || _disposed || !_shouldPlay || epoch != _initEpoch) {
          return;
        }
        final playback = ref.read(videoPlaybackFactoryProvider)(
          hardwareDecode: ref.read(videoHardwareDecodeProvider),
        );
        final player = playback.player;

        if (!mounted || _disposed || !_shouldPlay || epoch != _initEpoch) {
          await player.dispose();
          return;
        }

        _player = player;
        _picture = playback.picture;
        _playingSub = player.stream.playing.listen((playing) {
          if (!mounted || _disposed) return;
          if (playing && !_shouldPlay) {
            unawaited(player.pause());
            return;
          }
          if (playing != _isPlaying) {
            setState(() => _isPlaying = playing);
            if (playing) {
              _resetHudTimer();
            } else {
              _hudTimer?.cancel();
              setState(() => _showHud = true);
            }
          }
        });
        _errorSub = player.stream.error.listen((message) {
          if (!mounted || _disposed || message.isEmpty) return;
          _teardownPlayer(preserveError: true);
          setState(() => _error = message);
        });
        _positionSub = player.stream.position.listen((pos) {
          if (!mounted || _disposed || _isScrubbing) return;
          setState(() => _position = pos);
          _notePlaybackEnd(pos);
        });
        _durationSub = player.stream.duration.listen((dur) {
          if (!mounted || _disposed) return;
          setState(() => _duration = dur);
        });

        final saved = registry.getSavedPosition(widget.attachment.attachmentId);
        final shouldAutoPlayImmediately = saved <= Duration.zero;
        await player.setPlaylistMode(
          _isLooping && !widget.advanceOnComplete
              ? PlaylistMode.loop
              : PlaylistMode.single,
        );
        await player.setVolume(_isMuted ? 0.0 : 100.0);
        await player.setRate(_playbackSpeed);
        await player.open(
          Media(safeUri.toString()),
          play: shouldAutoPlayImmediately,
        );
        final codecError = await _waitForDecodableVideo(player);
        if (codecError != null) {
          throw _VideoCodecException(codecError);
        }
        if (!mounted || _disposed || !_shouldPlay || epoch != _initEpoch) {
          await _cancelSubs();
          _player = null;
          _picture = null;
          await _disposePlayerSafely(player);
          return;
        }

        if (!shouldAutoPlayImmediately) {
          await player.seek(saved);
          if (!mounted || _disposed || !_shouldPlay || epoch != _initEpoch) {
            await _cancelSubs();
            _player = null;
            _picture = null;
            await _disposePlayerSafely(player);
            return;
          }
          await player.play();
        }

        _initialized = true;
        if (mounted && !_disposed) {
          final knownDuration = player.state.duration;
          setState(() {
            _isPlaying = true;
            _showHud = true;
            if (_duration <= Duration.zero && knownDuration > Duration.zero) {
              _duration = knownDuration;
            }
          });
          _resetHudTimer();
        }
      });
    } on _VideoCodecException catch (e) {
      _failStart(epoch, e.message);
    } catch (e, st) {
      logOrbixaError('OrbixaVideoPlayer.init', e, st);
      _failStart(epoch, describeOrbixaError(e, resource: 'video').message);
    }
  }

  /// Shows why the start numbered [epoch] failed, unless a newer one replaced
  /// it. The check comes first, because the teardown ends the epoch.
  void _failStart(int epoch, String message) {
    if (epoch != _initEpoch) return;
    _teardownPlayer(preserveError: true);
    if (mounted && !_disposed) setState(() => _error = message);
  }

  /// Resolves when libmpv publishes a real video track, or when it reports
  /// that the file has none.
  Future<String?> _waitForDecodableVideo(Player player) async {
    final ids = player.state.tracks.video.map((track) => track.id);
    if (hasDecodableVideoTrack(ids)) return null;

    final completer = Completer<String?>();
    final errorSub = player.stream.error.listen((message) {
      if (message.isEmpty || completer.isCompleted) return;
      completer.complete(message);
    });
    final trackSub = player.stream.tracks.listen((tracks) {
      if (!hasDecodableVideoTrack(tracks.video.map((track) => track.id))) {
        return;
      }
      if (!completer.isCompleted) completer.complete(null);
    });
    try {
      return await completer.future.timeout(const Duration(seconds: 8));
    } on TimeoutException {
      if (hasDecodableVideoTrack(player.state.tracks.video.map((t) => t.id))) {
        return null;
      }
      if (player.state.duration > Duration.zero) return null;
      final ext = widget.attachment.extension;
      return 'No playable video track in .$ext after the codec probe.';
    } finally {
      await errorSub.cancel();
      await trackSub.cancel();
    }
  }

  Future<void> _disposePlayerSafely(Player player) async {
    try {
      await player.stop();
    } catch (_) {}
    try {
      await player.dispose();
    } catch (_) {}
  }

  Future<void> _cancelSubs() async {
    await _playingSub?.cancel();
    _playingSub = null;
    await _errorSub?.cancel();
    _errorSub = null;
    await _positionSub?.cancel();
    _positionSub = null;
    await _durationSub?.cancel();
    _durationSub = null;
  }

  void _teardownPlayer({
    String? saveAsAttachmentId,
    bool preserveError = false,
  }) {
    _initEpoch++;
    _initDebounce?.cancel();
    _initDebounce = null;
    _hudTimer?.cancel();
    _hudTimer = null;
    unawaited(_cancelSubs());

    final player = _player;
    final wasInitialized = _initialized;
    _player = null;
    _picture = null;
    _initialized = false;
    _isPlaying = false;
    if (!preserveError) {
      _pausedByRouteOrLifecycle = false;
    }

    if (player != null) {
      if (wasInitialized) {
        final pos = player.state.position;
        final atEnd =
            _duration > Duration.zero &&
            pos >= _duration - const Duration(milliseconds: 250);
        _registry.savePosition(
          saveAsAttachmentId ?? widget.attachment.attachmentId,
          atEnd ? Duration.zero : pos,
        );
      }
      unawaited(_turns.run<void>(() => _disposePlayerSafely(player)));
    }
  }

  Duration get _playbackDuration {
    if (_duration > Duration.zero) return _duration;
    final reported = _player?.state.duration ?? Duration.zero;
    return reported > Duration.zero ? reported : Duration.zero;
  }

  String _formatDuration(Duration d) {
    final totalSeconds = d.inSeconds < 0 ? 0 : d.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$mm:$ss';
    }
    return '$mm:$ss';
  }

  void _notePlaybackEnd(Duration pos) {
    if (!widget.advanceOnComplete || _advanceFired || _disposed) return;
    final dur = _playbackDuration;
    if (dur < const Duration(milliseconds: 400)) return;
    if (pos < dur - const Duration(milliseconds: 250)) return;
    _advanceFired = true;
    widget.onCompleted?.call();
  }

  void _triggerManualPlay() {
    _advanceFired = false;
    _teardownPlayer();
    setState(() {
      _error = null;
      _manualPlayRequested = true;
    });
    _scheduleInit();
  }

  void _togglePlayPause() {
    if (!_initialized) {
      if (_error != null || !_shouldPlay) {
        _triggerManualPlay();
      }
      return;
    }
    _player?.playOrPause();
    _resetHudTimer();
  }

  void _toggleMute() {
    final next = !_isMuted;
    setState(() => _isMuted = next);
    ref.read(videoMutedProvider.notifier).state = next;
    unawaited(_player?.setVolume(next ? 0.0 : 100.0));
    _resetHudTimer();
  }

  void _toggleLoop() {
    final next = !_isLooping;
    setState(() => _isLooping = next);
    ref.read(videoAutoLoopProvider.notifier).state = next;
    unawaited(
      _player?.setPlaylistMode(next ? PlaylistMode.loop : PlaylistMode.single),
    );
    _resetHudTimer();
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
    final thumb = widget.attachment.thumbnailUrl;

    final Widget content;
    if (_error != null) {
      content = Stack(
        fit: StackFit.expand,
        children: [
          if (thumb != null && thumb.isNotEmpty)
            OrbixaCachedImage(
              blurInStealth: false,
              url: thumb,
              fit: BoxFit.contain,
              errorWidget: const SizedBox.shrink(),
            ),
          Container(color: Colors.black.withValues(alpha: 0.6)),
          Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      OrbixaIcons.error,
                      size: 52,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      widget.attachment.fullFilename,
                      style: const TextStyle(color: Colors.white),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _error!,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 14),
                    FilledButton.tonalIcon(
                      onPressed: _triggerManualPlay,
                      icon: const Icon(OrbixaIcons.refresh),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    } else if (!_initialized || _picture == null) {
      final isLoading = _shouldPlay;
      content = MouseRegion(
        cursor: isLoading ? SystemMouseCursors.basic : SystemMouseCursors.click,
        child: GestureDetector(
          onTap: isLoading ? null : _triggerManualPlay,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (thumb != null && thumb.isNotEmpty)
                OrbixaCachedImage(
                  blurInStealth: false,
                  url: thumb,
                  fit: BoxFit.contain,
                  errorWidget: const SizedBox.shrink(),
                ),
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isLoading)
                          const SizedBox(
                            width: 48,
                            height: 48,
                            child: CircularProgressIndicator(
                              color: OrbixaTheme.accentBlue,
                            ),
                          )
                        else
                          const Icon(
                            OrbixaIcons.playCircle,
                            size: 68,
                            color: OrbixaTheme.accentBlue,
                          ),
                        const SizedBox(height: 10),
                        Text(
                          widget.attachment.fullFilename,
                          style: const TextStyle(color: Colors.white),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          isLoading ? 'Loading...' : 'Tap to play',
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    } else {
      final duration = _playbackDuration;
      final maxMs = duration.inMilliseconds > 0
          ? duration.inMilliseconds.toDouble()
          : 1.0;
      final currentPos = _isScrubbing ? _scrubPosition : _position;
      final sliderValue = currentPos.inMilliseconds
          .clamp(0, maxMs.round())
          .toDouble();

      content = MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: _toggleHud,
          behavior: HitTestBehavior.opaque,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (thumb != null && thumb.isNotEmpty)
                Positioned.fill(
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                    child: OrbixaCachedImage(
                      blurInStealth: false,
                      url: thumb,
                      fit: BoxFit.cover,
                      errorWidget: const SizedBox.shrink(),
                    ),
                  ),
                ),
              const Positioned.fill(
                child: ColoredBox(color: Color(0x99000000)),
              ),
              _picture!,
              if (!_isPlaying)
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: _togglePlayPause,
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        OrbixaIcons.playFilled,
                        size: 46,
                        color: OrbixaTheme.accentBlue,
                      ),
                    ),
                  ),
                ),
              if (_hudVisible)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: widget.controlsBottomInset,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      // The pinned window is 168×132. Full controls overflow it,
                      // and the screen safe area does not belong inside that window.
                      final compact =
                          constraints.maxWidth < 280 ||
                          constraints.maxHeight < 220;
                      return SafeArea(
                        top: false,
                        bottom: widget.controlsBottomInset <= 0 && !compact,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {},
                          onHorizontalDragStart: (_) {},
                          onHorizontalDragUpdate: (_) {},
                          onHorizontalDragEnd: (_) {},
                          child: Container(
                            padding: EdgeInsets.fromLTRB(
                              compact ? 4 : 12,
                              compact ? 4 : 8,
                              compact ? 4 : 12,
                              compact ? 4 : 8,
                            ),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.8),
                                ],
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    if (!compact)
                                      Text(
                                        _formatDuration(currentPos),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontFeatures: [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    Expanded(
                                      child: Slider(
                                        value: sliderValue,
                                        min: 0,
                                        max: maxMs,
                                        activeColor: OrbixaTheme.accentBlue,
                                        inactiveColor: Colors.white24,
                                        onChangeStart: (v) {
                                          _hudTimer?.cancel();
                                          setState(() {
                                            _isScrubbing = true;
                                            _scrubPosition = Duration(
                                              milliseconds: v.round(),
                                            );
                                          });
                                        },
                                        onChanged: (v) {
                                          setState(() {
                                            _scrubPosition = Duration(
                                              milliseconds: v.round(),
                                            );
                                          });
                                        },
                                        onChangeEnd: (v) {
                                          final target = Duration(
                                            milliseconds: v.round(),
                                          );
                                          setState(() {
                                            _isScrubbing = false;
                                            _position = target;
                                          });
                                          unawaited(_player?.seek(target));
                                          _resetHudTimer();
                                        },
                                      ),
                                    ),
                                    if (!compact)
                                      Text(
                                        _formatDuration(duration),
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 12,
                                          fontFeatures: [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                                Row(
                                  children: [
                                    IconButton(
                                      visualDensity: compact
                                          ? VisualDensity.compact
                                          : null,
                                      padding: compact ? EdgeInsets.zero : null,
                                      constraints: compact
                                          ? const BoxConstraints(
                                              minWidth: 36,
                                              minHeight: 36,
                                            )
                                          : null,
                                      icon: Icon(
                                        _isPlaying
                                            ? OrbixaIcons.pause
                                            : OrbixaIcons.play,
                                        color: Colors.white,
                                      ),
                                      tooltip: _isPlaying ? 'Pause' : 'Play',
                                      onPressed: _togglePlayPause,
                                    ),
                                    IconButton(
                                      visualDensity: compact
                                          ? VisualDensity.compact
                                          : null,
                                      padding: compact ? EdgeInsets.zero : null,
                                      constraints: compact
                                          ? const BoxConstraints(
                                              minWidth: 36,
                                              minHeight: 36,
                                            )
                                          : null,
                                      icon: Icon(
                                        _isMuted
                                            ? OrbixaIcons.volumeOff
                                            : OrbixaIcons.volumeUp,
                                        color: Colors.white,
                                      ),
                                      tooltip: _isMuted ? 'Unmute' : 'Mute',
                                      onPressed: _toggleMute,
                                    ),
                                    if (!compact) ...[
                                      IconButton(
                                        icon: Icon(
                                          OrbixaIcons.repeat,
                                          color: _isLooping
                                              ? OrbixaTheme.accentBlue
                                              : Colors.white70,
                                        ),
                                        tooltip: _isLooping
                                            ? 'Loop On'
                                            : 'Loop Off',
                                        onPressed: _toggleLoop,
                                      ),
                                      if (widget.onDownload != null)
                                        IconButton(
                                          icon: const Icon(
                                            OrbixaIcons.download,
                                            color: Colors.white,
                                          ),
                                          tooltip: 'Download',
                                          onPressed: widget.onDownload,
                                        ),
                                    ],
                                    const Spacer(),
                                    if (!compact)
                                      MouseRegion(
                                        cursor: SystemMouseCursors.click,
                                        child: PopupMenuButton<double>(
                                          initialValue: _playbackSpeed,
                                          tooltip: 'Playback Speed',
                                          onSelected: (rate) {
                                            setState(
                                              () => _playbackSpeed = rate,
                                            );
                                            unawaited(_player?.setRate(rate));
                                            _resetHudTimer();
                                          },
                                          itemBuilder: (_) => _speedOptions
                                              .map(
                                                (s) => PopupMenuItem<double>(
                                                  value: s,
                                                  child: Text('${s}x'),
                                                ),
                                              )
                                              .toList(),
                                          child: ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              minWidth: 48,
                                              minHeight: 44,
                                            ),
                                            child: Center(
                                              widthFactor: 1.0,
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 4,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: Colors.white12,
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                ),
                                                child: Text(
                                                  '${_playbackSpeed}x',
                                                  style: const TextStyle(
                                                    color:
                                                        OrbixaTheme.accentBlue,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.space): _togglePlayPause,
        const SingleActivator(LogicalKeyboardKey.keyM): _toggleMute,
        const SingleActivator(LogicalKeyboardKey.keyL): _toggleLoop,
      },
      child: Focus(autofocus: widget.autoPlay, child: content),
    );
  }
}
