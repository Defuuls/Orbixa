import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/format.dart';
import '../../app/orbixa_icons.dart';
import '../../app/post_actions.dart';
import '../../app/providers.dart';
import '../../app/widgets/refresh_pill.dart';
import 'thread_refresh.dart';

/// One row above the posts of a thread: its counts, a few buttons and a menu.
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
    this.onRetryPictures,
    this.showTitle = true,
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

  /// Replies that wait to be shown. The button for them takes the place of the
  /// summary where there is little room, so it covers no post and moves none.
  final int newReplyCount;
  final VoidCallback onShowNewReplies;
  final VoidCallback? onRetryPictures;

  /// Whether the title shows here. A phone page has it in the bar above.
  final bool showTitle;

  /// Room for the new replies button, kept when there is none.
  static const double _height = 48;

  /// From here on, "Refresh" has its own button. Below, pulling the list down
  /// does the same, and the menu has it too.
  static const double _wideWidth = 480;

  /// Below this the buttons go under the summary.
  static const double _narrowWidth = 240;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final isBookmarked = ref
        .watch(favoritesListProvider)
        .any((f) => f.id == thread.scopedId);
    final archiveProgress = ref.watch(archiveProgressProvider);
    final autoRefresh = ref.watch(threadAutoRefreshProvider);
    final offlineOnly = ref.watch(offlineOnlyProvider);
    final archivesEnabled = ref.watch(archivesEnabledProvider);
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

    final postCount = thread.posts.length;
    final mediaCount = attachments.length;
    final subject = thread.displayTitle.trim();
    final metaParts = <String>[
      '/${thread.boardId}/',
      if (!showTitle && subject.isNotEmpty) subject,
      postCount == 1 ? '1 post' : '$postCount posts',
      mediaCount == 1 ? '1 media' : '$mediaCount media',
    ];

    final metaStyle = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);

    final summary = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showTitle)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => ref.read(threadHeaderTapProvider.notifier).state++,
            child: Text(
              thread.displayTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        Text(
          [
            ...metaParts,
            statePillLabel,
            if ((isLocallyArchived || thread.isArchived) &&
                statePillLabel != 'Archived')
              'Archived',
          ].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: metaStyle,
        ),
      ],
    );
    final newReplies = newReplyCount == 0
        ? null
        : RefreshPill(
            key: const ValueKey('thread_refresh_pill'),
            icon: OrbixaIcons.arrowDown,
            label: newRepliesLabel(newReplyCount),
            onPressed: onShowNewReplies,
          );

    void archive() => unawaited(
      ref.read(archiveProgressProvider.notifier).archiveThread(thread),
    );

    Future<void> preserve(ArchivePreservationMode mode) async {
      final svc = ref.read(archiveServiceProvider);
      await svc.preserveThread(thread, mode: mode);
      ref.read(archiveSnapshotsProvider.notifier).state = svc
          .getLocalSnapshots();
      if (!context.mounted) return;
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

    void downloadAll() {
      final svc = ref.read(downloadServiceProvider);
      final queued = svc.enqueueThreadBatch(thread);
      ref.read(downloadsListProvider.notifier).state = svc.getQueue();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Queued ${queued.length} attachments')),
      );
    }

    PopupMenuItem<VoidCallback> item(
      String label,
      VoidCallback onSelected, {
      bool enabled = true,
    }) =>
        PopupMenuItem(value: onSelected, enabled: enabled, child: Text(label));

    final menu = PopupMenuButton<VoidCallback>(
      tooltip: 'Thread tools',
      icon: const Icon(OrbixaIcons.more, size: 22),
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        CheckedPopupMenuItem<VoidCallback>(
          value: onToggleMediaOnly,
          checked: mediaOnly,
          child: const Text('Media only'),
        ),
        const PopupMenuDivider(),
        item(
          isBookmarked ? 'Remove bookmark' : 'Bookmark',
          () => toggleBookmark(context, ref, thread),
        ),
        item(
          offlineOnly
              ? 'Refresh unavailable in Offline Mode'
              : 'Refresh Thread',
          onRefresh,
          enabled: !offlineOnly,
        ),
        item(
          offlineOnly
              ? 'Auto-refresh unavailable in Offline Mode'
              : (autoRefresh ? 'Disable auto-refresh' : 'Auto-refresh (45s)'),
          () =>
              ref.read(threadAutoRefreshProvider.notifier).state = !autoRefresh,
          enabled: !offlineOnly,
        ),
        item('Jump to Top', () => onScrollTo(0)),
        item('Jump to Bottom', () => onScrollTo(double.infinity)),
        const PopupMenuDivider(),
        item(
          estimatedBytes > 0
              ? 'Archive Thread (${formatBytes(estimatedBytes)})'
              : 'Archive Thread',
          archive,
          enabled: !(archiveProgress?.isRunning ?? false),
        ),
        if (archivesEnabled) ...[
          item(
            'Save Thread Snapshot',
            () => unawaited(preserve(ArchivePreservationMode.threadSnapshot)),
          ),
          item(
            'Save Complete Archive (+ Media)',
            () => unawaited(
              preserve(ArchivePreservationMode.completeLocalArchive),
            ),
          ),
        ],
        item(
          'Download All Media',
          downloadAll,
          enabled: attachments.isNotEmpty,
        ),
        if (onRetryPictures != null && attachments.isNotEmpty)
          item('Retry pictures', onRetryPictures!),
      ],
    );

    Widget button({
      required IconData icon,
      required String tooltip,
      required VoidCallback? onPressed,
      bool? isOn,
    }) => IconButton(
      visualDensity: VisualDensity.compact,
      isSelected: isOn,
      icon: Icon(
        icon,
        size: 20,
        color: onPressed == null
            ? colors.onSurfaceVariant.withValues(alpha: 0.4)
            : (isOn ?? false)
            ? colors.primary
            : colors.onSurfaceVariant,
      ),
      tooltip: tooltip,
      onPressed: onPressed,
    );

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= _wideWidth;
          final isNarrow = constraints.maxWidth < _narrowWidth;
          final info = ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _height),
            child: isWide
                ? Row(
                    children: [
                      Expanded(child: summary),
                      if (newReplies != null) ...[
                        const SizedBox(width: 8),
                        newReplies,
                      ],
                    ],
                  )
                : Stack(
                    alignment: AlignmentDirectional.centerStart,
                    children: [
                      Visibility(
                        visible: newReplies == null,
                        maintainSize: true,
                        maintainAnimation: true,
                        maintainState: true,
                        child: summary,
                      ),
                      if (newReplies != null)
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: constraints.maxWidth,
                          ),
                          child: newReplies,
                        ),
                    ],
                  ),
          );
          final buttons = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              button(
                icon: isBookmarked
                    ? OrbixaIcons.bookmarkFilled
                    : OrbixaIcons.bookmark,
                tooltip: isBookmarked ? 'Remove bookmark' : 'Bookmark',
                isOn: isBookmarked,
                onPressed: () => toggleBookmark(context, ref, thread),
              ),
              button(
                icon: mediaOnly ? OrbixaIcons.mediaLit : OrbixaIcons.media,
                tooltip: mediaOnly ? 'Show all posts' : 'Media only',
                isOn: mediaOnly,
                onPressed: onToggleMediaOnly,
              ),
              if (mediaOnly)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(
                    'Media only',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              menu,
            ],
          );
          if (isNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 16, right: 8),
                  child: info,
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: buttons,
                ),
              ],
            );
          }
          return Padding(
            padding: const EdgeInsets.only(left: 16, right: 8),
            child: Row(
              children: [
                Expanded(child: info),
                const SizedBox(width: 4),
                buttons,
              ],
            ),
          );
        },
      ),
    );
  }
}
