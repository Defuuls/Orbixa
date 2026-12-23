import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/providers.dart';
import '../../app/widgets/linkified_text.dart';
import '../media/hover_scrub_video_thumbnail.dart';
import '../media/orbixa_cached_image.dart';
import '../media/stealth_image_wrapper.dart';
import 'catalog_layout.dart';

List<Widget> _buildStatusBadges(BuildContext context, Thread thread) {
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

String _formatRelativeBump(DateTime? dt) {
  if (dt == null) return '';
  final diff = DateTime.now().difference(dt);
  if (diff.inSeconds < 60) return 'now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m';
  if (diff.inHours < 24) return '${diff.inHours}h';
  if (diff.inDays < 30) return '${diff.inDays}d';
  return '${(diff.inDays / 30).floor()}mo';
}

class _ThreadMetaRow extends StatelessWidget {
  const _ThreadMetaRow({
    required this.thread,
    required this.showBoardBadge,
    this.isLocallyArchived = false,
  });

  final Thread thread;
  final bool showBoardBadge;
  final bool isLocallyArchived;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final metaStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
      fontSize: 13,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Wrap(
      spacing: 16,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (showBoardBadge) Text('/${thread.boardId}/', style: metaStyle),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.chat_bubble_outline_rounded,
              size: 15,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Text('${thread.replyCount}', style: metaStyle),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.image_outlined,
              size: 15,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Text('${thread.imageCount}', style: metaStyle),
          ],
        ),
        if (isLocallyArchived)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.inventory_2_outlined,
                size: 14,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Text('Saved', style: metaStyle),
            ],
          ),
        ..._buildStatusBadges(context, thread),
      ],
    );
  }
}

/// X-style full-bleed hairline timeline row for a catalog OP thread.
class TimelineThreadRow extends StatelessWidget {
  const TimelineThreadRow({
    super.key,
    required this.thread,
    required this.attachment,
    required this.selected,
    required this.isFavorite,
    required this.isLocallyArchived,
    required this.showBoardBadge,
    required this.fullHeightMedia,
    this.highlightKeywords = const <String>[],
    required this.onTap,
    required this.onToggleFavorite,
    required this.onHide,
  });

  final Thread thread;
  final Attachment? attachment;
  final bool selected;
  final bool isFavorite;
  final bool isLocallyArchived;
  final bool showBoardBadge;
  final bool fullHeightMedia;
  final List<String> highlightKeywords;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;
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
    final bumpLabel = _formatRelativeBump(
      thread.lastModified ?? thread.opPost.timestamp,
    );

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
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              thread.displayTitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: colors.onSurface,
                                height: 1.25,
                              ),
                            ),
                          ),
                          if (bumpLabel.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Text(
                              '· $bumpLabel',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w400,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    PopupMenuButton<String>(
                      icon: Icon(
                        Icons.more_horiz_rounded,
                        size: 20,
                        color: colors.onSurfaceVariant,
                      ),
                      tooltip: 'Thread options',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 36,
                        minHeight: 36,
                      ),
                      onSelected: (value) {
                        if (value == 'favorite') {
                          onToggleFavorite();
                        } else if (value == 'hide') {
                          onHide();
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem<String>(
                          value: 'favorite',
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isFavorite
                                    ? Icons.bookmark_rounded
                                    : Icons.bookmark_border_rounded,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                isFavorite
                                    ? 'Remove from Favorites'
                                    : 'Save to Favorites',
                              ),
                            ],
                          ),
                        ),
                        const PopupMenuItem<String>(
                          value: 'hide',
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.visibility_off_outlined, size: 18),
                              SizedBox(width: 8),
                              Text('Hide thread'),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                if (thread.opPost.commentText.isNotEmpty &&
                    thread.opPost.commentText.trim() !=
                        thread.displayTitle.trim()) ...[
                  const SizedBox(height: 4),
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
                const SizedBox(height: 10),
                _ThreadMetaRow(
                  thread: thread,
                  showBoardBadge: showBoardBadge,
                  isLocallyArchived: isLocallyArchived,
                ),
              ],
            ),
          ),
        ),
      ),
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
            action.toUpperCase(),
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
