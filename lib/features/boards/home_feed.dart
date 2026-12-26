import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/providers.dart';
import '../../app/widgets/orbixa_search_field.dart';
import '../catalogs/catalog_pane.dart';
import 'boards_pane.dart';

/// What Home shows: a feed, or a board picker for a reader who hasn't starred
/// any boards yet.
class HomeFeed extends ConsumerStatefulWidget {
  const HomeFeed({
    super.key,
    required this.board,
    this.showBoardTabs = true,
    this.foldTools = false,
    this.onBoardSelected,
    this.onThreadSelected,
  });

  /// The open board tab, or null for all starred boards.
  final Board? board;

  /// See [CatalogPane.showBoardTabs].
  final bool showBoardTabs;

  /// See [CatalogPane.foldTools].
  final bool foldTools;
  final VoidCallback? onBoardSelected;
  final VoidCallback? onThreadSelected;

  @override
  ConsumerState<HomeFeed> createState() => _HomeFeedState();
}

class _HomeFeedState extends ConsumerState<HomeFeed> {
  /// Stays true after the first star, so that more boards can be picked.
  bool _picking = false;

  @override
  Widget build(BuildContext context) {
    final hasStarred = ref.watch(starredBoardsProvider).isNotEmpty;
    if (widget.board != null) {
      _picking = false;
    } else if (!hasStarred) {
      _picking = true;
    }
    if (_picking) {
      return _BoardPicker(onDone: () => setState(() => _picking = false));
    }
    return CatalogPane(
      board: widget.board,
      showBoardTabs: widget.showBoardTabs,
      foldTools: widget.foldTools,
      onBoardSelected: widget.onBoardSelected,
      onThreadSelected: widget.onThreadSelected,
    );
  }
}

class _BoardPicker extends ConsumerStatefulWidget {
  const _BoardPicker({required this.onDone});

  final VoidCallback onDone;

  @override
  ConsumerState<_BoardPicker> createState() => _BoardPickerState();
}

class _BoardPickerState extends ConsumerState<_BoardPicker> {
  final TextEditingController _filter = TextEditingController();

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    final starred = ref.watch(starredBoardsProvider).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Pick your boards', style: textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      starred == 0
                          ? 'Their newest threads fill your Home feed.'
                          : '$starred picked. You can change them any time.',
                      style: textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              FilledButton(
                onPressed: starred == 0 ? null : widget.onDone,
                child: const Text('Done'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: OrbixaSearchField(
            controller: _filter,
            hintText: 'Find a board',
            onChanged: (_) => setState(() {}),
          ),
        ),
        Expanded(
          child: BoardsPane(
            tapStars: true,
            filter: _filter.text,
            onClearFilter: () => setState(_filter.clear),
          ),
        ),
      ],
    );
  }
}
