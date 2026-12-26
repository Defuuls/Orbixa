import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/format.dart';
import '../../app/orbixa_icons.dart';
import '../../app/post_actions.dart';
import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../app/widgets/orbixa_status_view.dart';
import '../../core/networking/app_http_client.dart';
import '../../platform/platform_bridge.dart';
import '../../services/perceptual_hash_service.dart';
import 'media_diff_viewer_screen.dart';
import 'orbixa_cached_image.dart';
import 'orbixa_local_image.dart';
import 'orbixa_video_player.dart';

/// Index of the next video after [current], skipping still images.
int? nextVideoIndex(List<Attachment> items, int current) {
  for (var i = current + 1; i < items.length; i++) {
    if (items[i].mediaKind == MediaKind.video) return i;
  }
  return null;
}

/// Index of the previous video before [current], skipping still images.
int? previousVideoIndex(List<Attachment> items, int current) {
  for (var i = current - 1; i >= 0; i--) {
    if (items[i].mediaKind == MediaKind.video) return i;
  }
  return null;
}

/// Fullscreen media viewer with pinch-to-zoom, swipe navigation, disk cache, and native video playback.
class MediaViewerScreen extends ConsumerStatefulWidget {
  const MediaViewerScreen({
    super.key,
    required this.attachments,
    this.initialIndex = 0,
    this.onAttachmentChanged,
  });

  final List<Attachment> attachments;
  final int initialIndex;
  final ValueChanged<Attachment>? onAttachmentChanged;

  @override
  ConsumerState<MediaViewerScreen> createState() => _MediaViewerScreenState();
}

class _MediaViewerScreenState extends ConsumerState<MediaViewerScreen> {
  static const int _maxPrefetchBytes = 50 * 1024 * 1024;
  static const MediaInspector _media = MediaInspector();
  static final AppPluginHttpClient _prefetchClient = AppPluginHttpClient(
    maxResponseBytes: _maxPrefetchBytes,
  );

  late final PageController _pageController;
  late final TransformationController _transformationController;
  late List<Attachment> _attachments = widget.attachments;
  late int _currentIndex;
  bool _showChrome = true;
  bool _showGridOverview = false;
  final GlobalKey _bottomChromeKey = GlobalKey();
  double _bottomChromeHeight = 0;
  bool _isZoomed = false;
  double _dismissDragDy = 0;
  bool _isDraggingDismiss = false;
  TapDownDetails? _doubleTapDetails;
  final Set<String> _prefetchingUrls = <String>{};

  /// Attachment ids the user explicitly upgraded past cellular thumb-only.
  final Set<String> _forceFullMediaIds = <String>{};
  List<Color> _paletteColors = const <Color>[];
  int _ambientEpoch = 0;

