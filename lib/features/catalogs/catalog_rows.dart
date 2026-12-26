import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/orbixa_icons.dart';
import '../../app/providers.dart';
import '../../app/widgets/linkified_text.dart';
import '../../app/widgets/orbixa_avatar.dart';
import '../../app/widgets/post_layout.dart';
import '../media/hover_scrub_video_thumbnail.dart';
import '../media/orbixa_cached_image.dart';
import '../threads/post_media.dart';
import 'catalog_layout.dart';

/// "Sticky", "Locked", "Archived" and "Saved" above a thread, as they apply.
List<Widget> _statusBadges(Thread thread, {required bool isLocallyArchived}) {
  final badges = <Widget>[];
  if (thread.isSticky) {
    badges.add(
      const _ThreadStatusBadge(label: 'Sticky', icon: OrbixaIcons.pinFilled),
    );
  }
  if (thread.isLocked) {
    badges.add(
      const _ThreadStatusBadge(label: 'Locked', icon: OrbixaIcons.lockFilled),
    );
  }
  if (thread.isArchived) {
    badges.add(
      const _ThreadStatusBadge(label: 'Archived', icon: OrbixaIcons.archive),
    );
  }
  if (isLocallyArchived) {
    badges.add(
      const _ThreadStatusBadge(label: 'Saved', icon: OrbixaIcons.downloadDone),
    );
  }
  return badges;
}

