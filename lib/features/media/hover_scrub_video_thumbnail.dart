import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/providers.dart';
import 'hover_scrub_frame_cache.dart';
import 'orbixa_cached_image.dart';
import 'stealth_image_wrapper.dart';

/// Video thumbnail that scrubs real keyframe stills on hover (wide layouts).
///
/// On first hover/drag, Orbixa lazily seeks the media with media_kit, captures
/// a short JPEG strip, and caches it. Until frames exist the HUD stays honest
/// (duration preview or "Preview") — never a fake "Keyframe n/10". Narrow
/// layouts keep scrub disabled so it does not fight catalog scroll.
class HoverScrubVideoThumbnail extends ConsumerStatefulWidget {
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
  ConsumerState<HoverScrubVideoThumbnail> createState() =>
      _HoverScrubVideoThumbnailState();
}

class _HoverScrubVideoThumbnailState
    extends ConsumerState<HoverScrubVideoThumbnail> {
  static const double _wideLayoutMinWidth = 600;

  double? _scrubProgress;
  ScrubFrameStrip? _strip;
  bool _loadingFrames = false;
  bool _requestFailed = false;
  int _requestEpoch = 0;

  @override
  void didUpdateWidget(covariant HoverScrubVideoThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.attachment.mediaUrl != widget.attachment.mediaUrl) {
      _requestEpoch++;
      _strip = null;
      _loadingFrames = false;
      _requestFailed = false;
      _scrubProgress = null;
    }
  }

  void _updateScrub(double localDx, double totalWidth) {
    if (totalWidth <= 0) return;
    final next = (localDx / totalWidth).clamp(0.0, 1.0);
    if (_scrubProgress != next) {
      setState(() => _scrubProgress = next);
    }
    _ensureFrames();
  }

  void _ensureFrames() {
    if (_loadingFrames || _requestFailed) return;
    final cached = ref
        .read(hoverScrubFrameCacheProvider)
        .peek(widget.attachment.mediaUrl);
    if (cached != null && cached.complete) {
      if (!identical(_strip, cached)) {
        setState(() => _strip = cached);
      }
      return;
    }
    if (cached != null && cached.hasFrames && _strip == null) {
      setState(() => _strip = cached);
    }

    final epoch = ++_requestEpoch;
    setState(() => _loadingFrames = true);
    unawaited(() async {
      final strip = await ref
          .read(hoverScrubFrameCacheProvider)
          .ensureFrames(
            widget.attachment,
            onPartial: (partial) {
              if (!mounted || epoch != _requestEpoch) return;
              setState(() => _strip = partial);
            },
          );
      if (!mounted || epoch != _requestEpoch) return;
      setState(() {
        _loadingFrames = false;
        if (strip != null && strip.hasFrames) {
          _strip = strip;
          _requestFailed = false;
        } else if (_strip == null || !_strip!.hasFrames) {
          _requestFailed = true;
        }
      });
    }());
  }

  String _formatPreviewLabel(double progress, ScrubFrameStrip? strip) {
    // Only claim keyframes when real stills exist — never while loading.
    if (strip != null && strip.hasFrames) {
      return 'Keyframe ${strip.keyframeIndex(progress)}/${strip.frameCount}';
    }
    final dur = widget.attachment.durationSeconds;
    if (dur != null && dur > 0) {
      final sec = (dur * progress).round();
      final total = dur.round();
      String fmt(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
      return '${fmt(sec)} / ${fmt(total)}';
    }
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

    // Rebuild when the shared strip cache updates (partial → complete).
    final peeked = ref
        .watch(hoverScrubFrameCacheProvider)
        .peek(widget.attachment.mediaUrl);
    final strip = (peeked != null && peeked.hasFrames) ? peeked : _strip;

    final preview = LayoutBuilder(
      builder: (context, constraints) {
        final effectiveWidth = widget.width ?? constraints.maxWidth;
        final isScrubbing = _scrubProgress != null;
        final progress = _scrubProgress ?? 0.0;
        final scrubFrame = isScrubbing ? strip?.frameAt(progress) : null;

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
                if (scrubFrame != null)
                  Image.memory(
                    scrubFrame,
                    width: widget.width,
                    height: widget.height,
                    fit: widget.fit,
                    gaplessPlayback: true,
                    filterQuality: FilterQuality.low,
                  )
                else
                  OrbixaCachedImage(
                    url: thumbUrl,
                    fallbackUrl: null,
                    width: widget.width,
                    height: widget.height,
                    fit: widget.fit,
                    onFailedChanged: widget.onFailedChanged,
                    // The whole preview is blurred below, frames included.
                    blurInStealth: false,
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
                          _formatPreviewLabel(progress, strip),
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
    return StealthImageWrapper(
      key: ValueKey(widget.attachment.mediaUrl),
      child: preview,
    );
  }
}
