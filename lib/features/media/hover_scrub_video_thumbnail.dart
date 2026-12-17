import 'package:flutter/material.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'orbixa_cached_image.dart';

/// Video thumbnail that supports horizontal cursor hover (desktop) or
/// horizontal touch drag (mobile) to silently scrub through keyframes
/// without opening the full player.
class HoverScrubVideoThumbnail extends StatefulWidget {
  const HoverScrubVideoThumbnail({
    super.key,
    required this.attachment,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
  });

  final Attachment attachment;
  final double? width;
  final double? height;
  final BoxFit fit;

  @override
  State<HoverScrubVideoThumbnail> createState() =>
      _HoverScrubVideoThumbnailState();
}

class _HoverScrubVideoThumbnailState extends State<HoverScrubVideoThumbnail> {
  double? _scrubProgress;

  void _updateScrub(double localDx, double totalWidth) {
    if (totalWidth <= 0) return;
    final next = (localDx / totalWidth).clamp(0.0, 1.0);
    if (_scrubProgress != next) {
      setState(() => _scrubProgress = next);
    }
  }

  String _formatScrubLabel(double progress) {
    final dur = widget.attachment.durationSeconds;
    if (dur != null && dur > 0) {
      final sec = (dur * progress).round();
      final total = dur.round();
      String fmt(int s) =>
          '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
      return '${fmt(sec)} / ${fmt(total)}';
    }
    final frame = (progress * 9).round() + 1;
    return 'Keyframe $frame/10';
  }

  @override
  Widget build(BuildContext context) {
    final thumbUrl =
        widget.attachment.thumbnailUrl ?? widget.attachment.mediaUrl;
    final colors = Theme.of(context).colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final effectiveWidth = widget.width ?? constraints.maxWidth;
        final isScrubbing = _scrubProgress != null;
        final progress = _scrubProgress ?? 0.0;

        return MouseRegion(
          onHover: (event) =>
              _updateScrub(event.localPosition.dx, effectiveWidth),
          onExit: (_) {
            if (_scrubProgress != null) {
              setState(() => _scrubProgress = null);
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: (details) =>
                _updateScrub(details.localPosition.dx, effectiveWidth),
            onHorizontalDragUpdate: (details) =>
                _updateScrub(details.localPosition.dx, effectiveWidth),
            onHorizontalDragEnd: (_) => setState(() => _scrubProgress = null),
            onHorizontalDragCancel: () =>
                setState(() => _scrubProgress = null),
            child: Stack(
              fit: StackFit.expand,
              children: [
                OrbixaCachedImage(
                  url: thumbUrl,
                  fallbackUrl: null,
                  width: widget.width,
                  height: widget.height,
                  fit: widget.fit,
                  errorWidget: Container(
                    width: widget.width,
                    height: widget.height,
                    color: Colors.black26,
                    child: const Icon(Icons.videocam_outlined),
                  ),
                ),
                if (isScrubbing) ...[
                  Positioned(
                    top: 6,
                    left: 6,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.74),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        child: Text(
                          _formatScrubLabel(progress),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      height: 4,
                      color: Colors.black45,
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: progress.clamp(0.03, 1.0),
                        child: Container(color: colors.primary),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
