import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../../app/providers.dart';
import 'orbixa_cached_image.dart';
import 'orbixa_video_player.dart';

/// Fullscreen media viewer with pinch-to-zoom, swipe navigation, disk cache, and native video playback.
class MediaViewerScreen extends ConsumerStatefulWidget {
  const MediaViewerScreen({
    super.key,
    required this.attachments,
    this.initialIndex = 0,
  });

  final List<Attachment> attachments;
  final int initialIndex;

  @override
  ConsumerState<MediaViewerScreen> createState() => _MediaViewerScreenState();
}

class _MediaViewerScreenState extends ConsumerState<MediaViewerScreen> {
  late final PageController _pageController;
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(0, widget.attachments.length - 1);
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _preloadAdjacent(_currentIndex);
  }

  void _preloadAdjacent(int index) {
    for (final offset in [-1, 1]) {
      final target = index + offset;
      if (target >= 0 && target < widget.attachments.length) {
        final att = widget.attachments[target];
        if (att.mediaKind == MediaKind.image) {
          precacheImage(NetworkImage(att.mediaUrl), context);
        }
      }
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.attachments[_currentIndex];

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black.withValues(alpha: 0.75),
        title: Text(
          '${current.fullFilename} (${_currentIndex + 1}/${widget.attachments.length})',
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.info_outline),
            tooltip: 'Media Metadata',
            onPressed: () => _showMetadata(context, current),
          ),
          IconButton(
            icon: const Icon(Icons.download_rounded),
            tooltip: 'Download',
            onPressed: () async {
              final svc = ref.read(downloadServiceProvider);
              final item = svc.enqueue(current);
              ref.read(downloadsListProvider.notifier).state = svc.getQueue();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Queued ${item.filename}')),
                );
              }
              await svc.processDownload(item);
              ref.read(downloadsListProvider.notifier).state = svc.getQueue();
            },
          ),
        ],
      ),
      body: PageView.builder(
        controller: _pageController,
        allowImplicitScrolling: true,
        itemCount: widget.attachments.length,
        onPageChanged: (idx) {
          setState(() => _currentIndex = idx);
          _preloadAdjacent(idx);
        },
        itemBuilder: (context, index) {
          final att = widget.attachments[index];
          if (att.mediaKind == MediaKind.video) {
            return OrbixaVideoPlayer(
              attachment: att,
              autoPlay: index == _currentIndex,
            );
          }
          return InteractiveViewer(
            minScale: 0.5,
            maxScale: 5.0,
            child: Center(
              child: OrbixaCachedImage(
                url: att.mediaUrl,
                fit: BoxFit.contain,
                errorWidget: const Icon(
                  Icons.broken_image_outlined,
                  size: 64,
                  color: Colors.white54,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _showMetadata(BuildContext context, Attachment att) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(att.fullFilename, style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: 12),
            Text('MIME Type: ${att.mimeType}'),
            if (att.width != null && att.height != null)
              Text('Dimensions: ${att.width} x ${att.height}'),
            Text('Size: ${(att.fileSizeBytes / 1024).toStringAsFixed(1)} KB'),
            Text('Logical ID: ${att.attachmentId}'),
          ],
        ),
      ),
    );
  }
}
