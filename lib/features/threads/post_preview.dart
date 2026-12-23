import 'package:flutter/material.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/format.dart';
import '../../app/widgets/linkified_text.dart';
import 'comment_span.dart';
import 'post_media.dart';
import 'thread_view.dart';

/// Shows a quoted post without leaving the current one: as a sheet on phones,
/// where quotes inside it open in turn, and as a dialog on wider screens.
void showPostPreview(
  BuildContext context, {
  required Post post,
  required Map<String, Post> postById,
  required List<String> highlightKeywords,
  required int thumbnailGeneration,
  required void Function(Post post) onJump,
  required void Function(Attachment attachment) onOpenMedia,
  required void Function(Attachment attachment, bool failed) onThumbnailFailed,
}) {
  final colors = Theme.of(context).colorScheme;
  final isMobile = MediaQuery.sizeOf(context).width < 600;

  Widget buildBody(BuildContext ctx) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (post.attachments.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: post.attachments.map((att) {
              return PostAttachmentTile(
                key: ValueKey(
                  'preview-thumb-$thumbnailGeneration-${attachmentKey(att)}',
                ),
                attachment: att,
                size: 88,
                onFailedChanged: (failed) => onThumbnailFailed(att, failed),
                onTap: () {
                  Navigator.pop(ctx);
                  onOpenMedia(att);
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
        ],
        if (post.commentText.isNotEmpty)
          LinkifiedText(
            post.commentText,
            selectable: true,
            highlightKeywords: highlightKeywords,
          )
        else
          Text(
            '(No comment text)',
            style: Theme.of(
              ctx,
            ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
      ],
    );
  }

  if (isMobile) {
    final stack = <Post>[post];
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final active = stack.last;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.65,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (stack.length > 1)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            IconButton(
                              icon: const Icon(
                                Icons.arrow_back_rounded,
                                size: 18,
                              ),
                              tooltip: 'Back to previous quote',
                              visualDensity: VisualDensity.compact,
                              onPressed: () =>
                                  setSheetState(() => stack.removeLast()),
                            ),
                            Expanded(
                              child: Text(
                                stack.map((p) => '#${p.postId}').join(' › '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(ctx).textTheme.labelSmall
                                    ?.copyWith(color: colors.primary),
                              ),
                            ),
                          ],
                        ),
                      ),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${active.author} • No.${active.postId}',
                                style: Theme.of(ctx).textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                formatPostTime(active.timestamp),
                                style: Theme.of(ctx).textTheme.labelSmall
                                    ?.copyWith(color: colors.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            Navigator.pop(ctx);
                            onJump(active);
                          },
                          child: const Text('Jump to post'),
                        ),
                      ],
                    ),
                    const Divider(height: 16),
                    Flexible(
                      child: SingleChildScrollView(
                        child: SelectableText.rich(
                          buildCommentSpan(
                            ctx,
                            active.commentText,
                            postById,
                            (target) => setSheetState(() => stack.add(target)),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    return;
  }

  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${post.author} • No.${post.postId}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            formatPostTime(post.timestamp),
            style: Theme.of(
              ctx,
            ).textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SingleChildScrollView(child: buildBody(ctx)),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.pop(ctx);
            onJump(post);
          },
          child: const Text('Jump to post'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}
