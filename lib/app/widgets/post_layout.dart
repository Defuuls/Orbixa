import 'package:flutter/material.dart';

import '../format.dart';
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

  static const double _gap = 12;

  @override
  Widget build(BuildContext context) {
    final note = this.note;
    final body = [...children, ?actions];
    return Padding(
      // Buttons in the action bar bring their own space below.
      padding: EdgeInsets.fromLTRB(16, 12, 16, actions == null ? 12 : 2),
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
    this.isBookmarked = false,
    this.onBookmark,
    this.onShare,
  });

  final int? replies;
  final String? repliesTooltip;

  /// Without it the number of replies is only shown.
  final VoidCallback? onReplies;
  final bool isShowingReplies;
  final int? media;
  final bool isBookmarked;
  final VoidCallback? onBookmark;
  final VoidCallback? onShare;

  /// Whether there is anything to show.
  bool get isEmpty =>
      replies == null && media == null && onBookmark == null && onShare == null;

  static const double _height = 40;

  /// Keeps the counts in line from one post to the next.
  static const double _countWidth = 76;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final replies = this.replies;
    final media = this.media;
    return SizedBox(
      height: _height,
      child: Row(
        children: [
          Expanded(
            // Cuts the counts off rather than overflowing in a narrow pane.
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              child: Row(
                children: [
                  _slot(
                    replies == null
                        ? null
                        : _Count(
                            icon: Icons.chat_bubble_outline_rounded,
                            count: replies,
                            label: replies == 1 ? 'reply' : 'replies',
                            tooltip: repliesTooltip,
                            color: isShowingReplies
                                ? colors.primary
                                : colors.onSurfaceVariant,
                            onTap: onReplies,
                          ),
                  ),
                  _slot(
                    media == null
                        ? null
                        : _Count(
                            icon: Icons.image_outlined,
                            count: media,
                            label: 'media',
                            color: colors.onSurfaceVariant,
                          ),
                  ),
                ],
              ),
            ),
          ),
          if (onBookmark != null)
            _button(
              icon: isBookmarked
                  ? Icons.bookmark_rounded
                  : Icons.bookmark_border_rounded,
              tooltip: isBookmarked ? 'Remove bookmark' : 'Bookmark',
              color: isBookmarked ? colors.primary : colors.onSurfaceVariant,
              onPressed: onBookmark!,
            ),
          if (onShare != null)
            _button(
              icon: Icons.ios_share_rounded,
              tooltip: 'Share link',
              color: colors.onSurfaceVariant,
              onPressed: onShare!,
            ),
        ],
      ),
    );
  }

  Widget _slot(Widget? count) => ConstrainedBox(
    constraints: const BoxConstraints(
      minWidth: _countWidth,
      minHeight: _height,
    ),
    child: count,
  );

  Widget _button({
    required IconData icon,
    required String tooltip,
    required Color color,
    required VoidCallback onPressed,
  }) => IconButton(
    icon: Icon(icon, size: 19, color: color),
    tooltip: tooltip,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: _height, height: _height),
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
    this.tooltip,
    this.onTap,
  });

  final IconData icon;
  final int count;

  /// What is counted, for screen readers.
  final String label;
  final Color color;
  final String? tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 17, color: color),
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
    );
    if (onTap == null) return content;
    return Tooltip(
      message: tooltip ?? '',
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: content,
        ),
      ),
    );
  }
}

/// `· 3h` after a name. Hold or point at it for the full date.
class PostAge extends StatelessWidget {
  const PostAge(this.time, {super.key});

  final DateTime time;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: formatPostTime(time),
    child: Text(
      '· ${formatShortAge(time)}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontSize: 14,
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
    width: 36,
    height: 24,
    child: PopupMenuButton<VoidCallback>(
      icon: Icon(
        Icons.more_horiz_rounded,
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
