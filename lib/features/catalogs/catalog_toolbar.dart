import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/library_service.dart';
import '../../app/orbixa_icons.dart';
import '../../app/providers.dart';
import '../../app/widgets/orbixa_search_field.dart';
import '../../app/widgets/orbixa_tab_strip.dart';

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
    final filterProvider = catalogFilterProvider(
      board == null ? null : boardKeyOf(board),
    );
    final usePaged = ref.watch(usePagedBoardViewProvider);
    final cardStyle = ref.watch(catalogCardStyleProvider);
    final starredCount = ref.watch(starredBoardsProvider).length;
    final boardHint = board == null ? null : 'Filter /${board.boardId}/...';
    final starredHint = starredCount == 1
        ? 'Filter 1 starred board...'
        : 'Filter $starredCount starred boards...';
    final shortStarredHint = starredCount == 1
        ? 'Filter 1 board...'
        : 'Filter $starredCount boards...';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // The iPad catalog column is about 360px, which cuts the long hint.
          final hint =
              boardHint ??
              (constraints.maxWidth < 400 ? shortStarredHint : starredHint);
          return Row(
            children: [
              Expanded(
                child: OrbixaSearchField(
                  controller: controller,
                  focusNode: focusNode,
                  hintText: hint,
                  onChanged: (v) => ref.read(filterProvider.notifier).state = v,
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                icon: Icon(
                  viewMode == CatalogViewMode.masonryGrid
                      ? OrbixaIcons.list
                      : OrbixaIcons.dashboard,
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
                    profiles[board.scopedId] =
                        next == CatalogViewMode.compactList
                        ? 'compact'
                        : 'masonry';
                    ref.read(boardLayoutProfilesProvider.notifier).state =
                        profiles;
                  }
                },
              ),
              PopupMenuButton<VoidCallback>(
                tooltip: 'Catalog tools',
                icon: const Icon(OrbixaIcons.more, size: 22),
                onSelected: (action) => action(),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: () {
                      ref
                          .read(catalogCardStyleProvider.notifier)
                          .state = cardStyle == CatalogCardStyle.fullHeightMedia
                          ? CatalogCardStyle.compact
                          : CatalogCardStyle.fullHeightMedia;
                      if (viewMode != CatalogViewMode.compactList) {
                        ref.read(catalogViewModeProvider.notifier).state =
                            CatalogViewMode.compactList;
                        if (board != null) {
                          final profiles = Map<String, String>.from(
                            ref.read(boardLayoutProfilesProvider),
                          );
                          profiles[board.scopedId] = 'compact';
                          ref.read(boardLayoutProfilesProvider.notifier).state =
                              profiles;
                        }
                      }
                    },
                    child: Text(
                      cardStyle == CatalogCardStyle.fullHeightMedia
                          ? 'Switch to Compact Card View'
                          : 'Switch to Full-Height Card View',
                    ),
                  ),
                  if (board != null)
                    PopupMenuItem(
                      value: () =>
                          ref.read(usePagedBoardViewProvider.notifier).state =
                              !usePaged,
                      child: Text(
                        usePaged ? 'Switch to Catalog' : 'Switch to Pages',
                      ),
                    ),
                ],
              ),
              IconButton(
                icon: const Icon(OrbixaIcons.refresh, size: 22),
                tooltip: 'Refresh',
                onPressed: onRefresh,
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Tabs of the starred boards, and a chip that brings hidden threads back.
class CatalogBoardTabs extends ConsumerWidget {
  const CatalogBoardTabs({
    super.key,
    required this.board,
    this.showBoards = true,
    this.onSelected,
    this.trailing,
  });

  /// The open board, or null for all starred boards.
  final Board? board;

  /// Whether to show the tabs, or only the chip.
  final bool showBoards;

  /// Called after a tab picked another board.
  final VoidCallback? onSelected;

  /// Stays at the end while the tabs scroll.
  final Widget? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final starredBoards = showBoards
        ? ref.watch(starredBoardsProvider)
        : const <Favorite>[];
    final hiddenThreadIds = ref.watch(hiddenThreadIdsProvider);
    if (starredBoards.isEmpty && hiddenThreadIds.isEmpty) {
      if (trailing == null) {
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
        child: Align(alignment: Alignment.centerRight, child: trailing),
      );
    }
    final tabs = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          if (hiddenThreadIds.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: ActionChip(
                avatar: const Icon(OrbixaIcons.visibilityOff, size: 16),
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
            OrbixaTextTab(
              label: _boardTabLabel(
                'All',
                _unreadRepliesOnBoards(ref, starredBoards),
              ),
              selected: board == null,
              onTap: () {
                ref
                    .read(libraryServiceProvider)
                    .openBoard(null, keepThreadAndFilter: true);
                onSelected?.call();
              },
            ),
          for (final fav in starredBoards)
            OrbixaTextTab(
              label: _boardTabLabel(
                '/${fav.boardId}/',
                _unreadRepliesOnBoard(ref, fav.sourceId, fav.boardId),
              ),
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
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
      ),
      child: trailing == null
          ? tabs
          : Row(
              children: [
                Expanded(child: tabs),
                trailing!,
              ],
            ),
    );
  }
}

String _boardTabLabel(String name, int unread) =>
    unread > 0 ? '$name · $unread new' : name;

int _unreadRepliesOnBoards(WidgetRef ref, List<Favorite> boards) {
  var total = 0;
  for (final board in boards) {
    total += _unreadRepliesOnBoard(ref, board.sourceId, board.boardId);
  }
  return total;
}

/// New replies on threads of [boardId] that were read before.
int _unreadRepliesOnBoard(WidgetRef ref, String sourceId, String boardId) {
  final history = ref.watch(historyProvider);
  final db = ref.watch(databaseProvider);
  var unread = 0;
  for (final entry in history) {
    if (entry.sourceId != sourceId || entry.boardId != boardId) continue;
    if ((entry.lastReadPostId ?? '').isEmpty) continue;
    final cached = db.getCachedThread(sourceId, boardId, entry.threadId);
    if (cached == null || cached.posts.isEmpty) continue;
    final readReplies = (cached.posts.length - 1).clamp(0, 999999);
    final replyCount = cached.replyCount;
    if (replyCount > readReplies) unread += replyCount - readReplies;
  }
  return unread;
}

/// Previous and next buttons of a board that is read page by page.
class CatalogPageBar extends ConsumerWidget {
  const CatalogPageBar({
    super.key,
    required this.board,
    required this.pageCount,
  });

  final BoardKey board;
  final int pageCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = boardPageNumberProvider(board);
    final pageNum = ref.watch(page);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          OutlinedButton.icon(
            onPressed: pageNum > 1
                ? () => ref.read(page.notifier).state = pageNum - 1
                : null,
            icon: const Icon(OrbixaIcons.chevronLeft),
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
                ? () => ref.read(page.notifier).state = pageNum + 1
                : null,
            icon: const Icon(OrbixaIcons.chevronRight),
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
                OrbixaIcons.warning,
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
