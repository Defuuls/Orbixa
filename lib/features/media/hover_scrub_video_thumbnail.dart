import 'package:flutter/material.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'orbixa_cached_image.dart';

/// Static video thumbnail with an optional duration/position *preview* overlay.
///
/// On wide layouts, hover or horizontal drag moves a progress HUD over the
/// board thumb only — it does **not** seek the video or swap keyframe sprites.
/// On narrow layouts the preview is disabled so it does not fight catalog scroll.
class HoverScrubVideoThumbnail extends StatefulWidget {
  const HoverScrubVideoThumbnail({
    super.key,
    required this.attachment,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.onFailedChanged,
  });

  final Attachment attachment;
  final double? width;
  final double? height;
  final BoxFit fit;
  final ValueChanged<bool>? onFailedChanged;

  @override
  State<HoverScrubVideoThumbnail> createState() =>
      _HoverScrubVideoThumbnailState();
}

class _HoverScrubVideoThumbnailState extends State<HoverScrubVideoThumbnail> {
  static const double _wideLayoutMinWidth = 600;

  double? _scrubProgress;

  void _updateScrub(double localDx, double totalWidth) {
    if (totalWidth <= 0) return;
    final next = (localDx / totalWidth).clamp(0.0, 1.0);
    if (_scrubProgress != next) {
      setState(() => _scrubProgress = next);
    }
  }

  String _formatPreviewLabel(double progress) {
    final dur = widget.attachment.durationSeconds;
    if (dur != null && dur > 0) {
      final sec = (dur * progress).round();
      final total = dur.round();
      String fmt(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
      return '${fmt(sec)} / ${fmt(total)}';
    }
    // No duration metadata and no real keyframe strip — stay honest.
    return 'Preview';
  }

  @override
  Widget build(BuildContext context) {
    final thumbUrl =
        widget.attachment.thumbnailUrl ?? widget.attachment.mediaUrl;
    final colors = Theme.of(context).colorScheme;
    // Narrow phone/catalog layouts: no drag (fights scroll) and no hover HUD.
    final allowScrubPreview =
        MediaQuery.sizeOf(context).width >= _wideLayoutMinWidth;

    return LayoutBuilder(
      builder: (context, constraints) {
        final effectiveWidth = widget.width ?? constraints.maxWidth;
        final isScrubbing = _scrubProgress != null;
        final progress = _scrubProgress ?? 0.0;

        return MouseRegion(
          onHover: allowScrubPreview
              ? (event) => _updateScrub(event.localPosition.dx, effectiveWidth)
              : null,
          onExit: allowScrubPreview
              ? (_) {
                  if (_scrubProgress != null) {
                    setState(() => _scrubProgress = null);
                  }
                }
              : null,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: allowScrubPreview
                ? (details) =>
                      _updateScrub(details.localPosition.dx, effectiveWidth)
                : null,
            onHorizontalDragUpdate: allowScrubPreview
                ? (details) =>
                      _updateScrub(details.localPosition.dx, effectiveWidth)
                : null,
            onHorizontalDragEnd: allowScrubPreview
                ? (_) => setState(() => _scrubProgress = null)
                : null,
            onHorizontalDragCancel: allowScrubPreview
                ? () => setState(() => _scrubProgress = null)
                : null,
            child: Stack(
              fit: StackFit.expand,
              children: [
                OrbixaCachedImage(
                  url: thumbUrl,
                  fallbackUrl: null,
                  width: widget.width,
                  height: widget.height,
                  fit: widget.fit,
                  onFailedChanged: widget.onFailedChanged,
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
                          _formatPreviewLabel(progress),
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
