import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../../app/providers.dart';
import '../../app/widgets/orbixa_status_view.dart';
import '../../core/networking/app_http_client.dart';
import '../../platform/platform_bridge.dart';
import 'orbixa_cached_image.dart';
import 'orbixa_video_player.dart';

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
  late int _currentIndex;
  bool _showChrome = true;
  bool _isZoomed = false;
  double _swipeBackDeltaX = 0;
  TapDownDetails? _doubleTapDetails;
  final Set<String> _prefetchingUrls = <String>{};

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.attachments.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, widget.attachments.length - 1);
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
    if (widget.attachments.isNotEmpty) {
      _preloadAdjacent(_currentIndex);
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

  @override
  void dispose() {
    _transformationController.removeListener(_onTransformChanged);
    _transformationController.dispose();
    _pageController.dispose();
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

  Future<void> _exportCurrentToGallery(Attachment current) async {
    final parsed = Uri.tryParse(current.mediaUrl);
    String exportPath;
    String displayFilename = current.filename;

    if (parsed != null && parsed.scheme == 'file') {
      exportPath = File.fromUri(parsed).path;
    } else {
      final svc = ref.read(downloadServiceProvider);
      final item = svc.enqueue(current);
      displayFilename = item.filename;
      ref.read(downloadsListProvider.notifier).state = svc.getQueue();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Queued ${item.filename} for export...')),
        );
      }
      final result = await svc.processDownload(item);
      if (!mounted) return;
      ref.read(downloadsListProvider.notifier).state = svc.getQueue();
      ref.read(mediaFilesProvider.notifier).state = ref
          .read(databaseProvider)
          .getMediaFiles();

      if (result.status != DownloadStatus.completed) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Export failed: ${result.errorMessage ?? result.status.name}',
            ),
          ),
        );
        return;
      }
      exportPath = result.destinationPath;
    }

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
                  ),
                  actions: [
                    if (widget.attachments.length > 1) ...[
                      IconButton(
                        icon: const Icon(Icons.keyboard_arrow_up_rounded),
                        tooltip: 'Previous Media',
                        onPressed: _currentIndex > 0
                            ? () {
                                if (_pageController.hasClients) {
                                  unawaited(
                                    _pageController.previousPage(
                                      duration: const Duration(
                                        milliseconds: 220,
                                      ),
                                      curve: Curves.easeOutCubic,
                                    ),
                                  );
                                }
                              }
                            : null,
                      ),
                      IconButton(
                        icon: const Icon(Icons.keyboard_arrow_down_rounded),
                        tooltip: 'Next Media',
                        onPressed: _currentIndex < widget.attachments.length - 1
                            ? () {
                                if (_pageController.hasClients) {
                                  unawaited(
                                    _pageController.nextPage(
                                      duration: const Duration(
                                        milliseconds: 220,
                                      ),
                                      curve: Curves.easeOutCubic,
                                    ),
                                  );
                                }
                              }
                            : null,
                      ),
                    ],
                    IconButton(
                      icon: const Icon(Icons.info_outline),
                      tooltip: 'Media Metadata',
                      onPressed: () => _showMetadata(context, current),
                    ),
                    IconButton(
                      icon: const Icon(Icons.ios_share_rounded),
                      tooltip: 'Export to Gallery',
                      onPressed: () => _exportCurrentToGallery(current),
                    ),
                    IconButton(
                      icon: const Icon(Icons.download_rounded),
                      tooltip: 'Download',
                      onPressed: () => _downloadCurrent(current),
                    ),
                  ],
                )
              : null,
          body: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: (_) => _swipeBackDeltaX = 0,
            onHorizontalDragUpdate: (details) {
              if (!_isZoomed) {
                _swipeBackDeltaX += details.delta.dx;
              }
            },
            onHorizontalDragEnd: (details) {
              final velocity = details.primaryVelocity ?? 0;
              if (!_isZoomed && (velocity > 280 || _swipeBackDeltaX > 72)) {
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
                    _transformationController.value = Matrix4.identity();
                    setState(() {
                      _currentIndex = idx;
                      _isZoomed = false;
                    });
                    _preloadAdjacent(idx);
                    if (idx >= 0 && idx < widget.attachments.length) {
                      widget.onAttachmentChanged?.call(widget.attachments[idx]);
                    }
                  },
                  itemBuilder: (context, index) {
                    final att = widget.attachments[index];
                    if (att.mediaKind == MediaKind.video) {
                      return OrbixaVideoPlayer(
                        attachment: att,
                        autoPlay: index == _currentIndex,
                      );
                    }
                    final uri = Uri.tryParse(att.mediaUrl);
                    final isLocalFile = uri != null && uri.scheme == 'file';
                    return Semantics(
                      label: 'Toggle media controls for ${att.fullFilename}',
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          onTap: () =>
                              setState(() => _showChrome = !_showChrome),
                          onDoubleTapDown: (details) =>
                              _doubleTapDetails = details,
                          onDoubleTap: _handleDoubleTap,
                          child: InteractiveViewer(
                            transformationController: index == _currentIndex
                                ? _transformationController
                                : null,
                            minScale: 1.0,
                            maxScale: 5.0,
                            panEnabled: _isZoomed,
                            child: Center(
                              child: isLocalFile
                                  ? Image.file(
                                      File.fromUri(uri),
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, _, _) => const Icon(
                                        Icons.broken_image_outlined,
                                        size: 64,
                                        color: Colors.white54,
                                      ),
                                    )
                                  : OrbixaCachedImage(
                                      url: att.mediaUrl,
                                      fallbackUrl: att.thumbnailUrl,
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
                if (_showChrome && current.mediaKind != MediaKind.video)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 16,
                    child: SafeArea(
                      top: false,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.15),
                            ),
                          ),
                          child: Text(
                            '${_currentIndex + 1} / ${widget.attachments.length}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showMetadata(BuildContext context, Attachment att) {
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
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Text('MIME Type: ${att.mimeType}'),
              if (att.width != null && att.height != null)
                Text('Dimensions: ${att.width} x ${att.height}'),
              Text('Size: ${_formatBytes(att.fileSizeBytes)}'),
              Text('Logical ID: ${att.attachmentId}'),
            ],
          ),
        ),
      ),
    );
  }
}
