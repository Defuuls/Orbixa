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

    final colors = Theme.of(context).colorScheme;
    final chipPadding = const EdgeInsets.symmetric(horizontal: 8);
    final labelStyle = Theme.of(
      context,
    ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600);

    return Material(
      color: colors.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              ChoiceChip(
                label: Text('All Starred (${starred.length})'),
                labelStyle: labelStyle,
                labelPadding: chipPadding,
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                selected: board == null,
                tooltip: 'Browse all subscribed boards',
                onSelected: (_) => browse(null),
              ),
              for (final favorite in starred) ...[
                const SizedBox(width: 6),
                ChoiceChip(
                  label: Text('/${favorite.boardId}/'),
                  labelStyle: labelStyle,
                  labelPadding: chipPadding,
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
