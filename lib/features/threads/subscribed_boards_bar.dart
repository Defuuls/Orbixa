import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/library_service.dart';
import '../../app/providers.dart';

/// Chips of the starred boards. Empty when there are none.
class SubscribedBoardsBar extends ConsumerWidget {
  const SubscribedBoardsBar({super.key, this.onBrowse});

  /// Called after a chip selected a board.
  final VoidCallback? onBrowse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final starred = ref.watch(starredBoardsProvider);
    if (starred.isEmpty) return const SizedBox.shrink();
    final board = ref.watch(selectedBoardProvider);

    void browse(Favorite? favorite) {
      final library = ref.read(libraryServiceProvider);
      if (favorite == null) {
        library.openBoard(null);
      } else {
        library.openFavoriteBoard(favorite);
      }
      onBrowse?.call();
    }

    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              ChoiceChip(
                label: Text('All Starred (${starred.length})'),
                selected: board == null,
                tooltip: 'Browse all subscribed boards',
                onSelected: (_) => browse(null),
              ),
              for (final favorite in starred) ...[
                const SizedBox(width: 6),
                ChoiceChip(
                  label: Text('/${favorite.boardId}/'),
                  selected:
                      board?.scopedId ==
                      '${favorite.sourceId}:${favorite.boardId}',
                  tooltip: 'Browse /${favorite.boardId}/',
                  onSelected: (_) => browse(favorite),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
