import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../../app/providers.dart';
import '../media/orbixa_cached_image.dart';
import '../media/thread_reels_screen.dart';

/// Catalog & paginated board browser with keyword content filtering.
class CatalogPane extends ConsumerStatefulWidget {
  const CatalogPane({super.key, this.onThreadSelected});

  final VoidCallback? onThreadSelected;

  @override
  ConsumerState<CatalogPane> createState() => _CatalogPaneState();
}

class _CatalogPaneState extends ConsumerState<CatalogPane> {
  final TextEditingController _filterCtrl = TextEditingController();

  @override
  void dispose() {
    _filterCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final board = ref.watch(selectedBoardProvider);
    final filter = ref.watch(catalogFilterProvider);
    if (_filterCtrl.text != filter) {
      _filterCtrl.value = TextEditingValue(
        text: filter,
        selection: TextSelection.collapsed(offset: filter.length),
      );
    }
    final muted = ref.watch(mutedKeywordsProvider);
    final usePaged = ref.watch(usePagedBoardViewProvider);
    final pageNum = ref.watch(boardPageNumberProvider);
    final activeThread = ref.watch(selectedThreadSummaryProvider);
    final favorites = ref.watch(favoritesListProvider);
    final favoriteIds = {for (final f in favorites) f.id};

    if (board == null) {
      return const Center(child: Text('Select a board to browse its catalog.'));
    }

    final AsyncValue<List<Thread>> threadsAsync = usePaged
        ? ref.watch(boardPageProvider).whenData((p) => p?.threads ?? const [])
        : ref.watch(catalogProvider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _filterCtrl,
                  decoration: InputDecoration(
                    hintText: 'Filter /${board.boardId}/...',
                    prefixIcon: const Icon(Icons.search),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) =>
                      ref.read(catalogFilterProvider.notifier).state = v,
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                icon: Icon(
                  usePaged ? Icons.view_list_rounded : Icons.grid_view_rounded,
                ),
                tooltip: usePaged ? 'Switch to Catalog' : 'Switch to Pages',
                onPressed: () =>
                    ref.read(usePagedBoardViewProvider.notifier).state =
                        !usePaged,
              ),
              IconButton(
                icon: const Icon(Icons.amp_stories_rounded),
                tooltip: 'Immersive Reels',
                onPressed: () {
                  final list = threadsAsync.value ?? const <Thread>[];
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ThreadReelsScreen(
                        board: board,
                        threads: list,
                        onOpenThread: (thread) {
                          ref
                                  .read(selectedThreadSummaryProvider.notifier)
                                  .state =
                              thread;
                          widget.onThreadSelected?.call();
                        },
                      ),
                    ),
                  );
                },
              ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded),
                tooltip: 'Refresh',
                onPressed: () {
                  if (usePaged) {
                    ref.invalidate(boardPageProvider);
                  } else {
                    ref.invalidate(catalogProvider);
                  }
                },
              ),
            ],
          ),
        ),
        if (usePaged)
          Padding(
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
                Text('Page $pageNum / ${board.pages}'),
                OutlinedButton.icon(
                  onPressed: pageNum < board.pages
                      ? () => ref.read(boardPageNumberProvider.notifier).state =
                            pageNum + 1
                      : null,
                  icon: const Icon(Icons.chevron_right),
                  label: const Text('Next'),
                ),
              ],
            ),
          ),
        Expanded(
          child: threadsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Failed to load threads: $err'),
              ),
            ),
            data: (threads) {
              final q = filter.trim().toLowerCase();
              final filtered = threads.where((t) {
                final title = t.displayTitle.toLowerCase();
                final body = t.opPost.commentText.toLowerCase();
                if (muted.any(
                  (kw) =>
                      kw.isNotEmpty &&
                      (title.contains(kw.toLowerCase()) ||
                          body.contains(kw.toLowerCase())),
                )) {
                  return false;
                }
                if (q.isEmpty) return true;
                return title.contains(q) || body.contains(q);
              }).toList();

              if (filtered.isEmpty) {
                return const Center(child: Text('No matching threads.'));
              }

              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                itemCount: filtered.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final thread = filtered[index];
                  final selected = activeThread?.scopedId == thread.scopedId;
                  final thumb = thread.opPost.attachments.isNotEmpty
                      ? thread.opPost.attachments.first.thumbnailUrl
                      : null;

                  return Card(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: selected
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).dividerColor,
                        width: selected ? 1.5 : 1,
                      ),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        ref.read(selectedThreadSummaryProvider.notifier).state =
                            thread;
                        widget.onThreadSelected?.call();
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (thumb != null) ...[
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: OrbixaCachedImage(
                                  url: thumb,
                                  width: 68,
                                  height: 68,
                                  fit: BoxFit.cover,
                                  errorWidget: Container(
                                    width: 68,
                                    height: 68,
                                    color: Colors.black26,
                                    child: const Icon(
                                      Icons.image_not_supported,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                            ],
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    thread.displayTitle,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    thread.opPost.commentText,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'R: ${thread.replyCount} • I: ${thread.imageCount}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.primary,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: Icon(
                                favoriteIds.contains(thread.scopedId)
                                    ? Icons.bookmark_rounded
                                    : Icons.bookmark_border_rounded,
                                color: favoriteIds.contains(thread.scopedId)
                                    ? Theme.of(context).colorScheme.primary
                                    : null,
                              ),
                              tooltip: favoriteIds.contains(thread.scopedId)
                                  ? 'Remove from Favorites'
                                  : 'Save to Favorites',
                              onPressed: () {
                                final db = ref.read(databaseProvider);
                                if (favoriteIds.contains(thread.scopedId)) {
                                  db.removeFavorite(thread.scopedId);
                                } else {
                                  db.upsertFavorite(
                                    Favorite(
                                      id: thread.scopedId,
                                      kind: FavoriteKind.thread,
                                      sourceId: thread.sourceId,
                                      boardId: thread.boardId,
                                      threadId: thread.threadId,
                                      title: thread.displayTitle,
                                      subtitle:
                                          '/${thread.boardId}/ • ${thread.replyCount} replies',
                                      thumbnailUrl: thumb,
                                      createdAt: DateTime.now(),
                                    ),
                                  );
                                }
                                ref.read(favoritesListProvider.notifier).state =
                                    db.getFavorites();
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
