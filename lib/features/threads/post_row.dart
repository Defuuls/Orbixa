import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/providers.dart';
import 'comment_span.dart';
import 'post_media.dart';
import 'quote_pill.dart';
import 'seen_media.dart';
import 'thread_format.dart';
import 'thread_view.dart';

/// What a post can ask the thread page to do.
class PostRowActions {
  const PostRowActions({
    required this.onPreview,
    required this.onJump,
    required this.onOpenMedia,
    required this.onThumbnailFailed,
    required this.onToggleChain,
  });

  /// Shows a quoted post without leaving the current one.
  final void Function(Post post) onPreview;
  final void Function(Post post) onJump;
  final void Function(Attachment attachment) onOpenMedia;
  final void Function(Attachment attachment, bool failed) onThumbnailFailed;

  /// Lists only a post and the replies below it, or everything again.
  final void Function(Post post) onToggleChain;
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
  final PostRowActions actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final subject = post.subject?.trim() ?? '';
    final replies = view.repliesTo[post.postId] ?? const <String>[];

    final row = Container(
      decoration: isFocused
          ? BoxDecoration(
              color: colors.onSurface.withValues(alpha: 0.04),
              border: Border(left: BorderSide(color: colors.primary, width: 3)),
            )
          : null,
      padding: EdgeInsets.fromLTRB(isFocused ? 13 : 16, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (subject.isNotEmpty) ...[
            Text(
              subject,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
          ],
          _PostAuthorLine(post: post),
          if (post.replyToIds.isNotEmpty) ...[
            const SizedBox(height: 2),
            Wrap(
              spacing: 8,
              runSpacing: 2,
              children: [for (final id in post.replyToIds) _quotePill(id)],
            ),
          ],
          if (post.commentText.isNotEmpty) ...[
            const SizedBox(height: 6),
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
          if (replies.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _ReplyCountButton(
                  count: replies.length,
                  isActive: isChainRoot,
                  onTap: () => actions.onToggleChain(post),
                ),
                for (final id in replies) _quotePill(id),
              ],
            ),
          ],
        ],
      ),
    );
    return view.dimmedPostIds.contains(post.postId)
        ? Opacity(opacity: 0.45, child: row)
        : row;
  }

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

    return Row(
      children: [
        Expanded(
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 2,
            children: [
              Text(
                post.author,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurface,
                ),
              ),
              if (post.isOp)
                Text(
                  'OP',
                  style: TextStyle(
                    color: colors.primary,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              if (tripcode.isNotEmpty)
                Text(
                  tripcode,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: detail,
                ),
              if (posterId.isNotEmpty) Text('ID:$posterId', style: detail),
              Text(
                'No.${post.postId}',
                style: detail?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text('· ${formatPostTime(post.timestamp)}', style: detail),
            ],
          ),
        ),
        PopupMenuButton<VoidCallback>(
          icon: Icon(
            Icons.more_horiz_rounded,
            size: 18,
            color: colors.onSurfaceVariant,
          ),
          tooltip: 'Post options',
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
          onSelected: (action) => action(),
          itemBuilder: (_) => [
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

/// "3 replies". Tapping lists only this post and the replies below it.
class _ReplyCountButton extends StatelessWidget {
  const _ReplyCountButton({
    required this.count,
    required this.isActive,
    required this.onTap,
  });

  final int count;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = isActive
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Tooltip(
        message: isActive ? 'Show all posts' : 'Isolate reply chain',
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.chat_bubble_outline_rounded, size: 14, color: color),
              const SizedBox(width: 4),
              Text(
                '$count ${count == 1 ? 'reply' : 'replies'}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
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
