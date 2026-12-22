import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/providers.dart';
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
  late final ScrollController _filmstripController;
  late final TransformationController _transformationController;
  late int _currentIndex;
  bool _showChrome = true;
  bool _showGridOverview = false;
  bool _isZoomed = false;
  double _swipeBackDeltaX = 0;
  TapDownDetails? _doubleTapDetails;
  final Set<String> _prefetchingUrls = <String>{};

  /// Attachment ids the user explicitly upgraded past cellular thumb-only.
  final Set<String> _forceFullMediaIds = <String>{};
  Color _ambientColor = Colors.black;
  List<Color> _paletteColors = const <Color>[];
  int _ambientEpoch = 0;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.attachments.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, widget.attachments.length - 1);
    _pageController = PageController(initialPage: _currentIndex);
    _filmstripController = ScrollController();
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
    if (widget.attachments.isNotEmpty) {
      _preloadAdjacent(_currentIndex);
      unawaited(_extractAmbientColors(widget.attachments[_currentIndex]));
    }
  }

  Future<void> _extractAmbientColors(Attachment att) async {
    final epoch = ++_ambientEpoch;
    if (att.mediaKind == MediaKind.video) {
      if (mounted && epoch == _ambientEpoch) {
        setState(() {
          _ambientColor = Colors.black;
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
      var rSum = 0;
      var gSum = 0;
      var bSum = 0;
      var count = 0;
      for (var i = 0; i + 3 < pixels.length; i += 4) {
        final a = pixels[i + 3];
        if (a < 128) continue;
        final r = pixels[i];
        final g = pixels[i + 1];
        final b = pixels[i + 2];
        rSum += r;
        gSum += g;
        bSum += b;
        count += 1;
        final qr = (r ~/ 32) * 32;
        final qg = (g ~/ 32) * 32;
        final qb = (b ~/ 32) * 32;
        final key = (0xFF << 24) | (qr << 16) | (qg << 8) | qb;
        buckets[key] = (buckets[key] ?? 0) + 1;
      }
      if (count == 0) return;
      final avgColor = Color.fromARGB(
        255,
        rSum ~/ count,
        gSum ~/ count,
        bSum ~/ count,
      );
      final sorted = buckets.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final swatches = sorted.take(5).map((e) => Color(e.key)).toList();
      if (!mounted || epoch != _ambientEpoch) return;
      setState(() {
        _ambientColor =
            Color.lerp(Colors.black, avgColor, 0.32) ?? Colors.black;
        _paletteColors = swatches;
      });
    } catch (_) {
      // Non-critical visual enhancement; ignore decode failures.
    }
  }

  void _preloadAdjacent(int index) {
    for (final offset in [-1, 1]) {
      final target = index + offset;
      if (target >= 0 && target < widget.attachments.length) {
        final att = widget.attachments[target];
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
    final next = nextVideoIndex(widget.attachments, _currentIndex);
    if (next == null || !_pageController.hasClients) return;
    unawaited(
      _pageController.animateToPage(
        next,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _jumpToMedia(int index) {
    final target = index.clamp(0, widget.attachments.length - 1);
    _transformationController.value = Matrix4.identity();
    setState(() {
      _currentIndex = target;
      _isZoomed = false;
      _showGridOverview = false;
    });
    if (_pageController.hasClients) {
      _pageController.jumpToPage(target);
    }
    _preloadAdjacent(target);
    widget.onAttachmentChanged?.call(widget.attachments[target]);
    _scrollFilmstripTo(target);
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

  void _scrollFilmstripTo(int index) {
    if (!_filmstripController.hasClients) return;
    final targetOffset = (index * 60.0 - 120.0).clamp(
      0.0,
      _filmstripController.position.maxScrollExtent,
    );
    unawaited(
      _filmstripController.animateTo(
        targetOffset,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  @override
  void dispose() {
    _transformationController.removeListener(_onTransformChanged);
    _transformationController.dispose();
    _pageController.dispose();
    _filmstripController.dispose();
    super.dispose();
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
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

  void _stepMedia(int direction) {
    if (!_pageController.hasClients) return;
    if (direction < 0) {
      unawaited(
        _pageController.previousPage(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        ),
      );
    } else {
      unawaited(
        _pageController.nextPage(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  List<Widget> _viewerActions(BuildContext context, Attachment current) {
    final pinned = ref.watch(pinnedMediaProvider);
    final isPinned = pinned?.scopedId == current.scopedId;
    final many = widget.attachments.length > 1;
    final actions = <(String, IconData, String, VoidCallback?)>[
      if (many)
        (
          'grid',
          _showGridOverview
              ? Icons.view_carousel_rounded
              : Icons.grid_view_rounded,
          _showGridOverview ? 'Lightbox View' : 'Grid Overview',
          () => setState(() => _showGridOverview = !_showGridOverview),
        ),
      if (many)
        (
          'previous',
          Icons.keyboard_arrow_up_rounded,
          'Previous Media',
          _currentIndex > 0 ? () => _stepMedia(-1) : null,
        ),
      if (many)
        (
          'next',
          Icons.keyboard_arrow_down_rounded,
          'Next Media',
          _currentIndex < widget.attachments.length - 1
              ? () => _stepMedia(1)
              : null,
        ),
      (
        'pin',
        isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
        'Pin Reference Media',
        () {
          ref.read(pinnedMediaProvider.notifier).state = isPinned
              ? null
              : current;
        },
      ),
      if (widget.attachments.length >= 2)
        (
          'compare',
          Icons.compare_rounded,
          'Compare Diff',
          () {
            final nextIdx = (_currentIndex + 1) % widget.attachments.length;
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => MediaDiffViewerScreen(
                  left: current,
                  right: widget.attachments[nextIdx],
                ),
              ),
            );
          },
        ),
      (
        'info',
        Icons.info_outline,
        'Media Metadata',
        () => _showMetadata(context, current),
      ),
      (
        'save-folder',
        Icons.folder_copy_outlined,
        'Save to Folder',
        () => _saveCurrentToFolder(current),
      ),
      (
        'export',
        Icons.ios_share_rounded,
        'Export to Gallery',
        () => _exportCurrentToGallery(current),
      ),
      (
        'download',
        Icons.download_rounded,
        'Download',
        () => _downloadCurrent(current),
      ),
    ];

    final compact = MediaQuery.sizeOf(context).width < 600;
    if (!compact) {
      return [
        for (final action in actions)
          IconButton(
            icon: Icon(
              action.$2,
              color: action.$1 == 'pin' && isPinned
                  ? Theme.of(context).colorScheme.primary
                  : null,
            ),
            tooltip: action.$3,
            onPressed: action.$4,
          ),
      ];
    }

    final overflow = actions
        .where((action) => action.$1 != 'download')
        .toList();
    return [
      IconButton(
        icon: const Icon(Icons.download_rounded),
        tooltip: 'Download',
        onPressed: () => _downloadCurrent(current),
      ),
      PopupMenuButton<String>(
        tooltip: 'More media actions',
        icon: const Icon(Icons.more_horiz_rounded),
        onSelected: (id) {
          for (final action in overflow) {
            if (action.$1 == id) action.$4?.call();
          }
        },
        itemBuilder: (context) => [
          for (final action in overflow)
            PopupMenuItem<String>(
              value: action.$1,
              enabled: action.$4 != null,
              child: Text(action.$3),
            ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (widget.attachments.isEmpty) {
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(title: const Text('Media Viewer')),
        body: const OrbixaStatusView(
          icon: Icons.perm_media_outlined,
          title: 'No Media',
          message: 'There are no attachments to display.',
        ),
      );
    }

    final current = widget.attachments[_currentIndex];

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
          if (_currentIndex < widget.attachments.length - 1 &&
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
          if (_currentIndex < widget.attachments.length - 1 &&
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
        child: Scaffold(
          backgroundColor: Colors.black,
          extendBodyBehindAppBar: true,
          appBar: _showChrome
              ? AppBar(
                  backgroundColor: Colors.black.withValues(alpha: 0.75),
                  foregroundColor: Colors.white,
                  iconTheme: const IconThemeData(color: Colors.white),
                  actionsIconTheme: const IconThemeData(color: Colors.white),
                  title: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: current.fullFilename),
                        TextSpan(
                          text:
                              ' (${_currentIndex + 1}/${widget.attachments.length})',
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white),
                  ),
                  actions: _viewerActions(context, current),
                )
              : null,
          body: AnimatedContainer(
            duration: const Duration(milliseconds: 350),
            color: _ambientColor,
            child: _showGridOverview
                ? _buildGridOverview(context)
                : NotificationListener<OverscrollNotification>(
                    onNotification: (notification) {
                      if (_currentIndex == 0 &&
                          !_isZoomed &&
                          notification.overscroll < -48) {
                        unawaited(Navigator.of(context).maybePop());
                        return true;
                      }
                      if (_currentIndex == widget.attachments.length - 1 &&
                          !_isZoomed &&
                          notification.overscroll > 48) {
                        _showMetadata(context, current);
                        return true;
                      }
                      return false;
                    },
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onHorizontalDragStart: (_) => _swipeBackDeltaX = 0,
                      onHorizontalDragUpdate: (details) {
                        if (!_isZoomed) {
                          _swipeBackDeltaX += details.delta.dx;
                        }
                      },
                      onHorizontalDragEnd: (details) {
                        final velocity = details.primaryVelocity ?? 0;
                        if (!_isZoomed &&
                            (velocity > 280 || _swipeBackDeltaX > 72)) {
                          unawaited(Navigator.of(context).maybePop());
                        }
                        _swipeBackDeltaX = 0;
                      },
                      child: Stack(
                        children: [
                          PageView.builder(
                            controller: _pageController,
                            scrollDirection: Axis.vertical,
                            physics: _isZoomed
                                ? const NeverScrollableScrollPhysics()
                                : const PageScrollPhysics(),
                            itemCount: widget.attachments.length,
                            onPageChanged: (idx) {
                              _transformationController.value =
                                  Matrix4.identity();
                              setState(() {
                                _currentIndex = idx;
                                _isZoomed = false;
                              });
                              _preloadAdjacent(idx);
                              _scrollFilmstripTo(idx);
                              if (idx >= 0 && idx < widget.attachments.length) {
                                final att = widget.attachments[idx];
                                unawaited(_extractAmbientColors(att));
                                widget.onAttachmentChanged?.call(att);
                              }
                            },
                            itemBuilder: (context, index) {
                              final att = widget.attachments[index];
                              if (att.mediaKind == MediaKind.video) {
                                final splooge = ref.watch(sploogeModeProvider);
                                return OrbixaVideoPlayer(
                                  attachment: att,
                                  autoPlay: index == _currentIndex,
                                  advanceOnComplete:
                                      splooge && index == _currentIndex,
                                  onCompleted: _advanceToNextVideo,
                                  onDownload: () => _downloadCurrent(att),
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
                                    onTap: () => setState(
                                      () => _showChrome = !_showChrome,
                                    ),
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
                                      child: Center(
                                        child: isLocalFile
                                            ? OrbixaLocalImage(
                                                file: File.fromUri(uri),
                                                fit: BoxFit.contain,
                                                errorWidget: const Icon(
                                                  Icons.broken_image_outlined,
                                                  size: 64,
                                                  color: Colors.white54,
                                                ),
                                              )
                                            : OrbixaCachedImage(
                                                url: _viewerImageUrl(att),
                                                fallbackUrl: att.thumbnailUrl,
                                                placeholderUrl:
                                                    _viewerPlaceholderUrl(att),
                                                fit: BoxFit.contain,
                                                errorWidget: const Icon(
                                                  Icons.broken_image_outlined,
                                                  size: 64,
                                                  color: Colors.white54,
                                                ),
                                              ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                          if (_servingCellularThumb(current))
                            Positioned(
                              left: 0,
                              right: 0,
                              top: _showChrome ? 56 : 8,
                              child: SafeArea(
                                bottom: false,
                                child: Center(
                                  child: ActionChip(
                                    avatar: const Icon(
                                      Icons.signal_cellular_alt_rounded,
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
                                      color: Colors.white.withValues(
                                        alpha: 0.2,
                                      ),
                                    ),
                                    onPressed: () =>
                                        _loadFullForCurrent(current),
                                  ),
                                ),
                              ),
                            ),
                          if (_showChrome &&
                              current.mediaKind != MediaKind.video)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: widget.attachments.length > 1 ? 84 : 16,
                              child: SafeArea(
                                top: false,
                                child: Center(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(
                                        alpha: 0.7,
                                      ),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: Colors.white.withValues(
                                          alpha: 0.15,
                                        ),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          '${_currentIndex + 1} / ${widget.attachments.length}',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        TextButton.icon(
                                          style: TextButton.styleFrom(
                                            foregroundColor: Colors.white,
                                            visualDensity:
                                                VisualDensity.compact,
                                          ),
                                          onPressed: () =>
                                              _downloadCurrent(current),
                                          icon: const Icon(
                                            Icons.download_rounded,
                                            size: 18,
                                          ),
                                          label: const Text('Download'),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (_showChrome &&
                              widget.attachments.length > 1 &&
                              current.mediaKind != MediaKind.video)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 8,
                              child: SafeArea(
                                top: false,
                                child: _buildFilmstrip(context),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildFilmstrip(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return SizedBox(
      height: 62,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            child: ListView.separated(
              controller: _filmstripController,
              scrollDirection: Axis.horizontal,
              itemCount: widget.attachments.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final att = widget.attachments[index];
                final isSelected = index == _currentIndex;
                return Semantics(
                  button: true,
                  label: 'Jump to ${att.fullFilename}',
                  child: GestureDetector(
                    onTap: () => _jumpToMedia(index),
                    child: Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isSelected
                              ? primary
                              : Colors.white.withValues(alpha: 0.2),
                          width: isSelected ? 2 : 1,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _buildThumbImage(att),
                            if (att.mediaKind == MediaKind.video)
                              const Center(
                                child: Icon(
                                  Icons.play_circle_filled_rounded,
                                  size: 20,
                                  color: Colors.white,
                                ),
                              ),
                          ],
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
    );
  }

  Widget _buildGridOverview(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return SafeArea(
      child: Builder(
        builder: (context) {
          const columns = 3;
          return GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: widget.attachments.length,
            itemBuilder: (context, index) {
              final att = widget.attachments[index];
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
                                  Icons.play_arrow_rounded,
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
        errorWidget: const Icon(
          Icons.broken_image_outlined,
          color: Colors.white54,
        ),
      );
    }
    return OrbixaCachedImage(
      url: thumbUrl,
      fallbackUrl: att.mediaKind == MediaKind.video ? null : att.mediaUrl,
      fit: BoxFit.cover,
      errorWidget: const Icon(
        Icons.broken_image_outlined,
        color: Colors.white54,
      ),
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
              leading: const Icon(Icons.copy_rounded),
              title: const Text('Copy dHash'),
              onTap: () {
                Navigator.of(ctx).pop();
                _copyDHash(context, hash);
              },
            ),
            ListTile(
              leading: const Icon(Icons.filter_alt_outlined),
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
              Text('Size: ${_formatBytes(att.fileSizeBytes)}'),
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
          avatar: const Icon(Icons.copy_rounded, size: 16),
          label: const Text('Copy dHash'),
          onPressed: () => widget.onCopy(_hash!),
        ),
        ActionChip(
          avatar: const Icon(Icons.filter_alt_outlined, size: 16),
          label: const Text('Add filter rule'),
          onPressed: () => widget.onAddFilter(_hash!),
        ),
      ],
    );
  }
}
