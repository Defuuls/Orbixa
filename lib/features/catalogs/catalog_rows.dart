import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/providers.dart';
import '../../app/widgets/linkified_text.dart';
import '../../app/widgets/orbixa_avatar.dart';
import '../../app/widgets/post_layout.dart';
import '../media/hover_scrub_video_thumbnail.dart';
import '../media/orbixa_cached_image.dart';
import '../media/stealth_image_wrapper.dart';
import 'catalog_layout.dart';

/// "Sticky", "Locked", "Archived" and "Saved" above a thread, as they apply.
List<Widget> _statusBadges(Thread thread, {required bool isLocallyArchived}) {
  final badges = <Widget>[];
  if (thread.isSticky) {
    badges.add(
      const _ThreadStatusBadge(label: 'Sticky', icon: Icons.push_pin_rounded),
    );
  }
  if (thread.isLocked) {
    badges.add(
      const _ThreadStatusBadge(label: 'Locked', icon: Icons.lock_rounded),
    );
  }
  if (thread.isArchived) {
    badges.add(
      const _ThreadStatusBadge(
        label: 'Archived',
        icon: Icons.inventory_2_outlined,
      ),
    );
  }
  if (isLocallyArchived) {
    badges.add(
      const _ThreadStatusBadge(
        label: 'Saved',
        icon: Icons.download_done_rounded,
      ),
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
class TimelineThreadRow extends StatelessWidget {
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
  final VoidCallback onToggleBookmark;

  /// Null when the thread has no known web address.
  final VoidCallback? onShare;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) {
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
    if (primaryUrl != null && primaryUrl.isNotEmpty) {
      mediaSection = LayoutBuilder(
        builder: (context, constraints) {
          final maxMediaHeight = fullHeightMedia ? 460.0 : 320.0;
          final maxWidth =
              constraints.maxWidth.isFinite && constraints.maxWidth > 0
              ? constraints.maxWidth
              : 320.0;
          final aspect = hasDimensions
              ? (width / height).clamp(0.45, 2.4)
              : 16 / 9;
          var frameWidth = maxWidth;
          var frameHeight = frameWidth / aspect;
          if (frameHeight > maxMediaHeight) {
            frameHeight = maxMediaHeight;
            if (fullHeightMedia) {
              frameWidth = frameHeight * aspect;
            }
          }
          if (frameHeight < 120.0) {
            frameHeight = 120.0;
          }
          return Consumer(
            builder: (context, ref, _) {
              final blurred = ref.watch(stealthPrivacyModeProvider);
              final animatedThumbs = ref.watch(
                animatedCatalogThumbnailsProvider,
              );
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
                          : (thumbnailUrl != primaryUrl ? thumbnailUrl : null),
                      width: frameWidth,
                      height: frameHeight,
                      fit: BoxFit.cover,
                      errorWidget: Container(
                        width: frameWidth,
                        height: frameHeight,
                        color: colors.surfaceContainer,
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.image_not_supported_outlined,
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
                    border: Border.all(color: colors.outlineVariant),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      StealthImageWrapper(blurred: blurred, child: image),
                      if (isVideo)
                        const Positioned(
                          left: 10,
                          bottom: 10,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Color(0xB3000000),
                              borderRadius: BorderRadius.all(
                                Radius.circular(6),
                              ),
                            ),
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.play_arrow_rounded,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                  SizedBox(width: 2),
                                  Text(
                                    'Video',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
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
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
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
            header: _header(context, lastPostAt),
            actions: PostActionBar(
              replies: thread.replyCount,
              media: thread.imageCount,
              isBookmarked: isBookmarked,
              onBookmark: onToggleBookmark,
              onShare: onShare,
            ),
            children: [
              if (thread.opPost.commentText.isNotEmpty &&
                  thread.opPost.commentText.trim() !=
                      thread.displayTitle.trim()) ...[
                const SizedBox(height: 2),
                LinkifiedText(
                  thread.opPost.commentText,
                  maxLines: fullHeightMedia ? 5 : 3,
                  overflow: TextOverflow.ellipsis,
                  highlightKeywords: highlightKeywords,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
              if (mediaSection != null) ...[
                const SizedBox(height: 10),
                mediaSection,
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, DateTime lastPostAt) {
    final title = Text(
      thread.displayTitle,
      semanticsLabel: '/${thread.boardId}/ ${thread.displayTitle}',
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.onSurface,
        height: 1.25,
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final age = PostAge(lastPostAt);
              final isTight =
                  constraints.maxWidth <
                  MediaQuery.textScalerOf(context).scale(120);
              return isTight
                  ? Wrap(spacing: 6, children: [title, age])
                  : Row(
                      children: [
                        Flexible(child: title),
                        const SizedBox(width: 6),
                        age,
                      ],
                    );
            },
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

/// Tight X profile-media style grid tile: no card chrome, no bookmark overlay.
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
                        final blurred = ref.watch(stealthPrivacyModeProvider);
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
                                    Icons.image_not_supported_outlined,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              );
                        return StealthImageWrapper(
                          blurred: blurred,
                          child: thumb,
                        );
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
                            Icons.play_arrow_rounded,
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
