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

/// Draggable floating Picture-in-Picture window for pinned reference media.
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
