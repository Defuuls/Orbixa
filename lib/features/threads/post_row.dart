import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/format.dart';
import '../../app/providers.dart';
import '../../app/widgets/orbixa_avatar.dart';
import '../../app/widgets/post_layout.dart';
import 'comment_span.dart';
import 'post_media.dart';
import 'quote_pill.dart';
import 'seen_media.dart';
import 'thread_view.dart';

/// What a post can ask the thread page to do.
class PostRowActions {
  const PostRowActions({
    required this.onPreview,
    required this.onJump,
    required this.onOpenMedia,
    required this.onThumbnailFailed,
    required this.onToggleChain,
    required this.onToggleBookmark,
    required this.onShare,
  });

  /// Shows a quoted post without leaving the current one.
  final void Function(Post post) onPreview;
  final void Function(Post post) onJump;
  final void Function(Attachment attachment) onOpenMedia;
  final void Function(Attachment attachment, bool failed) onThumbnailFailed;

  /// Lists only a post and the replies below it, or everything again.
  final void Function(Post post) onToggleChain;

  /// Bookmarks the whole thread. Single posts can't be bookmarked.
  final VoidCallback onToggleBookmark;

  /// Null when the thread has no known web address.
  final void Function(Post post)? onShare;
}

/// One post of a thread: author line, quotes, text, media and replies.
class PostRow extends StatelessWidget {
  const PostRow({
    super.key,
    required this.post,
    required this.view,
    required this.seenMedia,
    required this.mediaCount,
    required this.highlightedKeywords,
    required this.thumbnailGeneration,
    required this.isFocused,
    required this.isChainRoot,
    required this.isBookmarked,
    required this.actions,
  });

  final Post post;
  final ThreadView view;
  final SeenMedia seenMedia;

  /// Attachments in the listed posts, shown under the first post.
  final int mediaCount;
  final List<String> highlightedKeywords;

  /// Goes up when failed thumbnails should load again.
  final int thumbnailGeneration;

  /// Selected with the keyboard.
  final bool isFocused;
  final bool isChainRoot;

  /// Whether the thread is bookmarked, shown on the first post.
  final bool isBookmarked;
  final PostRowActions actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final subject = post.subject?.trim() ?? '';
    final replies = view.repliesTo[post.postId] ?? const <String>[];

    final onShare = actions.onShare;
    final actionBar = PostActionBar(
      replies: replies.isEmpty ? null : replies.length,
      repliesTooltip: isChainRoot ? 'Show all posts' : 'Isolate reply chain',
      onReplies: () => actions.onToggleChain(post),
      isShowingReplies: isChainRoot,
      // The first post lists the media of the whole thread above.
      media: post.isOp || post.attachments.isEmpty
          ? null
          : post.attachments.length,
      isBookmarked: isBookmarked,
      onBookmark: post.isOp ? actions.onToggleBookmark : null,
      onShare: onShare == null ? null : () => onShare(post),
    );

    final hasAppBar =
        (Scaffold.maybeOf(context)?.hasAppBar ?? false) &&
        MediaQuery.sizeOf(context).width < 600;
    final trimmedComment = post.commentText.trim();
    final showSubject =
        subject.isNotEmpty &&
        (!post.isOp ||
            !hasAppBar ||
            (trimmedComment.isNotEmpty && !trimmedComment.startsWith(subject)));

    final row = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: isFocused
          ? BoxDecoration(
              color: colors.onSurface.withValues(alpha: 0.04),
              border: Border(left: BorderSide(color: colors.primary, width: 3)),
            )
          : const BoxDecoration(),
      child: PostLayout(
        avatar: OrbixaAvatar.poster(post.posterId),
        header: _PostAuthorLine(post: post),
        isWide: post.isOp,
        actions: actionBar.isEmpty
            ? null
            : post.isOp
            ? DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: colors.outlineVariant)),
                ),
                child: actionBar,
              )
            : actionBar,
        children: [
          if (showSubject) ...[
            SizedBox(height: post.isOp ? 12 : 2),
            Text(
              subject,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (post.replyToIds.isNotEmpty) ...[
            const SizedBox(height: 2),
            _quotePills(post.replyToIds),
          ],
          if (post.commentText.isNotEmpty) ...[
            const SizedBox(height: 4),
            SelectableText.rich(
              buildCommentSpan(
                context,
                post.commentText,
                view.postById,
                actions.onJump,
                highlightKeywords: highlightedKeywords,
                isOp: post.isOp,
              ),
            ),
          ],
          if (post.attachments.isNotEmpty) ...[
            const SizedBox(height: 10),
            _media(),
          ],
          if (post.isOp) ...[
            const SizedBox(height: 12),
            Text(
              '${formatPostTime(post.timestamp)} · /${view.thread.boardId}/ · No.${post.postId}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            _ThreadCounts(
              replies: view.thread.posts.isEmpty
                  ? 0
                  : view.thread.posts.length - 1,
              media: mediaCount,
            ),
          ],
        ],
      ),
    );
    return view.dimmedPostIds.contains(post.postId)
        ? Opacity(opacity: 0.45, child: row)
        : row;
  }

  Widget _quotePills(List<String> postIds) => Wrap(
    spacing: 8,
    runSpacing: 2,
    children: [for (final id in postIds) _quotePill(id)],
  );

  Widget _quotePill(String postId) {
    final target = view.postById[postId];
    return QuotePill(
      label: '>>$postId',
      targetPost: target,
      highlightKeywords: highlightedKeywords,
      onTap: target == null ? null : () => actions.onPreview(target),
    );
  }

  /// One large picture, a collage of up to four, or a wrapped list of tiles.
  Widget _media() {
    Key keyFor(Attachment attachment) =>
        ValueKey('thumb-$thumbnailGeneration-${attachmentKey(attachment)}');

    Widget tile(Attachment attachment, {bool fullWidth = false}) =>
        PostAttachmentTile(
          key: keyFor(attachment),
          attachment: attachment,
          fullWidth: fullWidth,
          size: 160,
          isDuplicate: view.isDuplicate(attachment),
          otherThreadMatches: seenMedia.otherThreads(attachment),
          onFailedChanged: (failed) =>
              actions.onThumbnailFailed(attachment, failed),
          onTap: () => actions.onOpenMedia(attachment),
        );

    final attachments = post.attachments;
    if (attachments.length == 1) {
      return tile(attachments.single, fullWidth: true);
    }
    if (attachments.length <= 4) {
      return PostMediaCollage(
        attachments: attachments,
        isDuplicateFor: view.isDuplicate,
        keyFor: keyFor,
        onFailedChanged: actions.onThumbnailFailed,
        onTapAttachment: actions.onOpenMedia,
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [for (final attachment in attachments) tile(attachment)],
    );
  }
}

