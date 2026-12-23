import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/library_service.dart';
import '../media/hover_scrub_video_thumbnail.dart';
import '../media/orbixa_cached_image.dart';
import 'thread_format.dart';

/// X-style 16px-rounded multi-image collage with 2px inner gaps (2, 3, or 4 items).
class PostMediaCollage extends StatelessWidget {
  const PostMediaCollage({
    super.key,
    required this.attachments,
    required this.isDuplicateFor,
    required this.keyFor,
    required this.onFailedChanged,
    required this.onTapAttachment,
  });

  final List<Attachment> attachments;
  final bool Function(Attachment att) isDuplicateFor;
  final Key Function(Attachment att) keyFor;
  final void Function(Attachment att, bool failed) onFailedChanged;
  final void Function(Attachment att) onTapAttachment;

  Widget _tile(BuildContext context, Attachment att) {
    final colors = Theme.of(context).colorScheme;
    final isVideo = att.mediaKind == MediaKind.video;
    final isDuplicate = isDuplicateFor(att);
    final image = isVideo
        ? LayoutBuilder(
            builder: (context, constraints) => HoverScrubVideoThumbnail(
              key: keyFor(att),
              attachment: att,
              width: constraints.maxWidth,
              height: constraints.maxHeight,
              fit: BoxFit.cover,
              onFailedChanged: (failed) => onFailedChanged(att, failed),
            ),
          )
        : OrbixaCachedImage(
            key: keyFor(att),
            url: att.thumbnailUrl ?? att.mediaUrl,
            fallbackUrl: att.mediaUrl,
            fit: BoxFit.cover,
            onFailedChanged: (failed) => onFailedChanged(att, failed),
            errorWidget: Container(
              color: colors.surfaceContainer,
              alignment: Alignment.center,
              child: Icon(
                Icons.broken_image_outlined,
                color: colors.onSurfaceVariant,
              ),
            ),
          );

    return Semantics(
      button: true,
      label: 'Open ${isVideo ? 'video' : 'image'} ${att.fullFilename}',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onTapAttachment(att),
          child: Stack(
            fit: StackFit.expand,
            children: [
              isDuplicate ? Opacity(opacity: 0.42, child: image) : image,
              if (isDuplicate)
                Positioned(
                  left: 6,
                  top: 6,
                  child: _MediaBadge(label: 'Duplicate'),
                ),
              if (isVideo)
                Positioned(
                  left: 6,
                  bottom: 6,
                  child: _MediaBadge(
                    label: 'Video',
                    icon: Icons.play_arrow_rounded,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final count = attachments.length;
    final height = count == 2 ? 220.0 : (count == 3 ? 240.0 : 260.0);

    Widget grid;
    if (count == 2) {
      grid = Row(
        children: [
          Expanded(child: _tile(context, attachments[0])),
          const SizedBox(width: 2),
          Expanded(child: _tile(context, attachments[1])),
        ],
      );
    } else if (count == 3) {
      grid = Row(
        children: [
          Expanded(child: _tile(context, attachments[0])),
          const SizedBox(width: 2),
          Expanded(
            child: Column(
              children: [
                Expanded(child: _tile(context, attachments[1])),
                const SizedBox(height: 2),
                Expanded(child: _tile(context, attachments[2])),
              ],
            ),
          ),
        ],
      );
    } else {
      grid = Column(
        children: [
          Expanded(
            child: Row(
              children: [
                Expanded(child: _tile(context, attachments[0])),
                const SizedBox(width: 2),
                Expanded(child: _tile(context, attachments[1])),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Expanded(
            child: Row(
              children: [
                Expanded(child: _tile(context, attachments[2])),
                const SizedBox(width: 2),
                Expanded(child: _tile(context, attachments[3])),
              ],
            ),
          ),
        ],
      );
    }

    return Container(
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: grid,
    );
  }
}

class PostAttachmentTile extends StatelessWidget {
  const PostAttachmentTile({
    super.key,
    required this.attachment,
    required this.onTap,
    this.size = 110,
    this.fullWidth = false,
    this.isDuplicate = false,
    this.otherThreadMatches = const <PerceptualMatch>[],
    this.onFailedChanged,
  });

  final Attachment attachment;
  final VoidCallback onTap;
  final double size;
  final bool fullWidth;
  final bool isDuplicate;
  final List<PerceptualMatch> otherThreadMatches;
  final ValueChanged<bool>? onFailedChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isVideo = attachment.mediaKind == MediaKind.video;
    final sizeLabel = formatBytes(attachment.fileSizeBytes);
    final metaText = sizeLabel.isNotEmpty
        ? '${attachment.fullFilename} ($sizeLabel)'
        : attachment.fullFilename;
    final hasDims =
        attachment.width != null &&
        attachment.height != null &&
        attachment.width! > 0 &&
        attachment.height! > 0;
    final aspectRatio = hasDims
        ? (attachment.width! / attachment.height!).clamp(0.55, 2.4)
        : 16 / 9;

    Widget buildFrame(double width, double height) {
      final thumbWidget = SizedBox(
        width: width,
        height: height,
        child: isVideo
            ? HoverScrubVideoThumbnail(
                attachment: attachment,
                width: width,
                height: height,
                fit: BoxFit.cover,
                onFailedChanged: onFailedChanged,
              )
            : OrbixaCachedImage(
                url: attachment.thumbnailUrl ?? attachment.mediaUrl,
                fallbackUrl: attachment.mediaUrl,
                width: width,
                height: height,
                fit: BoxFit.cover,
                onFailedChanged: onFailedChanged,
                errorWidget: Container(
                  width: width,
                  height: height,
                  color: colors.surfaceContainer,
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.broken_image_outlined,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
      );

      return Semantics(
        button: true,
        label: 'Open ${isVideo ? 'video' : 'image'} ${attachment.fullFilename}',
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Container(
              width: width,
              height: height,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                alignment: Alignment.bottomLeft,
                children: [
                  isDuplicate
                      ? Opacity(opacity: 0.42, child: thumbWidget)
                      : thumbWidget,
                  if (isDuplicate)
                    Positioned(
                      left: 8,
                      top: 8,
                      child: _MediaBadge(label: 'Duplicate'),
                    ),
                  if (isVideo)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: _MediaBadge(
                        label: 'Video',
                        icon: Icons.play_arrow_rounded,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final mediaBox = fullWidth
        ? LayoutBuilder(
            builder: (context, constraints) {
              final maxWidth =
                  constraints.maxWidth.isFinite && constraints.maxWidth > 0
                  ? constraints.maxWidth
                  : 320.0;
              final height = (maxWidth / aspectRatio).clamp(140.0, 420.0);
              return buildFrame(maxWidth, height);
            },
          )
        : buildFrame(size, (size / aspectRatio).clamp(72.0, size * 1.4));

    return SizedBox(
      width: fullWidth ? double.infinity : size,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          mediaBox,
          if (metaText.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              metaText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontSize: 12,
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
          if (otherThreadMatches.isNotEmpty) ...[
            const SizedBox(height: 3),
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () {
                showModalBottomSheet<void>(
                  context: context,
                  useRootNavigator: true,
                  showDragHandle: true,
                  builder: (ctx) => SafeArea(
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                      children: [
                        Text(
                          'Visually Similar Media (${otherThreadMatches.length})',
                          style: Theme.of(ctx).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        ...otherThreadMatches.map(
                          (m) => ListTile(
                            leading: const Icon(Icons.link_rounded),
                            title: Text(m.threadTitle),
                            subtitle: Text(
                              '/${m.boardId}/ #${m.threadId} • Post #${m.postId}',
                            ),
                            onTap: () {
                              Navigator.pop(ctx);
                              ProviderScope.containerOf(context)
                                  .read(libraryServiceProvider)
                                  .openThread(
                                    sourceId: m.sourceId,
                                    boardId: m.boardId,
                                    threadId: m.threadId,
                                    title: m.threadTitle,
                                  );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.primaryContainer.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Seen in ${otherThreadMatches.length} other ${otherThreadMatches.length == 1 ? 'thread' : 'threads'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontSize: 10,
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Small dark label on a thumbnail.
class _MediaBadge extends StatelessWidget {
  const _MediaBadge({required this.label, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final icon = this.icon;
    final text = Text(
      label,
      style: TextStyle(
        color: Colors.white,
        fontSize: icon == null ? 10.5 : 12,
        fontWeight: FontWeight.w600,
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(6),
      ),
      child: icon == null
          ? text
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: Colors.white),
                const SizedBox(width: 2),
                text,
              ],
            ),
    );
  }
}
