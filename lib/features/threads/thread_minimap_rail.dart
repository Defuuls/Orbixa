import 'package:flutter/material.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../media/orbixa_cached_image.dart';

/// Thin visual rail alongside [ThreadPane] marking image and video clusters.
/// Hovering (desktop) or dragging (mobile) displays a thumbnail preview and
/// jumps directly to the nearest media post.
class ThreadMinimapRail extends StatefulWidget {
  const ThreadMinimapRail({
    super.key,
    required this.posts,
    required this.onJumpToPostIndex,
  });

  final List<Post> posts;
  final void Function(int postIndex) onJumpToPostIndex;

  @override
  State<ThreadMinimapRail> createState() => _ThreadMinimapRailState();
}

class _ThreadMinimapRailState extends State<ThreadMinimapRail> {
  double? _hoverFraction;

  List<({int postIndex, Post post, Attachment attachment})> get _mediaEntries {
    final items = <({int postIndex, Post post, Attachment attachment})>[];
    for (var i = 0; i < widget.posts.length; i++) {
      final post = widget.posts[i];
      if (post.attachments.isNotEmpty) {
        items.add((
          postIndex: i,
          post: post,
          attachment: post.attachments.first,
        ));
      }
    }
    return items;
  }

  ({int postIndex, Post post, Attachment attachment})? _nearestEntry(
    double fraction,
  ) {
    final total = widget.posts.length;
    if (total == 0 || _mediaEntries.isEmpty) return null;
    final targetIndex = (fraction.clamp(0.0, 1.0) * (total - 1)).round();
    var best = _mediaEntries.first;
    var bestDist = (best.postIndex - targetIndex).abs();
    for (final entry in _mediaEntries) {
      final d = (entry.postIndex - targetIndex).abs();
      if (d < bestDist) {
        best = entry;
        bestDist = d;
      }
    }
    return best;
  }

  void _handlePointer(double dy, double height) {
    if (height <= 0) return;
    final frac = (dy / height).clamp(0.0, 1.0);
    setState(() => _hoverFraction = frac);
  }

  void _jumpAt(double dy, double height) {
    if (height <= 0) return;
    final frac = (dy / height).clamp(0.0, 1.0);
    final nearest = _nearestEntry(frac);
    if (nearest != null) {
      widget.onJumpToPostIndex(nearest.postIndex);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = _mediaEntries;
    if (widget.posts.isEmpty || entries.isEmpty) {
      return const SizedBox.shrink();
    }
    final colors = Theme.of(context).colorScheme;
    final total = widget.posts.length;

    // The thread body draws under the floating tab bar. Keep the rail above it.
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SizedBox(
        width: 24,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final railHeight = constraints.maxHeight;
            final trackHeight = (railHeight - 16).clamp(0.0, railHeight);
            final preview = _hoverFraction != null
                ? _nearestEntry(_hoverFraction!)
                : null;

            return Stack(
              clipBehavior: Clip.none,
              children: [
                Align(
                  alignment: Alignment.center,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    onHover: (event) =>
                        _handlePointer(event.localPosition.dy, trackHeight),
                    onExit: (_) => setState(() => _hoverFraction = null),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (details) =>
                          _jumpAt(details.localPosition.dy, trackHeight),
                      onVerticalDragStart: (details) {
                        _handlePointer(details.localPosition.dy, trackHeight);
                        _jumpAt(details.localPosition.dy, trackHeight);
                      },
                      onVerticalDragUpdate: (details) {
                        _handlePointer(details.localPosition.dy, trackHeight);
                        _jumpAt(details.localPosition.dy, trackHeight);
                      },
                      onVerticalDragEnd: (_) =>
                          setState(() => _hoverFraction = null),
                      child: Container(
                        key: const ValueKey('thread_minimap_track'),
                        width: 20,
                        height: trackHeight,
                        margin: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerHighest.withValues(
                            alpha: 0.45,
                          ),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Stack(
                          children: entries.map((entry) {
                            final frac = total <= 1
                                ? 0.5
                                : entry.postIndex / (total - 1);
                            final isVideo =
                                entry.attachment.mediaKind == MediaKind.video;
                            final top = (frac * (trackHeight - 8)).clamp(
                              2.0,
                              (trackHeight - 8).clamp(2.0, double.infinity),
                            );
                            return Positioned(
                              top: top,
                              left: 4,
                              right: 4,
                              child: Container(
                                height: 4,
                                decoration: BoxDecoration(
                                  color: isVideo
                                      ? colors.tertiary
                                      : colors.primary.withValues(alpha: 0.85),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                  ),
                ),
                if (preview != null && _hoverFraction != null)
                  Positioned(
                    right: 28,
                    top: (_hoverFraction! * (trackHeight - 104)).clamp(
                      8.0,
                      (trackHeight - 104).clamp(8.0, double.infinity),
                    ),
                    child: IgnorePointer(
                      child: Material(
                        elevation: 6,
                        borderRadius: BorderRadius.circular(10),
                        color: colors.surfaceContainerHigh,
                        child: Container(
                          width: 112,
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: colors.outlineVariant),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: SizedBox(
                                  width: 100,
                                  height: 68,
                                  child: OrbixaCachedImage(
                                    url:
                                        preview.attachment.thumbnailUrl ??
                                        preview.attachment.mediaUrl,
                                    fallbackUrl: preview.attachment.mediaUrl,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'No.${preview.post.postId}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
