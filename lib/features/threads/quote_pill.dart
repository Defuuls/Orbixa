import 'dart:async';

import 'package:flutter/material.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/format.dart';
import '../../app/widgets/linkified_text.dart';

/// A tappable `>>123` link. Hovering shows the quoted post.
class QuotePill extends StatefulWidget {
  const QuotePill({
    super.key,
    required this.label,
    required this.onTap,
    this.targetPost,
    this.highlightKeywords = const <String>[],
  });

  final String label;
  final VoidCallback? onTap;
  final Post? targetPost;
  final List<String> highlightKeywords;

  @override
  State<QuotePill> createState() => _QuotePillState();
}

class _QuotePillState extends State<QuotePill> {
  OverlayEntry? _popoverEntry;
  Timer? _hideTimer;

  @override
  void dispose() {
    _hideTimer?.cancel();
    _removePopover();
    super.dispose();
  }

  void _removePopover() {
    _popoverEntry?.remove();
    _popoverEntry = null;
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 120), () {
      if (mounted) _removePopover();
    });
  }

  void _cancelHide() {
    _hideTimer?.cancel();
    _hideTimer = null;
  }

  void _showPopover() {
    final target = widget.targetPost;
    if (target == null || !mounted) return;
    _cancelHide();
    if (_popoverEntry != null) return;

    final overlay = Overlay.maybeOf(context);
    final renderBox = context.findRenderObject() as RenderBox?;
    if (overlay == null || renderBox == null || !renderBox.hasSize) return;

    final origin = renderBox.localToGlobal(Offset.zero);
    final size = renderBox.size;
    final screen = MediaQuery.sizeOf(context);
    const maxWidth = 360.0;
    final left = (origin.dx).clamp(
      12.0,
      (screen.width - maxWidth - 12.0).clamp(12.0, screen.width),
    );
    final showAbove = origin.dy + size.height + 220 > screen.height;
    final top = showAbove
        ? (origin.dy - 12).clamp(12.0, screen.height - 12.0)
        : (origin.dy + size.height + 6).clamp(12.0, screen.height - 12.0);

    _popoverEntry = OverlayEntry(
      builder: (ctx) {
        final colors = Theme.of(ctx).colorScheme;
        return Positioned(
          left: left,
          top: showAbove ? null : top,
          bottom: showAbove ? screen.height - top : null,
          child: MouseRegion(
            onEnter: (_) => _cancelHide(),
            onExit: (_) => _scheduleHide(),
            child: Material(
              elevation: 8,
              color: colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: colors.outline),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: maxWidth,
                  maxHeight: 240,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${target.author} • No.${target.postId}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(ctx).textTheme.labelMedium
                                    ?.copyWith(
                                      color: colors.primary,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ),
                            if (target.isOp)
                              Container(
                                margin: const EdgeInsets.only(left: 6),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.primary.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  'OP',
                                  style: Theme.of(ctx).textTheme.labelSmall
                                      ?.copyWith(
                                        color: colors.primary,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          formatPostTime(target.timestamp),
                          style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        if (target.commentText.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          LinkifiedText(
                            target.commentText,
                            maxLines: 6,
                            overflow: TextOverflow.ellipsis,
                            highlightKeywords: widget.highlightKeywords,
                            style: Theme.of(
                              ctx,
                            ).textTheme.bodySmall?.copyWith(height: 1.4),
                          ),
                        ] else if (target.attachments.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            target.attachments.first.fullFilename,
                            style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    overlay.insert(_popoverEntry!);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final enabled = widget.onTap != null;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: widget.targetPost != null ? (_) => _showPopover() : null,
      onExit: widget.targetPost != null ? (_) => _scheduleHide() : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () {
          _removePopover();
          widget.onTap?.call();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          child: Text(
            widget.label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: enabled ? colors.primary : colors.onSurfaceVariant,
              fontWeight: FontWeight.w500,
              fontSize: 13.5,
            ),
          ),
        ),
      ),
    );
  }
}