class _PostAuthorLine extends ConsumerWidget {
  const _PostAuthorLine({required this.post});

  final Post post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final detail = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final tripcode = post.tripcode ?? '';
    final posterId = post.posterId ?? '';

    final identitySpan = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: post.author,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: colors.onSurface,
            ),
          ),
          if (post.isOp)
            TextSpan(
              text: ' OP',
              style: TextStyle(
                color: colors.primary,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          if (tripcode.isNotEmpty) TextSpan(text: ' $tripcode', style: detail),
          if (posterId.isNotEmpty)
            TextSpan(text: ' ID:$posterId', style: detail),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final ageWidget = PostAge(post.timestamp);
    final postNumberWidget = Text(
      'No.${post.postId}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: detail?.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );

    return Row(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 150) {
                return Row(
                  children: [
                    Flexible(flex: 3, child: identitySpan),
                    const SizedBox(width: 4),
                    Flexible(child: ageWidget),
                    const SizedBox(width: 4),
                    Flexible(flex: 2, child: postNumberWidget),
                  ],
                );
              }
              return Row(
                children: [
                  Flexible(child: identitySpan),
                  const SizedBox(width: 4),
                  ageWidget,
                  const SizedBox(width: 4),
                  postNumberWidget,
                ],
              );
            },
          ),
        ),
        PostMenuButton(
          tooltip: 'Post options',
          items: [
            if (posterId.isNotEmpty)
              PopupMenuItem(
                value: () => _mute(
                  context,
                  ref,
                  posterId,
                  message: 'Muted poster ID: $posterId',
                ),
                child: Text('Mute Poster ID ($posterId)'),
              ),
            PopupMenuItem(
              value: () => _askKeyword(context, ref),
              child: const Text('Mute Keyword from Post...'),
            ),
          ],
        ),
      ],
    );
  }

  void _mute(
    BuildContext context,
    WidgetRef ref,
    String keyword, {
    required String message,
  }) {
    final muted = ref.read(mutedKeywordsProvider);
    if (!muted.contains(keyword)) {
      ref.read(mutedKeywordsProvider.notifier).state = [...muted, keyword];
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _askKeyword(BuildContext context, WidgetRef ref) async {
    var typed = '';
    final entered = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mute Keyword'),
        content: TextField(
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Keyword',
            hintText: 'Enter keyword to mute',
          ),
          onChanged: (value) => typed = value,
          onSubmitted: (value) => Navigator.pop(ctx, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, typed),
            child: const Text('Mute'),
          ),
        ],
      ),
    );
    final keyword = entered?.trim() ?? '';
    if (keyword.isEmpty || !context.mounted) return;
    _mute(context, ref, keyword, message: 'Muted keyword: $keyword');
  }
}

/// "142 Replies  31 Media", under the first post.
class _ThreadCounts extends StatelessWidget {
  const _ThreadCounts({required this.replies, required this.media});

  final int replies;
  final int media;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    Widget count(int value, String label) => Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$value',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: colors.onSurface,
              fontSize: 14,
            ),
          ),
          TextSpan(
            text: ' $label',
            style: TextStyle(color: colors.onSurfaceVariant, fontSize: 14),
          ),
        ],
      ),
    );

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: Wrap(
        spacing: 16,
        runSpacing: 4,
        children: [count(replies, 'Replies'), count(media, 'Media')],
      ),
    );
  }
}

/// Line above the first post that arrived after the last visit.
class NewSinceLastVisit extends StatelessWidget {
  const NewSinceLastVisit({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final line = Expanded(
      child: Divider(color: primary.withValues(alpha: 0.5)),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          line,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              'New since last visit',
              style: theme.textTheme.labelSmall?.copyWith(
                color: primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          line,
        ],
      ),
    );
  }
}
