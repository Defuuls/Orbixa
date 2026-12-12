import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
                          child: Text(
                            s.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (id) {
                    if (id == null) return;
                    final next = sources.firstWhere((s) => s.id == id);
                    ref.read(selectedSourceProvider.notifier).state = next;
                    ref.read(selectedBoardProvider.notifier).state = null;
                    ref.read(selectedThreadSummaryProvider.notifier).state = null;
                  },
                ),
              ),
              const SizedBox(width: 8),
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
              return ListView.builder(
                itemCount: visible.length,
                itemBuilder: (context, index) {
                  final board = visible[index];
                  final isSelected = selectedBoard?.scopedId == board.scopedId;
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
                    trailing: board.isNsfw
                        ? const Chip(
                            label: Text('18+'),
                            visualDensity: VisualDensity.compact,
                          )
                        : null,
                    onTap: () {
                      ref.read(selectedBoardProvider.notifier).state = board;
                      ref.read(selectedThreadSummaryProvider.notifier).state =
                          null;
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
      final source = await ref.read(discoveryServiceProvider).registerManualSource(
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
