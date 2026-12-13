import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../../app/providers.dart';

/// Source & Board discovery panel (left column on tablet, tab on phone).
class BoardsPane extends ConsumerWidget {
  const BoardsPane({super.key, this.onBoardSelected});

  final VoidCallback? onBoardSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = ref.watch(sourcesProvider);
    final selectedSource = ref.watch(selectedSourceProvider);
    final selectedBoard = ref.watch(selectedBoardProvider);
    final showNsfw = ref.watch(showNsfwBoardsProvider);
    final boardsAsync = ref.watch(boardsProvider);
    final favorites = ref.watch(favoritesListProvider);
    final subscribedBoardIds = {
      for (final f in favorites)
        if (f.kind == FavoriteKind.board) '${f.sourceId}:${f.boardId}',
    };

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: selectedSource?.id,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Imageboard Source',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: sources
                      .map(
                        (s) => DropdownMenuItem(
                          value: s.id,
                          child: Text(s.name, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (id) {
                    if (id == null) return;
                    final next = sources.firstWhere((s) => s.id == id);
                    ref.read(selectedSourceProvider.notifier).state = next;
                    ref.read(selectedBoardProvider.notifier).state = null;
                    ref.read(selectedThreadSummaryProvider.notifier).state =
                        null;
                  },
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                icon: const Icon(Icons.sync_rounded),
                tooltip: 'Sync from imageboards.net',
                onPressed: () async {
                  try {
                    final result = await ref
                        .read(discoveryServiceProvider)
                        .syncFromImageboardsNet();
                    ref.read(sourcesProvider.notifier).state = result.sources;
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            result.addedCount == 0
                                ? 'Directory up to date (${result.sources.length} sources)'
                                : 'Added ${result.addedCount} imageboards from imageboards.net',
                          ),
                        ),
                      );
                    }
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Sync failed: $e')),
                      );
                    }
                  }
                },
              ),
              const SizedBox(width: 6),
              IconButton.filledTonal(
                icon: const Icon(Icons.add_link_rounded),
                tooltip: 'Register Manual Source',
                onPressed: () => _showAddSourceDialog(context, ref),
              ),
            ],
          ),
        ),
        SwitchListTile(
          dense: true,
          title: const Text('Show NSFW Boards'),
          value: showNsfw,
          onChanged: (v) => ref.read(showNsfwBoardsProvider.notifier).state = v,
        ),
        const Divider(height: 1),
        Expanded(
          child: boardsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_rounded, size: 40),
                    const SizedBox(height: 8),
                    Text(
                      'Could not load boards:\n$err',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton.tonal(
                      onPressed: () => ref.invalidate(boardsProvider),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
            data: (boards) {
              final visible = showNsfw
                  ? boards
                  : boards.where((b) => !b.isNsfw).toList();
              if (visible.isEmpty) {
                return const Center(child: Text('No boards available.'));
              }
              // Show subscribed boards first while preserving original order.
              visible.sort((a, b) {
                final aSub = subscribedBoardIds.contains(a.scopedId) ? 0 : 1;
                final bSub = subscribedBoardIds.contains(b.scopedId) ? 0 : 1;
                return aSub.compareTo(bSub);
              });
              return ListView.builder(
                itemCount: visible.length,
                itemBuilder: (context, index) {
                  final board = visible[index];
                  final isSelected = selectedBoard?.scopedId == board.scopedId;
                  final isSubscribed = subscribedBoardIds.contains(
                    board.scopedId,
                  );
                  return ListTile(
                    selected: isSelected,
                    leading: CircleAvatar(
                      radius: 16,
                      child: Text(
                        board.boardId.length > 3
                            ? board.boardId.substring(0, 3)
                            : board.boardId,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                    title: Text('/${board.boardId}/ — ${board.title}'),
                    subtitle: board.description.isNotEmpty
                        ? Text(
                            board.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          )
                        : null,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (board.isNsfw)
                          const Padding(
                            padding: EdgeInsets.only(right: 4),
                            child: Chip(
                              label: Text('18+'),
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        IconButton(
                          icon: Icon(
                            isSubscribed
                                ? Icons.star_rounded
                                : Icons.star_outline_rounded,
                            color: isSubscribed
                                ? Theme.of(context).colorScheme.primary
                                : null,
                          ),
                          tooltip: isSubscribed
                              ? 'Unsubscribe from /${board.boardId}/'
                              : 'Subscribe to /${board.boardId}/',
                          onPressed: () {
                            final db = ref.read(databaseProvider);
                            final favId = 'board:${board.scopedId}';
                            if (isSubscribed) {
                              db.removeFavorite(favId);
                            } else {
                              db.upsertFavorite(
                                Favorite(
                                  id: favId,
                                  kind: FavoriteKind.board,
                                  sourceId: board.sourceId,
                                  boardId: board.boardId,
                                  title: '/${board.boardId}/ — ${board.title}',
                                  subtitle:
                                      selectedSource?.name ?? board.sourceId,
                                  createdAt: DateTime.now(),
                                ),
                              );
                            }
                            ref.read(favoritesListProvider.notifier).state = db
                                .getFavorites();
                          },
                        ),
                      ],
                    ),
                    onTap: () {
                      ref.read(selectedBoardProvider.notifier).state = board;
                      ref.read(selectedThreadSummaryProvider.notifier).state =
                          null;
                      ref.read(catalogFilterProvider.notifier).state = '';
                      ref.read(boardPageNumberProvider.notifier).state = 1;
                      onBoardSelected?.call();
                    },
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _showAddSourceDialog(BuildContext context, WidgetRef ref) async {
    final urlController = TextEditingController();
    final nameController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Register Imageboard Source'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: urlController,
              decoration: const InputDecoration(
                labelText: 'Base URL (HTTPS)',
                hintText: 'https://example-board.org',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: nameController,
              decoration: const InputDecoration(
                labelText: 'Display Name (optional)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Verify & Add'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final source = await ref
          .read(discoveryServiceProvider)
          .registerManualSource(
            urlController.text,
            customName: nameController.text,
          );
      final updated = ref.read(databaseProvider).getSources();
      ref.read(sourcesProvider.notifier).state = updated;
      ref.read(selectedSourceProvider.notifier).state = source;
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Registration blocked/failed: $e')),
        );
      }
    }
  }
}
