import 'package:flutter/material.dart';

import '../../features/media/orbixa_cached_image.dart';
import 'orbixa_avatar.dart';

/// One compact row for a thread outside a feed: a bookmark, a thread that was
/// read, or a post that search found.
class ThreadTile extends StatelessWidget {
  const ThreadTile({
    super.key,
    required this.sourceId,
    required this.boardId,
    required this.title,
    required this.detail,
    required this.onTap,
    this.snippet,
    this.thumbnailUrl,
    this.action,
  });

  final String sourceId;
  final String boardId;
  final String title;

  /// A short line under the title, such as when the thread was read.
  final String detail;
  final VoidCallback onTap;

  /// Words from a post, for search results.
  final InlineSpan? snippet;
  final String? thumbnailUrl;

  /// A button at the end of the row.
  final Widget? action;

  static const double _thumbnailSize = 48;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final thumbnailUrl = this.thumbnailUrl ?? '';
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          16,
          10,
          action == null ? 16 : 4,
          10,
        ),
        child: Row(
          children: [
            OrbixaAvatar.board(sourceId: sourceId, boardId: boardId),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                  if (snippet case final snippet?)
                    Text.rich(
                      snippet,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (thumbnailUrl.isNotEmpty) ...[
              const SizedBox(width: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: OrbixaCachedImage(
                  url: thumbnailUrl,
                  width: _thumbnailSize,
                  height: _thumbnailSize,
                  errorWidget: const SizedBox.square(dimension: _thumbnailSize),
                ),
              ),
            ],
            ?action,
          ],
        ),
      ),
    );
  }
}
