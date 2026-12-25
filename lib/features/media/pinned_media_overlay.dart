import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../../app/orbixa_icons.dart';
import '../../app/providers.dart';
import 'media_viewer_screen.dart';
import 'orbixa_cached_image.dart';
import 'orbixa_local_image.dart';
import 'orbixa_video_player.dart';

/// Draggable floating Picture-in-Picture window for pinned reference media on mobile.
class PinnedMediaPipWindow extends ConsumerStatefulWidget {
  const PinnedMediaPipWindow({super.key, required this.attachment});

  final Attachment attachment;

  @override
  ConsumerState<PinnedMediaPipWindow> createState() =>
      _PinnedMediaPipWindowState();
}

class _PinnedMediaPipWindowState extends ConsumerState<PinnedMediaPipWindow> {
  double _right = 12;
  double _bottom = 200;

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    const width = 168.0;
    const height = 132.0;
    final colors = Theme.of(context).colorScheme;
    // The phone body draws under the floating tab bar.
    final minBottom = MediaQuery.paddingOf(context).bottom + 8;
    final maxBottom = (screen.height - height - 80).clamp(minBottom, 9999.0);

    return Positioned(
      right: _right.clamp(8.0, (screen.width - width - 8).clamp(8.0, 9999.0)),
      bottom: _bottom.clamp(minBottom, maxBottom),
      child: GestureDetector(
        onPanUpdate: (details) {
          setState(() {
            _right -= details.delta.dx;
            _bottom -= details.delta.dy;
          });
        },
        child: Material(
          elevation: 8,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          color: colors.surface,
          child: Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.primary.withValues(alpha: 0.65)),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                _PinnedMediaContent(attachment: widget.attachment),
                Positioned(
                  top: 4,
                  right: 4,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.68),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(
                            OrbixaIcons.expand,
                            size: 16,
                            color: Colors.white,
                          ),
                          tooltip: 'Expand pinned media',
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          padding: EdgeInsets.zero,
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => MediaViewerScreen(
                                  attachments: [widget.attachment],
                                ),
                              ),
                            );
                          },
                        ),
                        IconButton(
                          icon: const Icon(
                            OrbixaIcons.close,
                            size: 16,
                            color: Colors.white,
                          ),
                          tooltip: 'Unpin reference media',
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          padding: EdgeInsets.zero,
                          onPressed: () {
                            ref.read(pinnedMediaProvider.notifier).state = null;
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: 6,
                  bottom: 4,
                  right: 6,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        child: Text(
                          widget.attachment.fullFilename,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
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
}

/// Locked side-pane for pinned reference media on desktop and tablet.
class PinnedMediaSidePane extends ConsumerWidget {
  const PinnedMediaSidePane({super.key, required this.attachment});

  final Attachment attachment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: 280,
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(left: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
            child: Row(
              children: [
                Icon(OrbixaIcons.pinFilled, size: 16, color: colors.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Pinned Reference',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(OrbixaIcons.expand, size: 18),
                  tooltip: 'Open in Lightbox',
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            MediaViewerScreen(attachments: [attachment]),
                      ),
                    );
                  },
                ),
                IconButton(
                  icon: const Icon(OrbixaIcons.close, size: 18),
                  tooltip: 'Unpin reference media',
                  onPressed: () {
                    ref.read(pinnedMediaProvider.notifier).state = null;
                  },
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: Container(
              color: Colors.black,
              child: InteractiveViewer(
                minScale: 1.0,
                maxScale: 4.0,
                child: _PinnedMediaContent(attachment: attachment),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  attachment.fullFilename,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (attachment.width != null && attachment.height != null)
                  Text(
                    '${attachment.width} × ${attachment.height} • ${attachment.mimeType}',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PinnedMediaContent extends StatelessWidget {
  const _PinnedMediaContent({required this.attachment});

  final Attachment attachment;

  @override
  Widget build(BuildContext context) {
    if (attachment.mediaKind == MediaKind.video) {
      return OrbixaVideoPlayer(attachment: attachment, autoPlay: true);
    }
    final uri = Uri.tryParse(attachment.mediaUrl);
    if (uri != null && uri.scheme == 'file') {
      return OrbixaLocalImage(
        blurInStealth: false,
        file: File.fromUri(uri),
        fit: BoxFit.contain,
        errorWidget: const Center(
          child: Icon(OrbixaIcons.brokenImage, color: Colors.white54),
        ),
      );
    }
    return OrbixaCachedImage(
      blurInStealth: false,
      url: attachment.mediaUrl,
      fallbackUrl: attachment.thumbnailUrl,
      fit: BoxFit.contain,
      errorWidget: const Center(
        child: Icon(OrbixaIcons.brokenImage, color: Colors.white54),
      ),
    );
  }
}
