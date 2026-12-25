import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/orbixa_icons.dart';
import '../../app/providers.dart';

/// Bottom actions kept inside the holding thumb's reach on iPad.
class IpadThumbDock extends ConsumerWidget {
  const IpadThumbDock({
    super.key,
    required this.onSearch,
    required this.onRefresh,
    required this.onBookmark,
  });

  final VoidCallback onSearch;
  final VoidCallback onRefresh;
  final VoidCallback onBookmark;

  void _command(WidgetRef ref, String command) {
    ref.read(threadCommandProvider.notifier).state = command;
    ref.read(threadCommandTickProvider.notifier).state++;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final holdRight = ref.watch(tabletHoldingHandProvider) != 'left';
    final colors = Theme.of(context).colorScheme;
    final threadOpen = ref.watch(selectedThreadSummaryProvider) != null;

    Widget button({
      required IconData icon,
      required String tooltip,
      required VoidCallback? onPressed,
    }) {
      return IconButton(
        tooltip: tooltip,
        iconSize: 26,
        constraints: const BoxConstraints.tightFor(width: 52, height: 52),
        onPressed: onPressed,
        icon: Icon(icon),
      );
    }

    final actions = <Widget>[
      button(icon: OrbixaIcons.search, tooltip: 'Search', onPressed: onSearch),
      button(
        icon: OrbixaIcons.refresh,
        tooltip: 'Refresh',
        onPressed: onRefresh,
      ),
      button(
        icon: OrbixaIcons.bookmark,
        tooltip: 'Bookmark',
        onPressed: threadOpen ? onBookmark : null,
      ),
      button(
        icon: OrbixaIcons.gallery,
        tooltip: 'Media only',
        onPressed: threadOpen ? () => _command(ref, 'mediaOnly') : null,
      ),
      button(
        icon: OrbixaIcons.arrowUp,
        tooltip: 'Jump to top',
        onPressed: threadOpen ? () => _command(ref, 'jumpTop') : null,
      ),
      button(
        icon: OrbixaIcons.arrowDown,
        tooltip: 'Jump to bottom',
        onPressed: threadOpen ? () => _command(ref, 'jumpBottom') : null,
      ),
    ];

    return Material(
      color: colors.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: colors.outlineVariant)),
        ),
        child: SizedBox(
          height: 60,
          child: Row(
            mainAxisAlignment: holdRight
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            children: [
              const SizedBox(width: 8),
              ...actions,
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}
