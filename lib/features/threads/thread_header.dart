import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/library_service.dart';
import '../../app/providers.dart';
import 'thread_format.dart';

/// Title, counts and tools above the posts of a thread.
class ThreadHeader extends ConsumerWidget {
  const ThreadHeader({
    super.key,
    required this.thread,
    required this.attachments,
    required this.cacheNotice,
    required this.isSavedCopy,
    required this.onRefresh,
    required this.onScrollTo,
  });

  final Thread thread;

  /// Attachments of the listed posts.
  final List<Attachment> attachments;
  final CacheNotice? cacheNotice;

  /// True for a snapshot or cached copy of a thread the board deleted.
  final bool isSavedCopy;
  final VoidCallback onRefresh;

  /// Scrolls the posts. An offset past the end stops at the end.
  final void Function(double offset) onScrollTo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final isFavorited = ref
        .watch(favoritesListProvider)
        .any((f) => f.id == thread.scopedId);
    final archiveProgress = ref.watch(archiveProgressProvider);
    final autoRefresh = ref.watch(threadAutoRefreshProvider);
    final offlineOnly = ref.watch(offlineOnlyProvider);
    final matchingSnap = ref
        .watch(archiveSnapshotsProvider)
        .where(
          (s) =>
              s.sourceId == thread.sourceId &&
              s.boardId == thread.boardId &&
              s.threadId == thread.threadId,
        )
        .firstOrNull;
    final estimatedBytes = attachments.fold<int>(
      0,
      (sum, a) => sum + a.fileSizeBytes,
    );
    final costLabel = formatBytes(estimatedBytes);

    final isLocallyArchived = matchingSnap != null;
    final String statePillLabel;
    if (isSavedCopy || thread.isArchived) {
      statePillLabel = 'Archived';
    } else if (cacheNotice != null || offlineOnly) {
      final refTime = cacheNotice?.cachedAt ?? matchingSnap?.capturedAt;
      statePillLabel = refTime != null
          ? 'Saved · ${formatAge(refTime)}'
          : 'Offline';
    } else if (matchingSnap != null) {
      statePillLabel = 'Saved · ${formatAge(matchingSnap.capturedAt)}';
    } else {
      statePillLabel = 'Live';
    }

    final metaParts = <String>[
      '/${thread.boardId}/ #${thread.threadId}',
      '${thread.posts.length} posts',
      '${attachments.length} media',
      if (costLabel.isNotEmpty) 'Archive · $costLabel',
    ];

    final metaStyle = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);

    final titleRow = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          thread.displayTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 2),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              metaParts.join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: metaStyle,
            ),
            Text(' · ', style: metaStyle),
            Text(statePillLabel, style: metaStyle),
            if ((isLocallyArchived || thread.isArchived) &&
                statePillLabel != 'Archived') ...[
              Text(' · ', style: metaStyle),
              Text('Archived', style: metaStyle),
            ],
          ],
        ),
      ],
    );

    final actions = <Widget>[
      IconButton(
        visualDensity: VisualDensity.compact,
        icon: Icon(
          Icons.refresh_rounded,
          size: 20,
          color: offlineOnly
              ? colors.onSurfaceVariant.withValues(alpha: 0.4)
              : colors.onSurfaceVariant,
        ),
        tooltip: offlineOnly
            ? 'Refresh unavailable in Offline Mode'
            : 'Refresh Thread',
        onPressed: offlineOnly ? null : () => onRefresh(),
      ),
      IconButton(
        visualDensity: VisualDensity.compact,
        icon: Icon(
          isFavorited ? Icons.bookmark_rounded : Icons.bookmark_add_outlined,
          size: 20,
          color: isFavorited ? colors.primary : colors.onSurfaceVariant,
        ),
        tooltip: isFavorited ? 'Remove from Favorites' : 'Add to Favorites',
        onPressed: () {
          final saved = ref.read(libraryServiceProvider).toggleThread(thread);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                saved ? 'Saved to Favorites' : 'Removed from Favorites',
              ),
            ),
          );
        },
      ),
      IconButton(
        visualDensity: VisualDensity.compact,
        icon: Icon(
          isLocallyArchived
              ? Icons.inventory_2_rounded
              : Icons.archive_outlined,
          size: 22,
          color: isLocallyArchived ? colors.primary : null,
        ),
        tooltip: 'Archive Thread',
        onPressed: (archiveProgress?.isRunning ?? false)
            ? null
            : () {
                unawaited(
                  ref
                      .read(archiveProgressProvider.notifier)
                      .archiveThread(thread),
                );
              },
      ),
      if (ref.watch(archivesEnabledProvider))
        PopupMenuButton<ArchivePreservationMode>(
          icon: const Icon(Icons.save_alt_rounded),
          tooltip: 'Preserve Thread',
          onSelected: (mode) async {
            final svc = ref.read(archiveServiceProvider);
            await svc.preserveThread(thread, mode: mode);
            ref.read(archiveSnapshotsProvider.notifier).state = svc
                .getLocalSnapshots();
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    mode == ArchivePreservationMode.completeLocalArchive
                        ? 'Complete local archive saved'
                        : 'Thread snapshot saved locally',
                  ),
                ),
              );
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(
              value: ArchivePreservationMode.threadSnapshot,
              child: Text('Save Thread Snapshot'),
            ),
            PopupMenuItem(
              value: ArchivePreservationMode.completeLocalArchive,
              child: Text('Save Complete Archive (+ Media)'),
            ),
          ],
        ),
      PopupMenuButton<String>(
        tooltip: 'Thread tools',
        icon: const Icon(Icons.more_horiz_rounded, size: 22),
        onSelected: (value) {
          switch (value) {
            case 'top':
              onScrollTo(0);
            case 'bottom':
              onScrollTo(double.infinity);
            case 'auto':
              if (offlineOnly) return;
              ref.read(threadAutoRefreshProvider.notifier).state = !autoRefresh;
            case 'download':
              if (attachments.isEmpty) return;
              final svc = ref.read(downloadServiceProvider);
              final queued = svc.enqueueThreadBatch(thread);
              ref.read(downloadsListProvider.notifier).state = svc.getQueue();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Queued ${queued.length} attachments')),
              );
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'top', child: Text('Jump to Top')),
          const PopupMenuItem(value: 'bottom', child: Text('Jump to Bottom')),
          PopupMenuItem(
            value: 'auto',
            enabled: !offlineOnly,
            child: Text(
              offlineOnly
                  ? 'Auto-refresh unavailable in Offline Mode'
                  : (autoRefresh
                        ? 'Disable auto-refresh'
                        : 'Auto-refresh (45s)'),
            ),
          ),
          PopupMenuItem(
            value: 'download',
            enabled: attachments.isNotEmpty,
            child: const Text('Download All Media'),
          ),
        ],
      ),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          titleRow,
          const SizedBox(height: 4),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: actions),
          ),
        ],
      ),
    );
  }
}
