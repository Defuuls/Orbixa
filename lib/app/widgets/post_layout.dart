import 'package:flutter/material.dart';

import '../format.dart';
import '../orbixa_icons.dart';
import 'orbixa_avatar.dart';

/// Where the parts of a post go, in feeds and in threads alike.
class PostLayout extends StatelessWidget {
  const PostLayout({
    super.key,
    this.note,
    required this.avatar,
    required this.header,
    required this.children,
    this.actions,
    this.isWide = false,
    this.compact = false,
    this.showChainLine = false,
  });

  /// Small line above the post, such as "Sticky".
  final Widget? note;
  final OrbixaAvatar avatar;
  final Widget header;
  final List<Widget> children;

  /// Usually a [PostActionBar].
  final Widget? actions;

  /// Puts the text and pictures below the avatar at full width, for the post
  /// that a thread is about.
  final bool isWide;

  /// Tighter vertical padding for compact reading density.
  final bool compact;

  /// Draws a thin vertical thread-connector line below the avatar.
  final bool showChainLine;

  static const double _gap = 12;

  @override
  Widget build(BuildContext context) {
    final note = this.note;
    final body = [...children, ?actions];
    final topPad = compact ? 8.0 : 12.0;
    final bottomPad = actions == null ? topPad : 2.0;
    final content = Padding(
      // Buttons in the action bar bring their own space below.
      padding: EdgeInsets.fromLTRB(16, topPad, 16, bottomPad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(
                left: OrbixaAvatar.size + _gap,
                bottom: 4,
              ),
              child: note,
            ),
          Row(
            crossAxisAlignment: isWide
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(child: avatar),
              const SizedBox(width: _gap),
              Expanded(
                child: isWide
                    ? header
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [header, ...body],
                      ),
              ),
            ],
          ),
          if (isWide) ...body,
        ],
      ),
    );
    if (!showChainLine) return content;
    return Stack(
      children: [
        Positioned(
          left: 16 + OrbixaAvatar.size / 2 - 1,
          top: topPad + OrbixaAvatar.size + 4,
          bottom: 0,
          width: 2,
          child: ColoredBox(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        content,
      ],
    );
  }
}

/// Replies, media, bookmark and share under a post. There is no like or repost,
/// because Orbixa only reads.
///
/// A count is left out when it is null, and a button when it has no callback.
class PostActionBar extends StatelessWidget {
  const PostActionBar({
    super.key,
    this.replies,
    this.repliesTooltip,
    this.onReplies,
    this.isShowingReplies = false,
    this.media,
    this.mediaTooltip,
    this.onMedia,
    this.isBookmarked = false,
    this.onBookmark,
    this.onShare,
    this.onDownload,
    this.spread = true,
  });

  final int? replies;
  final String? repliesTooltip;

  /// Without it the number of replies is only shown.
  final VoidCallback? onReplies;
  final bool isShowingReplies;
  final int? media;
  final String? mediaTooltip;
  final VoidCallback? onMedia;
  final bool isBookmarked;
  final VoidCallback? onBookmark;
  final VoidCallback? onShare;
  final VoidCallback? onDownload;

  /// Spreads the actions across the row. A reply keeps them together on the
  /// left, in the same order as the opening post.
  final bool spread;

  /// Whether there is anything to show.
  bool get isEmpty =>
      replies == null &&
      (media == null || media == 0) &&
      onBookmark == null &&
      onShare == null &&
      onDownload == null;