  @override
  void initState() {
    super.initState();
    _currentIndex = _attachments.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, _attachments.length - 1);
    _pageController = PageController(initialPage: _currentIndex);
    _transformationController = TransformationController();
    _transformationController.addListener(_onTransformChanged);
  }

  void _onTransformChanged() {
    final scale = _transformationController.value.getMaxScaleOnAxis();
    final zoomed = scale > 1.05;
    if (zoomed != _isZoomed && mounted) {
      setState(() => _isZoomed = zoomed);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_attachments.isNotEmpty) {
      _preloadAdjacent(_currentIndex);
      unawaited(_extractAmbientColors(_attachments[_currentIndex]));
    }
  }

  Future<void> _extractAmbientColors(Attachment att) async {
    final epoch = ++_ambientEpoch;
    if (att.mediaKind == MediaKind.video) {
      if (mounted && epoch == _ambientEpoch) {
        setState(() {
          _paletteColors = const <Color>[];
        });
      }
      return;
    }

    try {
      Uint8List? bytes;
      final uri = Uri.tryParse(att.mediaUrl);
      if (uri != null && uri.scheme == 'file') {
        final file = File.fromUri(uri);
        if (file.existsSync()) {
          bytes = await file.readAsBytes();
        }
      } else {
        final cached = await ref
            .read(diskMediaCacheProvider)
            .getFile(att.mediaUrl);
        if (cached != null && cached.existsSync()) {
          bytes = await cached.readAsBytes();
        }
      }
      if (bytes == null ||
          bytes.isEmpty ||
          !mounted ||
          epoch != _ambientEpoch) {
        return;
      }

      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 32,
        targetHeight: 32,
      );
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      frame.image.dispose();
      codec.dispose();
      if (data == null || !mounted || epoch != _ambientEpoch) return;

      final pixels = data.buffer.asUint8List();
      final buckets = <int, int>{};
      var count = 0;
      for (var i = 0; i + 3 < pixels.length; i += 4) {
        final a = pixels[i + 3];
        if (a < 128) continue;
        final r = pixels[i];
        final g = pixels[i + 1];
        final b = pixels[i + 2];
        count += 1;
        final qr = (r ~/ 32) * 32;
        final qg = (g ~/ 32) * 32;
        final qb = (b ~/ 32) * 32;
        final key = (0xFF << 24) | (qr << 16) | (qg << 8) | qb;
        buckets[key] = (buckets[key] ?? 0) + 1;
      }
      if (count == 0) return;
      final sorted = buckets.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final swatches = sorted.take(5).map((e) => Color(e.key)).toList();
      if (!mounted || epoch != _ambientEpoch) return;
      setState(() {
        _paletteColors = swatches;
      });
    } catch (_) {
      // Non-critical visual enhancement; ignore decode failures.
    }
  }

  void _preloadAdjacent(int index) {
    for (final offset in [-2, -1, 1, 2]) {
      final target = index + offset;
      if (target >= 0 && target < _attachments.length) {
        final att = _attachments[target];
        if (att.mediaKind == MediaKind.video) {
          OrbixaVideoPlayer.prewarm(att.mediaUrl);
        } else if (att.mediaKind == MediaKind.image) {
          unawaited(_prefetchImage(att.mediaUrl));
        }
      }
    }
  }

  Future<void> _prefetchImage(String url) async {
    if (!mounted || _prefetchingUrls.contains(url)) return;
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme == 'file') return;
    _prefetchingUrls.add(url);
    try {
      final cache = ref.read(diskMediaCacheProvider);
      if (await cache.getFile(url) != null) return;
      final resp = await _prefetchClient.getBytes(uri);
      if (resp.statusCode < 200 || resp.statusCode >= 300) return;
      if (resp.bytes.isEmpty ||
          _media.isDangerousExecutableOrScript(resp.bytes)) {
        return;
      }
      await cache.putBytes(url, resp.bytes);
    } catch (_) {
      // Swallow prefetch errors silently so UI is never disrupted.
    } finally {
      _prefetchingUrls.remove(url);
    }
  }

  void _handleDoubleTap() {
    final scale = _transformationController.value.getMaxScaleOnAxis();
    if (scale > 1.05) {
      _transformationController.value = Matrix4.identity();
      return;
    }
    const targetScale = 2.5;
    final position = _doubleTapDetails?.localPosition ?? Offset.zero;
    final matrix = Matrix4.identity()
      ..translateByDouble(
        -position.dx * (targetScale - 1),
        -position.dy * (targetScale - 1),
        0,
        1,
      )
      ..scaleByDouble(targetScale, targetScale, 1, 1);
    _transformationController.value = matrix;
  }

  void _advanceToNextVideo() {
    final next = nextVideoIndex(_attachments, _currentIndex);
    if (next == null || !_pageController.hasClients) return;
    unawaited(
      _pageController.animateToPage(
        next,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  bool get _pagingVideos =>
      _attachments[_currentIndex].mediaKind == MediaKind.video &&
      _attachments.where((att) => att.mediaKind == MediaKind.video).length > 1;

  void _pageVideo(int direction) {
    final target = direction > 0
        ? nextVideoIndex(_attachments, _currentIndex)
        : previousVideoIndex(_attachments, _currentIndex);
    if (target == null) return;
    _jumpToMedia(target);
  }

  void _jumpToMedia(int index) {
    final target = index.clamp(0, _attachments.length - 1);
    _transformationController.value = Matrix4.identity();
    setState(() {
      _currentIndex = target;
      _isZoomed = false;
      _showGridOverview = false;
    });
    _showPage(target);
    _preloadAdjacent(target);
    widget.onAttachmentChanged?.call(_attachments[target]);
  }

  /// Moves the lightbox to [target].
  ///
  /// Grid overview replaces the [PageView], so the page controller has no
  /// clients until the next frame. Jumping immediately would leave the previous
  /// page on screen while the filename and filmstrip already name the new item.
  void _showPage(int target) {
    if (_pageController.hasClients) {
      _pageController.jumpToPage(target);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pageController.hasClients) return;
      _pageController.jumpToPage(target);
    });
  }

  /// True when Thumbnails-Only on Cellular is serving the board thumb instead
  /// of the full file for [att], and the user has not upgraded this item.
  bool _servingCellularThumb(Attachment att) {
    if (att.mediaKind == MediaKind.video) return false;
    if (!ref.watch(thumbnailsOnlyOnCellularProvider)) return false;
    final thumb = att.thumbnailUrl;
    if (thumb == null || thumb.isEmpty) return false;
    if (_forceFullMediaIds.contains(att.attachmentId)) return false;
    return true;
  }

  String _viewerImageUrl(Attachment att) {
    if (_servingCellularThumb(att)) return att.thumbnailUrl!;
    return att.mediaUrl;
  }

  /// Disk-cached board thumb to paint while the original is still fetching.
  String? _viewerPlaceholderUrl(Attachment att) {
    if (_servingCellularThumb(att)) return null;
    final thumb = att.thumbnailUrl;
    if (thumb == null || thumb.isEmpty || thumb == att.mediaUrl) return null;
    return thumb;
  }

  void _loadFullForCurrent(Attachment att) {
    setState(() => _forceFullMediaIds.add(att.attachmentId));
  }

  @override
  void dispose() {
    _transformationController.removeListener(_onTransformChanged);
    _transformationController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _downloadCurrent(Attachment current) async {
    final parsed = Uri.tryParse(current.mediaUrl);
    if (parsed != null && parsed.scheme == 'file') {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('File is already saved locally')),
        );
      }
      return;
    }
    final svc = ref.read(downloadServiceProvider);
    final item = svc.enqueue(current);
    ref.read(downloadsListProvider.notifier).state = svc.getQueue();
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Queued ${item.filename}')));
    }
    await svc.processDownload(item);
    if (!mounted) return;
    ref.read(downloadsListProvider.notifier).state = svc.getQueue();
    ref.read(mediaFilesProvider.notifier).state = ref
        .read(databaseProvider)
        .getMediaFiles();
  }

  Future<({String path, String filename})?> _ensureLocalCopy(
    Attachment current,
  ) async {
    final parsed = Uri.tryParse(current.mediaUrl);
    if (parsed != null && parsed.scheme == 'file') {
      return (path: File.fromUri(parsed).path, filename: current.filename);
    }
    final svc = ref.read(downloadServiceProvider);
    final item = svc.enqueue(current);
    ref.read(downloadsListProvider.notifier).state = svc.getQueue();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saving ${item.filename} in the app...')),
      );
    }
    final result = await svc.processDownload(item);
    if (!mounted) return null;
    ref.read(downloadsListProvider.notifier).state = svc.getQueue();
    ref.read(mediaFilesProvider.notifier).state = ref
        .read(databaseProvider)
        .getMediaFiles();
    if (result.status != DownloadStatus.completed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not keep ${item.filename}: ${result.errorMessage ?? result.status.name}',
          ),
        ),
      );
      return null;
    }
    return (path: result.destinationPath, filename: item.filename);
  }

  Future<void> _saveCurrentToFolder(Attachment current) async {
    final local = await _ensureLocalCopy(current);
    if (!mounted || local == null) return;
    final result = await ref
        .read(downloadLocationProvider.notifier)
        .copyToDeviceFolder(
          localPath: local.path,
          filename: local.filename,
          mimeType: current.mimeType,
        );
    if (!mounted) return;
    final message = switch (result) {
      DeviceFolderCopy.saved =>
        'Saved a copy of ${local.filename} to the device folder.',
      DeviceFolderCopy.cancelled =>
        'No folder selected. The file stays in the app.',
      DeviceFolderCopy.failed => 'Could not save a copy of ${local.filename}.',
    };
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _exportCurrentToGallery(Attachment current) async {
    final local = await _ensureLocalCopy(current);
    if (!mounted || local == null) return;
    final exportPath = local.path;
    final displayFilename = local.filename;

    final ok = await const PlatformBridge().exportToGallery(
      exportPath,
      current.mimeType,
    );
    if (!mounted) return;
    if (ok) {
      ref.read(databaseProvider).markMediaFileExportedByPath(exportPath);
      ref.read(mediaFilesProvider.notifier).state = ref
          .read(databaseProvider)
          .getMediaFiles();
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Exported $displayFilename to device gallery'
              : 'Gallery export unavailable on this platform',
        ),
      ),
    );
  }

  Widget _buildOverflowMenu(BuildContext context, Attachment current) {
    final pinned = ref.watch(pinnedMediaProvider);
    final isPinned = pinned?.scopedId == current.scopedId;
    final many = _attachments.length > 1;
    final actions = <(String, IconData, String, VoidCallback?)>[
      if (many)
        (
          'grid',
          _showGridOverview ? OrbixaIcons.carousel : OrbixaIcons.grid,
          _showGridOverview ? 'Lightbox View' : 'Grid Overview',
          () => setState(() => _showGridOverview = !_showGridOverview),
        ),
      (
        'pin',
        isPinned ? OrbixaIcons.pinFilled : OrbixaIcons.pin,
        isPinned ? 'Unpin Reference Media' : 'Pin Reference Media',
        () {
          ref.read(pinnedMediaProvider.notifier).state = isPinned
              ? null
              : current;
        },
      ),
      if (_attachments.length >= 2)
        (
          'compare',
          OrbixaIcons.compare,
          'Compare Diff',
          () {
            final nextIdx = (_currentIndex + 1) % _attachments.length;
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => MediaDiffViewerScreen(
                  left: current,
                  right: _attachments[nextIdx],
                ),
              ),
            );
          },
        ),
      (
        'info',
        OrbixaIcons.info,
        'Media Metadata',
        () => _showMetadata(context, current),
      ),
      (
        'save-folder',
        OrbixaIcons.folderCopy,
        'Save to Folder',
        () => _saveCurrentToFolder(current),
      ),
      (
        'export',
        OrbixaIcons.gallery,
        'Export to Gallery',
        () => _exportCurrentToGallery(current),
      ),
    ];

    return _FloatingCircleButton(
      child: PopupMenuButton<String>(
        tooltip: 'More media actions',
        icon: const Icon(OrbixaIcons.more, color: Colors.white),
        onSelected: (id) {
          for (final action in actions) {
            if (action.$1 == id) action.$4?.call();
          }
        },
        itemBuilder: (context) => [
          for (final action in actions)
            PopupMenuItem<String>(
              value: action.$1,
              enabled: action.$4 != null,
              child: Row(
                children: [
                  Icon(action.$2, size: 18),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      action.$3,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  void _syncBottomChromeHeight() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final chromeVisible = _showChrome && !_showGridOverview;
      final box =
          _bottomChromeKey.currentContext?.findRenderObject() as RenderBox?;
      final height = chromeVisible && box != null && box.hasSize
          ? box.size.height
          : 0.0;
      if ((height - _bottomChromeHeight).abs() < 0.5) return;
      setState(() => _bottomChromeHeight = height);
    });
  }

  /// Height reserved under the video seek HUD while viewer chrome is visible.
  ///
  /// The first frame uses an estimate so the timeline is already above the
  /// filmstrip before the chrome box has been measured.
  double _videoControlsBottomInset(BuildContext context) {
    if (!_showChrome || _showGridOverview) return 0;
    if (_bottomChromeHeight > 0.5) return _bottomChromeHeight;
    return _estimatedBottomChromeHeight(context);
  }

  double _estimatedBottomChromeHeight(BuildContext context) {
    final pad = OrbixaTheme.usesIpadChrome(context);
    final filmstrip = _attachments.length > 1 ? (pad ? 56.0 : 48.0) + 6 : 0.0;
    const actions = 44.0;
    const padding = 16.0 + 8.0;
    return MediaQuery.paddingOf(context).bottom + padding + filmstrip + actions;
  }

  double _filmstripExtent(BuildContext context) =>
      OrbixaTheme.usesIpadChrome(context) ? 56.0 : 48.0;

  double _filmstripThumb(BuildContext context) =>
      OrbixaTheme.usesIpadChrome(context) ? 52.0 : 44.0;

  void _toggleChrome() => setState(() => _showChrome = !_showChrome);

  @override
  Widget build(BuildContext context) {
    _syncBottomChromeHeight();
    final activeThread = ref.watch(selectedThreadSummaryProvider);
    if (widget.attachments.length == 1 &&
        activeThread != null &&
        activeThread.imageCount > 1 &&
        widget.attachments.first.threadId != 'library' &&
        widget.attachments.first.boardId != 'local' &&
        widget.attachments.first.sourceId == activeThread.sourceId &&
        widget.attachments.first.boardId == activeThread.boardId &&
        widget.attachments.first.threadId == activeThread.threadId) {
      final loaded = ref
          .watch(threadProvider(threadKeyOf(activeThread)))
          .asData
          ?.value;
      if (loaded != null) {
        final full = loaded.posts.expand((p) => p.attachments).toList();
        if (full.length > _attachments.length) {
          _attachments = full;
          if (_currentIndex >= _attachments.length) {
            _currentIndex = _attachments.length - 1;
          }
        }
      }
    }
    if (_attachments.isEmpty) {
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(title: const Text('Media Viewer')),
        body: const OrbixaStatusView(
          icon: OrbixaIcons.media,
          title: 'No Media',
          message: 'There are no attachments to display.',
        ),
      );
    }

    final current = _attachments[_currentIndex];

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowUp): () {
          if (_currentIndex > 0 && _pageController.hasClients) {
            unawaited(
              _pageController.previousPage(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
              ),
            );
          }
        },
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () {
          if (_currentIndex > 0 && _pageController.hasClients) {
            unawaited(
              _pageController.previousPage(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
              ),
            );
          }
        },
        const SingleActivator(LogicalKeyboardKey.arrowDown): () {
          if (_currentIndex < _attachments.length - 1 &&
              _pageController.hasClients) {
            unawaited(
              _pageController.nextPage(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
              ),
            );
          }
        },
        const SingleActivator(LogicalKeyboardKey.arrowRight): () {
          if (_currentIndex < _attachments.length - 1 &&
              _pageController.hasClients) {
            unawaited(
              _pageController.nextPage(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
              ),
            );
          }
        },
        const SingleActivator(LogicalKeyboardKey.escape): () {
          unawaited(Navigator.of(context).maybePop());
        },
      },
      child: Focus(
        autofocus: true,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: _dismissDragDy),
          duration: _isDraggingDismiss
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          builder: (context, animatedDy, _) {
            final dismissProgress = (animatedDy.abs() / 240.0).clamp(0.0, 1.0);
            final backdropAlpha = (1.0 - dismissProgress * 0.65).clamp(
              0.35,
              1.0,
            );
            final dismissScale = 1.0 - dismissProgress * 0.14;
            return Scaffold(
              backgroundColor: Colors.transparent,
              body: ColoredBox(
                color: Colors.black.withValues(alpha: backdropAlpha),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (_showGridOverview)
                      Padding(
                        padding: const EdgeInsets.only(top: 56),
                        child: _buildGridOverview(context),
                      )
                    else
                      NotificationListener<OverscrollNotification>(
                        onNotification: (notification) {
                          if (_currentIndex == 0 &&
                              !_isZoomed &&
                              notification.overscroll < -28) {
                            unawaited(Navigator.of(context).maybePop());
                            return true;
                          }
                          if (_currentIndex == _attachments.length - 1 &&
                              !_isZoomed &&
                              notification.overscroll > 48) {
                            _showMetadata(context, current);
                            return true;
                          }
                          return false;
                        },
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onVerticalDragStart: _isZoomed
                              ? null
                              : (_) => setState(() {
                                  _isDraggingDismiss = true;
                                  _dismissDragDy = 0;
                                }),
                          onVerticalDragUpdate: _isZoomed
                              ? null
                              : (details) => setState(() {
                                  final minDy = _pagingVideos ? -420.0 : -60.0;
                                  _dismissDragDy =
                                      (_dismissDragDy + details.delta.dy).clamp(
                                        minDy,
                                        420.0,
                                      );
                                }),
                          onVerticalDragEnd: _isZoomed
                              ? null
                              : (details) {
                                  final velocity = details.primaryVelocity ?? 0;
                                  if (_pagingVideos) {
                                    if (velocity < -320 ||
                                        _dismissDragDy < -80) {
                                      _pageVideo(1);
                                    } else if (velocity > 320 ||
                                        _dismissDragDy > 80) {
                                      if (previousVideoIndex(
                                            _attachments,
                                            _currentIndex,
                                          ) !=
                                          null) {
                                        _pageVideo(-1);
                                      } else {
                                        unawaited(
                                          Navigator.of(context).maybePop(),
                                        );
                                      }
                                    }
                                  } else if (velocity > 320 ||
                                      _dismissDragDy > 100) {
                                    unawaited(Navigator.of(context).maybePop());
                                  }
                                  setState(() {
                                    _isDraggingDismiss = false;
                                    _dismissDragDy = 0;
                                  });
                                },
                          onVerticalDragCancel: _isZoomed
                              ? null
                              : () => setState(() {
                                  _isDraggingDismiss = false;
                                  _dismissDragDy = 0;
                                }),
                          child: Transform.translate(
                            offset: Offset(0, animatedDy),
                            child: Transform.scale(
                              scale: dismissScale,
                              child: PageView.builder(
                                controller: _pageController,
                                scrollDirection: Axis.horizontal,
                                physics: _isZoomed
                                    ? const NeverScrollableScrollPhysics()
                                    : const PageScrollPhysics(),
                                itemCount: _attachments.length,
                                onPageChanged: (idx) {
                                  _transformationController.value =
                                      Matrix4.identity();
                                  ref
                                          .read(
                                            pencilMediaRollProvider.notifier,
                                          )
                                          .state =
                                      0;
                                  setState(() {
                                    _currentIndex = idx;
                                    _isZoomed = false;
                                  });
                                  _preloadAdjacent(idx);
                                  if (idx >= 0 && idx < _attachments.length) {
                                    final att = _attachments[idx];
                                    unawaited(_extractAmbientColors(att));
                                    widget.onAttachmentChanged?.call(att);
                                  }
                                },
                                itemBuilder: (context, index) {
                                  final att = _attachments[index];
                                  if (att.mediaKind == MediaKind.video) {
                                    final splooge = ref.watch(
                                      sploogeModeProvider,
                                    );
                                    return OrbixaVideoPlayer(
                                      attachment: att,
                                      autoPlay: index == _currentIndex,
                                      advanceOnComplete:
                                          splooge && index == _currentIndex,
                                      onCompleted: _advanceToNextVideo,
                                      onDownload: () => _downloadCurrent(att),
                                      controlsBottomInset:
                                          _videoControlsBottomInset(context),
                                      controlsVisible:
                                          index == _currentIndex &&
                                          _showChrome &&
                                          !_showGridOverview,
                                      onSurfaceTap: index == _currentIndex
                                          ? _toggleChrome
                                          : null,
                                    );
                                  }
                                  final uri = Uri.tryParse(att.mediaUrl);
                                  final isLocalFile =
                                      uri != null && uri.scheme == 'file';
                                  return Semantics(
                                    label:
                                        'Toggle media controls for ${att.fullFilename}',
                                    child: MouseRegion(
                                      cursor: SystemMouseCursors.click,
                                      child: GestureDetector(
                                        onTap: _toggleChrome,
                                        onLongPress: () =>
                                            _showDHashActions(context, att),
                                        onDoubleTapDown: (details) =>
                                            _doubleTapDetails = details,
                                        onDoubleTap: _handleDoubleTap,
                                        child: InteractiveViewer(
                                          transformationController:
                                              index == _currentIndex
                                              ? _transformationController
                                              : null,
                                          minScale: 1.0,
                                          maxScale: 5.0,
                                          panEnabled: _isZoomed,
                                          child: Transform.rotate(
                                            angle: ref.watch(
                                              pencilMediaRollProvider,
                                            ),
                                            child: LayoutBuilder(
                                              builder: (context, constraints) {
                                                final viewWidth =
                                                    constraints
                                                        .maxWidth
                                                        .isFinite
                                                    ? constraints.maxWidth
                                                    : null;
                                                final viewHeight =
                                                    constraints
                                                        .maxHeight
                                                        .isFinite
                                                    ? constraints.maxHeight
                                                    : null;
                                                return Center(
                                                  child: isLocalFile
                                                      ? OrbixaLocalImage(
                                                          blurInStealth: false,
                                                          file: File.fromUri(
                                                            uri,
                                                          ),
                                                          width: viewWidth,
                                                          height: viewHeight,
                                                          fit: BoxFit.contain,
                                                          errorWidget: const Icon(
                                                            Icons
                                                                .broken_image_outlined,
                                                            size: 64,
                                                            color:
                                                                Colors.white54,
                                                          ),
                                                        )
                                                      : OrbixaCachedImage(
                                                          blurInStealth: false,
                                                          url: _viewerImageUrl(
                                                            att,
                                                          ),
                                                          fallbackUrl:
                                                              att.thumbnailUrl,
                                                          placeholderUrl:
                                                              _viewerPlaceholderUrl(
                                                                att,
                                                              ),
                                                          width: viewWidth,
                                                          height: viewHeight,
                                                          fit: BoxFit.contain,
                                                          errorWidget: const Icon(
                                                            Icons
                                                                .broken_image_outlined,
                                                            size: 64,
                                                            color:
                                                                Colors.white54,
                                                          ),
                                                        ),
                                                );
                                              },
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (_showChrome)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: SafeArea(
                          bottom: false,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                _FloatingCircleButton(
                                  child: IconButton(
                                    icon: const Icon(
                                      OrbixaIcons.arrowBack,
                                      color: Colors.white,
                                    ),
                                    tooltip: 'Back',
                                    onPressed: () =>
                                        Navigator.of(context).maybePop(),
                                  ),
                                ),
                                _buildOverflowMenu(context, current),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (_showChrome &&
                        !_showGridOverview &&
                        OrbixaTheme.usesIpadChrome(context) &&
                        current.mediaKind != MediaKind.video)
                      Positioned(
                        left: ref.watch(tabletHoldingHandProvider) == 'left'
                            ? 12
                            : null,
                        right: ref.watch(tabletHoldingHandProvider) == 'left'
                            ? null
                            : 12,
                        top: 0,
                        bottom: 0,
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _FloatingCircleButton(
                                child: IconButton(
                                  tooltip: 'Previous media',
                                  onPressed: _currentIndex > 0
                                      ? () => _jumpToMedia(_currentIndex - 1)
                                      : null,
                                  icon: const Icon(
                                    OrbixaIcons.chevronLeft,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              _FloatingCircleButton(
                                child: IconButton(
                                  tooltip: 'Next media',
                                  onPressed:
                                      _currentIndex < _attachments.length - 1
                                      ? () => _jumpToMedia(_currentIndex + 1)
                                      : null,
                                  icon: const Icon(
                                    OrbixaIcons.chevronRight,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (!_showGridOverview && _servingCellularThumb(current))
                      Positioned(
                        left: 0,
                        right: 0,
                        top: _showChrome ? 64 : 12,
                        child: SafeArea(
                          bottom: false,
                          child: Center(
                            child: ActionChip(
                              avatar: const Icon(
                                OrbixaIcons.signal,
                                size: 16,
                                color: Colors.white,
                              ),
                              label: const Text('Thumbnail · Load full'),
                              labelStyle: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                              backgroundColor: Colors.black.withValues(
                                alpha: 0.72,
                              ),
                              side: BorderSide(
                                color: Colors.white.withValues(alpha: 0.2),
                              ),
                              onPressed: () => _loadFullForCurrent(current),
                            ),
                          ),
                        ),
                      ),
                    if (_showChrome && !_showGridOverview)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          key: _bottomChromeKey,
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: [
                                Color(0xCC000000),
                                Color(0x88000000),
                                Colors.transparent,
                              ],
                            ),
                          ),
                          child: SafeArea(
                            top: false,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (_attachments.length > 1) ...[
                                    SizedBox(
                                      height: _filmstripExtent(context),
                                      child: ListView.separated(
                                        scrollDirection: Axis.horizontal,
                                        itemCount: _attachments.length,
                                        separatorBuilder: (_, _) =>
                                            const SizedBox(width: 6),
                                        itemBuilder: (context, index) {
                                          final att = _attachments[index];
                                          final selected =
                                              index == _currentIndex;
                                          final thumb = _filmstripThumb(
                                            context,
                                          );
                                          return Semantics(
                                            button: true,
                                            selected: selected,
                                            label:
                                                'Attachment ${index + 1} of ${_attachments.length}',
                                            child: GestureDetector(
                                              onTap: () => _jumpToMedia(index),
                                              child: Container(
                                                width: thumb,
                                                height: thumb,
                                                decoration: BoxDecoration(
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  border: selected
                                                      ? Border.all(
                                                          color: OrbixaTheme
                                                              .accentBlue,
                                                          width: 2,
                                                        )
                                                      : null,
                                                ),
                                                clipBehavior: Clip.antiAlias,
                                                child: _buildThumbImage(att),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                  ],
                                  Builder(
                                    builder: (context) {
                                      final rawActive = ref.watch(
                                        selectedThreadSummaryProvider,
                                      );
                                      final activeThread =
                                          rawActive != null &&
                                              current.sourceId ==
                                                  rawActive.sourceId &&
                                              current.boardId ==
                                                  rawActive.boardId &&
                                              current.threadId ==
                                                  rawActive.threadId
                                          ? rawActive
                                          : null;
                                      final isBookmarked =
                                          activeThread != null &&
                                          ref
                                              .watch(favoritesListProvider)
                                              .any(
                                                (f) =>
                                                    f.id ==
                                                    activeThread.scopedId,
                                              );
                                      final shareLink = activeThread == null
                                          ? null
                                          : ref
                                                .watch(threadLinksProvider)
                                                .of(activeThread);
                                      const iconConstraints = BoxConstraints(
                                        minWidth: 44,
                                        minHeight: 44,
                                      );
                                      return Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              current.mediaKind ==
                                                      MediaKind.video
                                                  ? [
                                                          '/${current.boardId}/',
                                                          if (activeThread !=
                                                              null)
                                                            activeThread
                                                                .displayTitle
                                                                .trim(),
                                                        ]
                                                        .where(
                                                          (part) =>
                                                              part.isNotEmpty,
                                                        )
                                                        .join(' · ')
                                                  : '${current.fullFilename} (${_currentIndex + 1}/${_attachments.length})',
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white70,
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w500,
                                                fontFeatures: [
                                                  FontFeature.tabularFigures(),
                                                ],
                                              ),
                                            ),
                                          ),
                                          if (activeThread != null) ...[
                                            IconButton(
                                              constraints: iconConstraints,
                                              icon: Icon(
                                                isBookmarked
                                                    ? OrbixaIcons.bookmarkFilled
                                                    : Icons
                                                          .bookmark_border_rounded,
                                                color: isBookmarked
                                                    ? OrbixaTheme.accentBlue
                                                    : Colors.white,
                                                size: 20,
                                              ),
                                              tooltip: 'Bookmark',
                                              onPressed: () => toggleBookmark(
                                                context,
                                                ref,
                                                activeThread,
                                              ),
                                            ),
                                            if (shareLink != null)
                                              IconButton(
                                                constraints: iconConstraints,
                                                icon: const Icon(
                                                  OrbixaIcons.share,
                                                  color: Colors.white,
                                                  size: 20,
                                                ),
                                                tooltip: 'Share link',
                                                onPressed: () => sharePostLink(
                                                  context,
                                                  ref,
                                                  shareLink,
                                                ),
                                              ),
                                          ],
                                          IconButton(
                                            constraints: iconConstraints,
                                            icon: const Icon(
                                              OrbixaIcons.download,
                                              color: Colors.white,
                                              size: 20,
                                            ),
                                            tooltip: 'Download',
                                            onPressed: () =>
                                                _downloadCurrent(current),
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildGridOverview(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return SafeArea(
      child: Builder(
        builder: (context) {
          final width = MediaQuery.sizeOf(context).width;
          final columns = width >= 900
              ? 5
              : width >= 600
              ? 4
              : 3;
          return GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: _attachments.length,
            itemBuilder: (context, index) {
              final att = _attachments[index];
              final isSelected = index == _currentIndex;
              return Semantics(
                button: true,
                label: 'Open ${att.fullFilename} in lightbox',
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _jumpToMedia(index),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isSelected
                            ? primary
                            : Colors.white.withValues(alpha: 0.16),
                        width: isSelected ? 2.5 : 1,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _buildThumbImage(att),
                          if (att.mediaKind == MediaKind.video)
                            Positioned(
                              right: 4,
                              bottom: 4,
                              child: Container(
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.7),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  OrbixaIcons.playFilled,
                                  size: 16,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildThumbImage(Attachment att) {
    final thumbUrl = att.thumbnailUrl ?? att.mediaUrl;
    final uri = Uri.tryParse(thumbUrl);
    if (uri != null && uri.scheme == 'file') {
      return OrbixaLocalImage(
        file: File.fromUri(uri),
        fit: BoxFit.cover,
        errorWidget: const Icon(OrbixaIcons.brokenImage, color: Colors.white54),
      );
    }
    return OrbixaCachedImage(
      url: thumbUrl,
      fallbackUrl: att.mediaKind == MediaKind.video ? null : att.mediaUrl,
      fit: BoxFit.cover,
      errorWidget: const Icon(OrbixaIcons.brokenImage, color: Colors.white54),
    );
  }

  String _colorHex(Color c) {
    final r = (c.r * 255).round().toRadixString(16).padLeft(2, '0');
    final g = (c.g * 255).round().toRadixString(16).padLeft(2, '0');
    final b = (c.b * 255).round().toRadixString(16).padLeft(2, '0');
    return '#${r.toUpperCase()}${g.toUpperCase()}${b.toUpperCase()}';
  }

  Future<String?> _resolveDHash(Attachment att) async {
    final db = ref.read(databaseProvider);
    final existing = db.getMediaPerceptualHash(
      attachmentId: att.attachmentId,
      sourceId: att.sourceId,
    );
    if (existing != null && existing.isNotEmpty) return existing;
    if (att.mediaKind == MediaKind.video) return null;

    Uint8List? bytes;
    final uri = Uri.tryParse(att.mediaUrl);
    if (uri != null && uri.scheme == 'file') {
      final file = File.fromUri(uri);
      if (file.existsSync()) {
        bytes = await file.readAsBytes();
      }
    } else {
      final cached = await ref
          .read(diskMediaCacheProvider)
          .getFile(att.mediaUrl);
      if (cached != null && cached.existsSync()) {
        bytes = await cached.readAsBytes();
      } else if (att.thumbnailUrl != null) {
        final thumb = await ref
            .read(diskMediaCacheProvider)
            .getFile(att.thumbnailUrl!);
        if (thumb != null && thumb.existsSync()) {
          bytes = await thumb.readAsBytes();
        }
      }
    }
    if (bytes == null || bytes.isEmpty) return null;
    final hash = await PerceptualHashService.computeDHashFromBytes(bytes);
    if (hash == null || hash.isEmpty) return null;
    db.updateMediaPerceptualHash(
      attachmentId: att.attachmentId,
      sourceId: att.sourceId,
      perceptualHash: hash,
    );
    return hash;
  }

  void _copyDHash(BuildContext context, String hash) {
    unawaited(Clipboard.setData(ClipboardData(text: hash)));
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Copied dHash $hash to clipboard')));
  }

  void _addDHashFilterRule(BuildContext context, String hash) {
    ref
        .read(filterRulesProvider.notifier)
        .addRule(pattern: hash, kind: 'phash', dimOnly: true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Added dHash filter rule for $hash')),
    );
  }

  Future<void> _showDHashActions(BuildContext context, Attachment att) async {
    final hash = await _resolveDHash(att);
    if (!context.mounted) return;
    if (hash == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'dHash unavailable — download or cache the image first',
          ),
        ),
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                'dHash $hash',
                style: const TextStyle(fontFamily: 'monospace'),
              ),
              subtitle: const Text('64-bit perceptual media hash'),
            ),
            ListTile(
              leading: const Icon(OrbixaIcons.copy),
              title: const Text('Copy dHash'),
              onTap: () {
                Navigator.of(ctx).pop();
                _copyDHash(context, hash);
              },
            ),
            ListTile(
              leading: const Icon(OrbixaIcons.filter),
              title: const Text('Add filter rule'),
              subtitle: const Text('Dim matching media via Filter Manager'),
              onTap: () {
                Navigator.of(ctx).pop();
                _addDHashFilterRule(context, hash);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _showMetadata(BuildContext context, Attachment att) {
    final hasDims =
        att.width != null &&
        att.height != null &&
        att.width! > 0 &&
        att.height! > 0;
    final aspectLabel = hasDims
        ? (att.width! / att.height!).toStringAsFixed(2)
        : null;
    final knownHash = ref
        .read(databaseProvider)
        .getMediaPerceptualHash(
          attachmentId: att.attachmentId,
          sourceId: att.sourceId,
        );

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                att.fullFilename,
                style: Theme.of(
                  ctx,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              Text('MIME Type: ${att.mimeType}'),
              if (hasDims) ...[
                Text('Dimensions: ${att.width} x ${att.height}'),
                if (aspectLabel != null) Text('Aspect $aspectLabel'),
              ],
              Text('Size: ${formatBytes(att.fileSizeBytes)}'),
              Text('Logical ID: ${att.attachmentId}'),
              const SizedBox(height: 14),
              Text(
                'Perceptual Hash (dHash)',
                style: Theme.of(ctx).textTheme.labelMedium?.copyWith(
                  color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              _DHashActionsRow(
                initialHash: knownHash,
                resolveHash: () => _resolveDHash(att),
                onCopy: (hash) => _copyDHash(context, hash),
                onAddFilter: (hash) => _addDHashFilterRule(context, hash),
              ),
              if (_paletteColors.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'Dominant Palette (tap to copy hex)',
                  style: Theme.of(ctx).textTheme.labelMedium?.copyWith(
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _paletteColors.map((swatch) {
                    final hex = _colorHex(swatch);
                    return ActionChip(
                      avatar: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: swatch,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white30),
                        ),
                      ),
                      label: Text(hex),
                      onPressed: () {
                        unawaited(Clipboard.setData(ClipboardData(text: hex)));
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Copied $hex to clipboard')),
                        );
                      },
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DHashActionsRow extends StatefulWidget {
  const _DHashActionsRow({
    required this.initialHash,
    required this.resolveHash,
    required this.onCopy,
    required this.onAddFilter,
  });

  final String? initialHash;
  final Future<String?> Function() resolveHash;
  final ValueChanged<String> onCopy;
  final ValueChanged<String> onAddFilter;

  @override
  State<_DHashActionsRow> createState() => _DHashActionsRowState();
}

class _DHashActionsRowState extends State<_DHashActionsRow> {
  String? _hash;
  bool _resolving = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _hash = widget.initialHash;
  }

  Future<void> _ensureHash() async {
    if (_resolving) return;
    setState(() {
      _resolving = true;
      _failed = false;
    });
    final hash = await widget.resolveHash();
    if (!mounted) return;
    setState(() {
      _resolving = false;
      _hash = hash;
      _failed = hash == null || hash.isEmpty;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Avoid CircularProgressIndicator here — its infinite animation makes
    // widget tests that call pumpAndSettle hang.
    if (_resolving) {
      return Text(
        'Computing dHash…',
        style: Theme.of(context).textTheme.bodyMedium,
      );
    }
    if (_hash == null || _hash!.isEmpty) {
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            _failed
                ? 'Unavailable until the image is cached or downloaded'
                : 'Not computed yet',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          TextButton(onPressed: _ensureHash, child: const Text('Compute')),
        ],
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SelectableText(_hash!, style: const TextStyle(fontFamily: 'monospace')),
        ActionChip(
          avatar: const Icon(OrbixaIcons.copy, size: 16),
          label: const Text('Copy dHash'),
          onPressed: () => widget.onCopy(_hash!),
        ),
        ActionChip(
          avatar: const Icon(OrbixaIcons.filter, size: 16),
          label: const Text('Add filter rule'),
          onPressed: () => widget.onAddFilter(_hash!),
        ),
      ],
    );
  }
}

class _FloatingCircleButton extends StatelessWidget {
  const _FloatingCircleButton({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.62),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}
