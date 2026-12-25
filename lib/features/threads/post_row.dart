import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    required this.onDownload,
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

  /// Downloads the attachments of this post.
  final void Function(Post post)? onDownload;
}

/// One post of a thread: author line, quotes, text, media and replies.
class PostRow extends ConsumerWidget {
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
    this.showChainLine = false,
    required this.isBookmarked,
    this.showOpSubject = true,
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
  final bool showChainLine;

  /// Whether the thread is bookmarked, shown on the first post.
  final bool isBookmarked;

  /// Whether to show the opening post subject heading (hidden on phone when AppBar already shows it).
  final bool showOpSubject;
  final PostRowActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final compact = ref.watch(postSpacingModeProvider) == 'compact';
    final readingScale = ref.watch(readingTextScaleProvider);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final subject = post.subject?.trim() ?? '';
    final replies = view.repliesTo[post.postId] ?? const <String>[];
    final extraQuotes = post.replyToIds
        .where(
          (id) => !RegExp(
            r'>>' + RegExp.escape(id) + r'(?!\d)',
          ).hasMatch(post.commentText),
        )
        .toList();

    final onShare = actions.onShare;
    final opReplyCount = view.thread.posts.length > 1
        ? view.thread.posts.length - 1
        : (replies.isEmpty ? null : replies.length);
    final actionBar = PostActionBar(
      replies: post.isOp
          ? opReplyCount
          : (replies.isEmpty ? null : replies.length),
      repliesTooltip: isChainRoot ? 'Show all posts' : 'Isolate reply chain',
      onReplies: () => actions.onToggleChain(post),
      isShowingReplies: isChainRoot,
      media: post.isOp
          ? (mediaCount > 0 ? mediaCount : null)
          : (post.attachments.isEmpty ? null : post.attachments.length),
      isBookmarked: isBookmarked,
      onBookmark: post.isOp ? actions.onToggleBookmark : null,
      onShare: onShare == null ? null : () => onShare(post),
      onDownload: post.attachments.isEmpty || actions.onDownload == null
          ? null
          : () => actions.onDownload!(post),
      spread: post.isOp,
    );

    final showSubject = subject.isNotEmpty && (!post.isOp || showOpSubject);

    final row = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: isFocused
          ? BoxDecoration(
              color: colors.onSurface.withValues(alpha: 0.04),
              border: Border(left: BorderSide(color: colors.primary, width: 3)),
            )
          : const BoxDecoration(),
      child: PostLayout(
        avatar: OrbixaAvatar.poster(
          post.posterId,
          sourceId: post.sourceId,
          boardId: post.boardId,
        ),
        header: _PostAuthorLine(
          post: post,
          onCopyLink: onShare == null ? null : () => onShare(post),
        ),
        isWide: post.isOp,
        compact: compact,
        showChainLine: showChainLine,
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
            SizedBox(height: post.isOp ? (compact ? 8 : 12) : 2),
            Text(
              subject,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (extraQuotes.isNotEmpty) ...[
            const SizedBox(height: 2),
            _quotePills(extraQuotes),
          ],
          if (post.commentText.isNotEmpty) ...[
            const SizedBox(height: 4),
            Builder(
              builder: (context) {
                final span = buildCommentSpan(
                  context,
                  post.commentText,
                  view.postById,
                  actions.onPreview,
                  highlightKeywords: highlightedKeywords,
                  isOp: post.isOp,
                );
                final Widget textWidget =
                    !post.isOp && post.commentText.length > 360
                    ? _ExpandableReplyText(
                        span: span,
                        plainText: post.commentText,
                      )
                    : SelectableText.rich(span);
                if (readingScale == 1.0) return textWidget;
                return MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(
                      MediaQuery.textScalerOf(context).scale(1.0) *
                          readingScale,
                    ),
                  ),
                  child: textWidget,
                );
              },
            ),
          ],
          if (post.attachments.isNotEmpty) ...[
            SizedBox(height: compact ? 6 : 10),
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
            const SizedBox(height: 6),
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

  /// One large picture, or a multi-image collage for two or more.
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
    return PostMediaCollage(
      attachments: attachments,
      isDuplicateFor: view.isDuplicate,
      keyFor: keyFor,
      onFailedChanged: actions.onThumbnailFailed,
      onTapAttachment: actions.onOpenMedia,
    );
  }
}

class _PostAuthorLine extends ConsumerWidget {
  const _PostAuthorLine({required this.post, this.onCopyLink});

  final Post post;
  final VoidCallback? onCopyLink;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final detail = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final tripcode = post.tripcode ?? '';
    final posterId = post.posterId ?? '';