  static const double _height = 40;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final replies = this.replies;
    final media = (this.media != null && this.media! > 0) ? this.media : null;
    return SizedBox(
      height: _height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final itemCount =
              (replies != null ? 1 : 0) +
              (media != null ? 1 : 0) +
              (onBookmark != null ? 1 : 0) +
              (onShare != null ? 1 : 0) +
              (onDownload != null ? 1 : 0);
          if (itemCount == 0) return const SizedBox.shrink();
          final textScale = MediaQuery.textScalerOf(context).scale(1);
          final showCount =
              constraints.maxWidth >= itemCount * 48 && textScale <= 1.6;
          final buttonSize = constraints.maxWidth < itemCount * _height
              ? (constraints.maxWidth / itemCount).floorToDouble().clamp(
                  20.0,
                  _height,
                )
              : _height;

          final items = <Widget>[
            if (replies != null)
              _Count(
                icon: OrbixaIcons.replies,
                count: replies,
                label: replies == 1 ? 'reply' : 'replies',
                tooltip: repliesTooltip,
                color: isShowingReplies
                    ? colors.primary
                    : colors.onSurfaceVariant,
                showCount: showCount && replies > 0,
                onTap: onReplies,
              ),
            if (media != null)
              _Count(
                icon: OrbixaIcons.image,
                count: media,
                label: 'media',
                tooltip: mediaTooltip,
                color: colors.onSurfaceVariant,
                showCount: showCount,
                onTap: onMedia,
              ),
            if (onBookmark != null)
              _button(
                icon: isBookmarked
                    ? OrbixaIcons.bookmarkFilled
                    : OrbixaIcons.bookmark,
                tooltip: isBookmarked ? 'Remove bookmark' : 'Bookmark',
                color: isBookmarked ? colors.primary : colors.onSurfaceVariant,
                size: buttonSize,
                onPressed: onBookmark!,
              ),
            if (onShare != null)
              _button(
                icon: OrbixaIcons.share,
                tooltip: 'Share link',
                color: colors.onSurfaceVariant,
                size: buttonSize,
                onPressed: onShare!,
              ),
            if (onDownload != null)
              _button(
                icon: OrbixaIcons.download,
                tooltip: 'Download',
                color: colors.onSurfaceVariant,
                size: buttonSize,
                onPressed: onDownload!,
              ),
          ];

          return Row(
            mainAxisAlignment: spread && items.length > 1
                ? MainAxisAlignment.spaceBetween
                : MainAxisAlignment.start,
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (!spread && i > 0) const SizedBox(width: 8),
                items[i],
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _button({
    required IconData icon,
    required String tooltip,
    required Color color,
    required double size,
    required VoidCallback onPressed,
  }) => IconButton(
    icon: Icon(icon, size: size < 32 ? 17 : 19, color: color),
    tooltip: tooltip,
    padding: EdgeInsets.zero,
    constraints: BoxConstraints.tightFor(width: size, height: _height),
    style: IconButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: const CircleBorder(),
    ),
    onPressed: onPressed,
  );
}

class _Count extends StatelessWidget {
  const _Count({
    required this.icon,
    required this.count,
    required this.label,
    required this.color,
    this.showCount = true,
    this.tooltip,
    this.onTap,
  });

  final IconData icon;
  final int count;

  /// What is counted, for screen readers.
  final String label;
  final Color color;
  final bool showCount;
  final String? tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showCount)
          Icon(icon, size: 17, color: color)
        else
          Semantics(
            label: '$count $label',
            child: Icon(icon, size: 17, color: color),
          ),
        if (showCount) ...[
          const SizedBox(width: 5),
          Text(
            '$count',
            semanticsLabel: '$count $label',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: color,
              fontSize: 13,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
    if (onTap == null) return Semantics(container: true, child: content);
    return Tooltip(
      message: tooltip ?? '',
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: showCount ? 4 : 2,
            vertical: 6,
          ),
          child: content,
        ),
      ),
    );
  }
}

/// `· 3h` after a name. Hold or point at it for the full date.
class PostAge extends StatelessWidget {
  const PostAge(this.time, {super.key, this.style});

  final DateTime time;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: formatPostTime(time),
    child: Text(
      '· ${formatShortAge(time)}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: (style ?? Theme.of(context).textTheme.bodySmall)?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

/// The three dots at the end of a post's first line. Each item's value is what
/// choosing it does.
class PostMenuButton extends StatelessWidget {
  const PostMenuButton({super.key, required this.tooltip, required this.items});

  final String tooltip;
  final List<PopupMenuEntry<VoidCallback>> items;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 28,
    height: 24,
    child: PopupMenuButton<VoidCallback>(
      icon: Icon(
        OrbixaIcons.more,
        size: 20,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      onSelected: (action) => action(),
      itemBuilder: (_) => items,
    ),
  );
}

/// Unified floating confirmation bar for reader actions, with optional Undo.
void showOrbixaSnackBar(
  BuildContext context,
  String message, {
  String? undoLabel,
  VoidCallback? onUndo,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
        content: Text(message),
        action: undoLabel != null && onUndo != null
            ? SnackBarAction(label: undoLabel, onPressed: onUndo)
            : null,
      ),
    );
}
