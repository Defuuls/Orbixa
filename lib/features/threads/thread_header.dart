import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/format.dart';
import '../../app/post_actions.dart';
import '../../app/providers.dart';
import '../../app/widgets/refresh_pill.dart';
import 'thread_refresh.dart';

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
    required this.mediaOnly,
    required this.onToggleMediaOnly,
    required this.newReplyCount,
    required this.onShowNewReplies,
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

  /// True while only posts with media are listed.
  final bool mediaOnly;
  final VoidCallback onToggleMediaOnly;

  /// Replies that wait to be shown. The button for them sits beside the title,
  /// so it covers no post and moves none when it appears.
  final int newReplyCount;
  final VoidCallback onShowNewReplies;

  /// Room for the new replies button, kept when there is none.
  static const double _titleHeight = 48;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final isBookmarked = ref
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
      if (estimatedBytes > 0) 'Archive · ${formatBytes(estimatedBytes)}',
    ];

    final metaStyle = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);

    final hasPhoneAppBar =
        (Scaffold.maybeOf(context)?.hasAppBar ?? false) &&
        MediaQuery.sizeOf(context).width < 600;
    final showTitle = !hasPhoneAppBar;
    final metaLine = Wrap(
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
    );

    final titleRow = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _titleHeight),
          child: LayoutBuilder(
            builder: (context, constraints) => Row(
              children: [
                Expanded(
                  child: showTitle
                      ? Text(
                          thread.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        )
                      : metaLine,
                ),
                if (newReplyCount > 0)
                  Container(
                    padding: const EdgeInsets.only(left: 8),
                    constraints: BoxConstraints(maxWidth: constraints.maxWidth),
                    child: RefreshPill(
                      key: const ValueKey('thread_refresh_pill'),
                      icon: Icons.arrow_downward_rounded,
                      label: newRepliesLabel(newReplyCount),
                      onPressed: onShowNewReplies,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (showTitle) metaLine,
      ],
    );

    const buttonConstraints = BoxConstraints.tightFor(width: 34, height: 34);
    final actions = <Widget>[
      IconButton(
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: buttonConstraints,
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
        padding: EdgeInsets.zero,
        constraints: buttonConstraints,
        icon: Icon(
          isBookmarked ? Icons.bookmark_rounded : Icons.bookmark_add_outlined,
          size: 20,
          color: isBookmarked ? colors.primary : colors.onSurfaceVariant,
        ),
        tooltip: isBookmarked ? 'Remove bookmark' : 'Bookmark',
        onPressed: () => toggleBookmark(context, ref, thread),
      ),
      IconButton(
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: buttonConstraints,
        icon: Icon(
          isLocallyArchived
              ? Icons.inventory_2_rounded
              : Icons.archive_outlined,
          size: 20,
          color: isLocallyArchived ? colors.primary : colors.onSurfaceVariant,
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
          icon: Icon(
            Icons.save_alt_rounded,
            size: 20,
            color: colors.onSurfaceVariant,
          ),
          padding: EdgeInsets.zero,
          style: IconButton.styleFrom(
            minimumSize: const Size(34, 34),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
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
        icon: Icon(
          Icons.more_horiz_rounded,
          size: 20,
          color: colors.onSurfaceVariant,
        ),
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(
          minimumSize: const Size(34, 34),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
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
      padding: const EdgeInsets.fromLTRB(16, 0, 12, 4),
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
          const SizedBox(height: 2),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(mainAxisSize: MainAxisSize.min, children: actions),
              ),
              FilterChip(
                selected: mediaOnly,
                showCheckmark: false,
                avatar: Icon(
                  Icons.perm_media_outlined,
                  size: 16,
                  color: mediaOnly ? colors.primary : colors.onSurfaceVariant,
                ),
                label: const Text('Media only'),
                labelStyle: Theme.of(context).textTheme.labelMedium,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onSelected: (_) => onToggleMediaOnly(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