    final hasId = !post.isOp && posterId.isNotEmpty;
    final compactMeta = hasId ? detail?.copyWith(fontSize: 11.5) : detail;
    final identitySpan = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: post.author,
            style: TextStyle(
              fontSize: hasId ? 13 : 15,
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
          if (tripcode.isNotEmpty)
            TextSpan(text: ' $tripcode', style: compactMeta),
          if (posterId.isNotEmpty)
            TextSpan(text: ' ID:$posterId', style: compactMeta),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final authorOnly = Text(
      post.author,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: hasId ? 13 : 15,
        fontWeight: FontWeight.w700,
        color: colors.onSurface,
      ),
    );
    final ageWidget = PostAge(post.timestamp, style: compactMeta);
    final postNumberWidget = Text(
      'No.${post.postId}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: compactMeta?.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );

    return Row(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (post.isOp) return identitySpan;
              // The poster ID keeps its full width. The name stays whole when
              // the ID, the post number, and the age still fit beside it.
              // Otherwise the name shortens and the age drops first.
              final baseStyle = DefaultTextStyle.of(context).style;
              double measure(String text, TextStyle? style) {
                final painter = TextPainter(
                  text: TextSpan(text: text, style: baseStyle.merge(style)),
                  maxLines: 1,
                  textDirection: TextDirection.ltr,
                  textScaler: MediaQuery.textScalerOf(context),
                )..layout();
                final width = painter.width;
                painter.dispose();
                return width;
              }

              final nameWidth = measure(
                post.author,
                TextStyle(
                  fontSize: hasId ? 13 : 15,
                  fontWeight: FontWeight.w700,
                ),
              );
              final idWidth = hasId ? measure('ID:$posterId', compactMeta) : 0;
              final tripWidth = tripcode.isEmpty
                  ? 0.0
                  : measure(tripcode, compactMeta) + 3;
              final ageWidth = measure(
                '· ${formatShortAge(post.timestamp)}',
                compactMeta,
              );
              final numberWidth = measure('No.${post.postId}', compactMeta);
              final idBlock = hasId ? idWidth + 4 : 0.0;
              final identityWidth = nameWidth + tripWidth + idBlock;
              final showNumber =
                  numberWidth + idBlock + 32 <= constraints.maxWidth;
              final showAge =
                  showNumber &&
                  identityWidth + ageWidth + numberWidth + 16 <=
                      constraints.maxWidth;
              final trailing =
                  (showNumber ? numberWidth + 8 : 0) +
                  (showAge ? ageWidth + 4 : 0);
              final nameKeepsWidth =
                  identityWidth + trailing <= constraints.maxWidth;
              final idKeepsWidth =
                  !hasId || idWidth + trailing + 16 <= constraints.maxWidth;
              // Name, full ID, and post number do not share one narrow line.
              // Keep the identity whole and move the age and number down.
              final stackMeta =
                  hasId &&
                  identityWidth <= constraints.maxWidth &&
                  identityWidth + numberWidth + 8 > constraints.maxWidth;
              final idText = Text(
                'ID:$posterId',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: compactMeta,
              );
              final identity = Row(
                children: [
                  if (nameKeepsWidth || stackMeta)
                    authorOnly
                  else
                    Expanded(child: authorOnly),
                  if (tripcode.isNotEmpty) ...[
                    const SizedBox(width: 3),
                    Flexible(
                      child: Text(
                        tripcode,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: compactMeta,
                      ),
                    ),
                  ],
                  if (hasId) ...[
                    const SizedBox(width: 4),
                    if (idKeepsWidth || stackMeta)
                      idText
                    else
                      Flexible(child: idText),
                  ],
                  if (showNumber && !stackMeta) ...[
                    if (nameKeepsWidth)
                      const Spacer()
                    else
                      const SizedBox(width: 8),
                    if (showAge) ...[ageWidget, const SizedBox(width: 4)],
                    postNumberWidget,
                  ],
                ],
              );
              if (!stackMeta) return identity;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  identity,
                  Row(
                    children: [
                      const Spacer(),
                      ageWidget,
                      const SizedBox(width: 4),
                      postNumberWidget,
                    ],
                  ),
                ],
              );
            },
          ),
        ),
        PostMenuButton(
          tooltip: 'Post options',
          items: [
            if (post.commentText.trim().isNotEmpty)
              PopupMenuItem(
                value: () =>
                    _copyText(context, post.commentText, 'Copied post text'),
                child: const Text('Copy text'),
              ),
            PopupMenuItem(
              value: () => _copyText(
                context,
                'No.${post.postId}',
                'Copied No.${post.postId}',
              ),
              child: const Text('Copy post number'),
            ),
            if (onCopyLink != null)
              PopupMenuItem(value: onCopyLink!, child: const Text('Copy link')),
            const PopupMenuDivider(),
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
            if (post.attachments.isNotEmpty) const PopupMenuDivider(),
            for (final att in post.attachments)
              if (att.fullFilename.isNotEmpty)
                PopupMenuItem(
                  enabled: false,
                  child: Text(
                    att.fileSizeBytes > 0
                        ? '${att.fullFilename} (${formatBytes(att.fileSizeBytes)})'
                        : att.fullFilename,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
          ],
        ),
      ],
    );
  }

  void _copyText(BuildContext context, String value, String feedback) {
    Clipboard.setData(ClipboardData(text: value));
    showOrbixaSnackBar(context, feedback);
  }

  void _mute(
    BuildContext context,
    WidgetRef ref,
    String keyword, {
    required String message,
  }) {
    final muted = ref.read(mutedKeywordsProvider);
    final added = !muted.contains(keyword);
    if (added) {
      ref.read(mutedKeywordsProvider.notifier).state = [...muted, keyword];
    }
    showOrbixaSnackBar(
      context,
      message,
      undoLabel: added ? 'Undo' : null,
      onUndo: added
          ? () {
              ref.read(mutedKeywordsProvider.notifier).state = ref
                  .read(mutedKeywordsProvider)
                  .where((k) => k != keyword)
                  .toList();
            }
          : null,
    );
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

class _ExpandableReplyText extends StatefulWidget {
  const _ExpandableReplyText({required this.span, required this.plainText});

  final TextSpan span;
  final String plainText;

  @override
  State<_ExpandableReplyText> createState() => _ExpandableReplyTextState();
}

class _ExpandableReplyTextState extends State<_ExpandableReplyText> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_expanded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SelectableText.rich(widget.span),
          GestureDetector(
            onTap: () => setState(() => _expanded = false),
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Show less',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SelectableText.rich(widget.span, maxLines: 8),
        GestureDetector(
          onTap: () => setState(() => _expanded = true),
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Show more',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
