import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/library_service.dart';
import '../../app/providers.dart';

/// Filter field and layout buttons above the feed.
class CatalogToolbar extends ConsumerWidget {
  const CatalogToolbar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.board,
    required this.viewMode,
    required this.onRefresh,
  });

  final TextEditingController controller;
  final FocusNode focusNode;

  /// The open board, or null for all starred boards.
  final Board? board;
  final CatalogViewMode viewMode;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final board = this.board;
    final filter = ref.watch(catalogFilterProvider);
    final usePaged = ref.watch(usePagedBoardViewProvider);
    final cardStyle = ref.watch(catalogCardStyleProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              decoration: InputDecoration(
                hintText: board == null
                    ? 'Filter ${ref.watch(starredBoardsProvider).length} starred boards...'
                    : 'Filter /${board.boardId}/...',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: filter.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        tooltip: 'Clear filter',
                        onPressed: () {
                          controller.clear();
                          ref.read(catalogFilterProvider.notifier).state = '';
                        },
                      )
                    : null,
                isDense: true,
              ),
              onChanged: (v) =>
                  ref.read(catalogFilterProvider.notifier).state = v,
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(
              viewMode == CatalogViewMode.masonryGrid
                  ? Icons.view_list_rounded
                  : Icons.dashboard_rounded,
              size: 22,
            ),
            tooltip: viewMode == CatalogViewMode.masonryGrid
                ? 'Switch to Timeline View'
                : 'Switch to Media Grid View',
            onPressed: () {
              final next = viewMode == CatalogViewMode.masonryGrid
                  ? CatalogViewMode.compactList
                  : CatalogViewMode.masonryGrid;
              ref.read(catalogViewModeProvider.notifier).state = next;
              if (board != null) {
                final profiles = Map<String, String>.from(
                  ref.read(boardLayoutProfilesProvider),
                );
                profiles[board.scopedId] = next == CatalogViewMode.compactList
                    ? 'compact'
                    : 'masonry';
                ref.read(boardLayoutProfilesProvider.notifier).state = profiles;
              }
            },
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(
              cardStyle == CatalogCardStyle.fullHeightMedia
                  ? Icons.view_agenda_rounded
                  : Icons.view_day_outlined,
              size: 22,
            ),
            tooltip: cardStyle == CatalogCardStyle.fullHeightMedia
                ? 'Switch to Compact Card View'
                : 'Switch to Full-Height Card View',
            onPressed: () {
              ref
                  .read(catalogCardStyleProvider.notifier)
                  .state = cardStyle == CatalogCardStyle.fullHeightMedia
                  ? CatalogCardStyle.compact
                  : CatalogCardStyle.fullHeightMedia;
            },
          ),
          if (board != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: Icon(
                usePaged ? Icons.view_list_rounded : Icons.grid_view_rounded,
                size: 22,
              ),
              tooltip: usePaged ? 'Switch to Catalog' : 'Switch to Pages',
              onPressed: () =>
                  ref.read(usePagedBoardViewProvider.notifier).state =
                      !usePaged,
            ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.refresh_rounded, size: 22),
            tooltip: 'Refresh',
            onPressed: onRefresh,
          ),
        ],
      ),
    );
  }
}

/// Tabs of the starred boards, and a chip that brings hidden threads back.
class CatalogBoardTabs extends ConsumerWidget {
  const CatalogBoardTabs({super.key, required this.board, this.onSelected});

  /// The open board, or null for all starred boards.
  final Board? board;

  /// Called after a tab picked another board.
  final VoidCallback? onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final starredBoards = ref.watch(starredBoardsProvider);
    final hiddenThreadIds = ref.watch(hiddenThreadIdsProvider);
    if (starredBoards.isEmpty && hiddenThreadIds.isEmpty) {
      return const Divider(height: 1, thickness: 1);
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            if (hiddenThreadIds.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: ActionChip(
                  avatar: const Icon(Icons.visibility_off_outlined, size: 16),
                  label: Text('${hiddenThreadIds.length} hidden • Show'),
                  tooltip: 'Restore hidden threads',
                  onPressed: () {
                    ref.read(hiddenThreadIdsProvider.notifier).state =
                        const <String>[];
                  },
                ),
              ),
              if (starredBoards.isNotEmpty) const SizedBox(width: 8),
            ],
            if (starredBoards.isNotEmpty)
              _CatalogBoardTab(
                label: 'All Starred (${starredBoards.length})',
                selected: board == null,
                onTap: () {
                  ref
                      .read(libraryServiceProvider)
                      .openBoard(null, keepThreadAndFilter: true);
                  onSelected?.call();
                },
              ),
            for (final fav in starredBoards)
              _CatalogBoardTab(
                label: '/${fav.boardId}/',
                selected: board?.scopedId == '${fav.sourceId}:${fav.boardId}',
                onTap: () {
                  ref
                      .read(libraryServiceProvider)
                      .openFavoriteBoard(fav, keepThreadAndFilter: true);
                  onSelected?.call();
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// Previous and next buttons of a board that is read page by page.
class CatalogPageBar extends ConsumerWidget {
  const CatalogPageBar({super.key, required this.pageCount});

  final int pageCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pageNum = ref.watch(boardPageNumberProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          OutlinedButton.icon(
            onPressed: pageNum > 1
                ? () => ref.read(boardPageNumberProvider.notifier).state =
                      pageNum - 1
                : null,
            icon: const Icon(Icons.chevron_left),
            label: const Text('Prev'),
          ),
          Flexible(
            child: Text(
              'Page $pageNum / $pageCount',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ),
          OutlinedButton.icon(
            onPressed: pageNum < pageCount
                ? () => ref.read(boardPageNumberProvider.notifier).state =
                      pageNum + 1
                : null,
            icon: const Icon(Icons.chevron_right),
            label: const Text('Next'),
          ),
        ],
      ),
    );
  }
}

/// Says which starred boards did not load.
class CatalogFailureBar extends StatelessWidget {
  const CatalogFailureBar({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Material(
        color: Theme.of(
          context,
        ).colorScheme.errorContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                size: 18,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              TextButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ),
        ),
      ),
    );
  }
}

class _CatalogBoardTab extends StatelessWidget {
  const _CatalogBoardTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? colors.onSurface : colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              height: 3,
              width: selected ? 32 : 0,
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