class _ThreadStatusBadge extends StatelessWidget {
  const _ThreadStatusBadge({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: colors.onSurfaceVariant),
        const SizedBox(width: 3),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

/// A thread in a feed: its board, title, first lines, picture and counts.
class TimelineThreadRow extends ConsumerWidget {
  const TimelineThreadRow({
    super.key,
    required this.thread,
    required this.attachment,
    required this.selected,
    required this.isBookmarked,
    required this.isLocallyArchived,
    required this.fullHeightMedia,
    this.highlightKeywords = const <String>[],
    required this.onTap,
    this.onOpenMedia,
    required this.onToggleBookmark,
    required this.onShare,
    required this.onHide,
  });

  final Thread thread;
  final Attachment? attachment;
  final bool selected;
  final bool isBookmarked;
  final bool isLocallyArchived;
  final bool fullHeightMedia;
  final List<String> highlightKeywords;
  final VoidCallback onTap;
  final VoidCallback? onOpenMedia;
  final VoidCallback onToggleBookmark;

  /// Null when the thread has no known web address.
  final VoidCallback? onShare;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final compact = ref.watch(postSpacingModeProvider) == 'compact';
    final readingScale = ref.watch(readingTextScaleProvider);
    final colors = Theme.of(context).colorScheme;
    final mediaUrl = attachment?.mediaUrl;
    final thumbnailUrl = attachment?.thumbnailUrl;
    final isImage = attachment?.mediaKind == MediaKind.image;
    final isVideo = attachment?.mediaKind == MediaKind.video;
    final primaryUrl = fullHeightMedia && isImage
        ? ((mediaUrl != null && mediaUrl.isNotEmpty) ? mediaUrl : thumbnailUrl)
        : ((thumbnailUrl != null && thumbnailUrl.isNotEmpty)
              ? thumbnailUrl
              : (!isVideo && mediaUrl != null && mediaUrl.isNotEmpty
                    ? mediaUrl
                    : null));
    final width = attachment?.width;
    final height = attachment?.height;
    final hasDimensions =
        width != null && height != null && width > 0 && height > 0;
    final lastPostAt = thread.lastModified ?? thread.opPost.timestamp;
    final badges = _statusBadges(thread, isLocallyArchived: isLocallyArchived);

    Widget? mediaSection;
    if (thread.opPost.attachments.length >= 2) {
      mediaSection = PostMediaCollage(
        attachments: thread.opPost.attachments,
        isDuplicateFor: (_) => false,
        keyFor: (a) => ValueKey('feed-${a.attachmentId}'),
        onFailedChanged: (_, _) {},
        onTapAttachment: (_) => (onOpenMedia ?? onTap)(),
      );
    } else if (primaryUrl != null && primaryUrl.isNotEmpty) {
      mediaSection = GestureDetector(
        onTap: onOpenMedia ?? onTap,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxWidth =
                constraints.maxWidth.isFinite && constraints.maxWidth > 0
                ? constraints.maxWidth
                : 320.0;
            final aspect = hasDimensions
                ? (width / height).clamp(0.45, 2.4)
                : 16 / 9;
            final maxMediaHeight = fullHeightMedia
                ? 720.0
                : (aspect < 1.0 ? 560.0 : 360.0);
            var frameWidth = maxWidth;
            var frameHeight = frameWidth / aspect;
            if (frameHeight > maxMediaHeight) {
              frameHeight = maxMediaHeight;
              if (fullHeightMedia || aspect < 1.0) {
                frameWidth = frameHeight * aspect;
              }
            }
            if (frameHeight < 120.0) {
              frameHeight = 120.0;
            }
            return Consumer(
              builder: (context, ref, _) {
                final animatedThumbs = ref.watch(
                  animatedCatalogThumbnailsProvider,
                );
                final stealthOn = ref.watch(stealthPrivacyModeProvider);
                final image = (isVideo && attachment != null && animatedThumbs)
                    ? HoverScrubVideoThumbnail(
                        attachment: attachment!,
                        width: frameWidth,
                        height: frameHeight,
                        fit: BoxFit.cover,
                      )
                    : OrbixaCachedImage(
                        url: primaryUrl,
                        fallbackUrl: !isVideo && mediaUrl != primaryUrl
                            ? mediaUrl
                            : (thumbnailUrl != primaryUrl
                                  ? thumbnailUrl
                                  : null),
                        width: frameWidth,
                        height: frameHeight,
                        fit: BoxFit.cover,
                        errorWidget: Container(
                          width: frameWidth,
                          height: frameHeight,
                          color: colors.surfaceContainer,
                          alignment: Alignment.center,
                          child: Icon(
                            OrbixaIcons.imageUnavailable,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      );
                return Align(
                  alignment: Alignment.center,
                  child: Container(
                    width: frameWidth,
                    height: frameHeight,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        image,
                        if (isVideo && !stealthOn)
                          Center(
                            child: Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.68),
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: const Icon(
                                OrbixaIcons.playFilled,
                                size: 28,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        if (thread.imageCount > 1)
                          Positioned(
                            right: 8,
                            bottom: 8,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '+${thread.imageCount - 1}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      );
    }

    final titleText = thread.displayTitle.trim();
    final commentText = thread.opPost.commentText.trim();
    final hasSeparateComment =
        commentText.isNotEmpty && commentText != titleText;
    final hasHistory = ref
        .watch(historyProvider)
        .any(
          (h) => h.id == thread.scopedId && (h.lastReadPostId ?? '').isNotEmpty,
        );
    var unreadReplies = 0;
    if (hasHistory) {
      final cached = ref
          .read(databaseProvider)
          .getCachedThread(thread.sourceId, thread.boardId, thread.threadId);
      if (cached != null) {
        final readReplies = (cached.posts.length - 1).clamp(0, 999999).toInt();
        if (thread.replyCount > readReplies) {
          unreadReplies = thread.replyCount - readReplies;
        }
      }
    }

    Widget postBody = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasSeparateComment || (titleText.isEmpty && commentText.isNotEmpty))
          _ClampedPostText(
            text: commentText,
            maxLines: fullHeightMedia ? 4 : 3,
            highlightKeywords: highlightKeywords,
          ),
      ],
    );
    if (readingScale != 1.0) {
      postBody = MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(
            MediaQuery.textScalerOf(context).scale(1.0) * readingScale,
          ),
        ),
        child: postBody,
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        ref
            .read(pencilHoverThreadProvider.notifier)
            .state = thread.displayTitle.trim().isEmpty
            ? '/${thread.boardId}/'
            : thread.displayTitle;
      },
      onExit: (_) {
        if (ref.read(pencilHoverThreadProvider) == thread.displayTitle ||
            ref.read(pencilHoverThreadProvider) == '/${thread.boardId}/') {
          ref.read(pencilHoverThreadProvider.notifier).state = null;
        }
      },
      child: Material(
        color: selected
            ? colors.onSurface.withValues(alpha: 0.05)
            : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: PostLayout(
            note: badges.isEmpty ? null : Wrap(spacing: 12, children: badges),
            avatar: OrbixaAvatar.board(
              sourceId: thread.sourceId,
              boardId: thread.boardId,
            ),
            header: _header(context, lastPostAt, unreadReplies: unreadReplies),
            compact: compact,
            actions: PostActionBar(
              replies: thread.replyCount,
              onReplies: onTap,
              media: thread.imageCount,
              mediaTooltip: 'Open thread',
              onMedia: onTap,
              isBookmarked: isBookmarked,
              onBookmark: onToggleBookmark,
              onShare: onShare,
            ),
            children: [
              if (titleText.isNotEmpty || hasSeparateComment) postBody,
              if (mediaSection != null) ...[
                SizedBox(height: compact ? 6 : 10),
                mediaSection,
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(
    BuildContext context,
    DateTime lastPostAt, {
    int unreadReplies = 0,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final subject = thread.displayTitle.trim();
    final boardLabel = '/${thread.boardId}/';
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  subject.isEmpty ? boardLabel : subject,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
              if (subject.isNotEmpty) ...[
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    boardLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 6),
              Flexible(child: PostAge(lastPostAt)),
              if (unreadReplies > 0) ...[
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '· $unreadReplies new',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        PostMenuButton(
          tooltip: 'Thread options',
          items: [
            PopupMenuItem(value: onHide, child: const Text('Hide thread')),
          ],
        ),
      ],
    );
  }
}

class _ClampedPostText extends StatelessWidget {
  const _ClampedPostText({
    required this.text,
    required this.maxLines,
    required this.highlightKeywords,
  });

  final String text;
  final int maxLines;
  final List<String> highlightKeywords;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium;
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          maxLines: maxLines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final truncated = painter.didExceedMaxLines;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            LinkifiedText(
              text,
              maxLines: maxLines,
              overflow: TextOverflow.ellipsis,
              highlightKeywords: highlightKeywords,
              style: style,
            ),
            if (truncated)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  'Show more',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Tight media-wall grid tile: no card chrome, no bookmark overlay.
class MediaWallTile extends StatelessWidget {
  const MediaWallTile({
    super.key,
    required this.thread,
    required this.attachment,
    required this.selected,
    this.isLocallyArchived = false,
    required this.onTap,
  });

  final Thread thread;
  final Attachment? attachment;
  final bool selected;
  final bool isLocallyArchived;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final thumbnailUrl = attachment?.thumbnailUrl;
    final mediaUrl = attachment?.mediaUrl;
    final isVideo = attachment?.mediaKind == MediaKind.video;
    final primaryUrl = (thumbnailUrl != null && thumbnailUrl.isNotEmpty)
        ? thumbnailUrl
        : (!isVideo && mediaUrl != null && mediaUrl.isNotEmpty
              ? mediaUrl
              : null);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final imageHeight = catalogCardImageHeight(
              cardWidth: constraints.maxWidth,
              attachment: attachment,
            );
            return Container(
              height: imageHeight,
              decoration: BoxDecoration(
                border: selected
                    ? Border.all(color: colors.primary, width: 2)
                    : null,
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (primaryUrl != null)
                    Consumer(
                      builder: (context, ref, _) {
                        final animatedThumbs = ref.watch(
                          animatedCatalogThumbnailsProvider,
                        );
                        final thumb =
                            (isVideo && attachment != null && animatedThumbs)
                            ? HoverScrubVideoThumbnail(
                                attachment: attachment!,
                                width: double.infinity,
                                height: imageHeight,
                                fit: BoxFit.cover,
                              )
                            : OrbixaCachedImage(
                                url: primaryUrl,
                                fallbackUrl: !isVideo ? mediaUrl : null,
                                width: double.infinity,
                                height: imageHeight,
                                fit: BoxFit.cover,
                                errorWidget: Container(
                                  color: colors.surfaceContainer,
                                  alignment: Alignment.center,
                                  child: Icon(
                                    OrbixaIcons.imageUnavailable,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              );
                        return thumb;
                      },
                    )
                  else
                    Container(
                      color: colors.surfaceContainer,
                      padding: const EdgeInsets.all(8),
                      alignment: Alignment.bottomLeft,
                      child: Text(
                        thread.displayTitle,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  if (isVideo)
                    const Positioned(
                      left: 6,
                      bottom: 6,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Color(0xB3000000),
                          borderRadius: BorderRadius.all(Radius.circular(4)),
                        ),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          child: Icon(
                            OrbixaIcons.playFilled,
                            size: 14,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  if (isLocallyArchived || thread.isArchived)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: colors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Runs the actions chosen in Settings when a row is swiped. The row always
/// slides back.
class SwipeableThread extends ConsumerWidget {
  const SwipeableThread({
    super.key,
    required this.onAction,
    required this.child,
  });

  final void Function(String action) onAction;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final left = ref.watch(catalogSwipeLeftActionProvider);
    final right = ref.watch(catalogSwipeRightActionProvider);
    if (left == 'none' && right == 'none') return child;
    final colors = Theme.of(context).colorScheme;

    Widget background(String action, Alignment alignment, Color color) =>
        Container(
          alignment: alignment,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Text(
            action == 'favorite' ? 'BOOKMARK' : action.toUpperCase(),
            style: Theme.of(
              context,
            ).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
        );

    return Dismissible(
      key: ValueKey(key),
      direction: switch ((left, right)) {
        ('none', _) => DismissDirection.startToEnd,
        (_, 'none') => DismissDirection.endToStart,
        _ => DismissDirection.horizontal,
      },
      background: background(
        right,
        Alignment.centerLeft,
        colors.primaryContainer,
      ),
      secondaryBackground: background(
        left,
        Alignment.centerRight,
        colors.secondaryContainer,
      ),
      confirmDismiss: (direction) async {
        onAction(direction == DismissDirection.endToStart ? left : right);
        return false;
      },
      child: child,
    );
  }
}
