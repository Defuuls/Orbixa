import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/library_service.dart';
import '../../app/orbixa_icons.dart';
import '../../app/providers.dart';
import '../../platform/device_performance.dart';
import '../../app/widgets/cache_status_banner.dart';
import '../../app/widgets/orbixa_refresh_indicator.dart';
import '../../app/widgets/orbixa_status_view.dart';
import '../../core/errors/orbixa_error.dart';
import '../discovery/source_management_actions.dart';

/// Lets a short board list still pull to refresh.
Widget _boardsRefreshFill(Widget child) => ListView(
  physics: const AlwaysScrollableScrollPhysics(),
  children: [SizedBox(height: 360, child: child)],
);

/// The boards whose name or description holds [filter].
List<Board> matchingBoards(List<Board> boards, String filter) {
  final wanted = filter.trim().toLowerCase();
  if (wanted.isEmpty) return boards;
  return [
    for (final board in boards)
      if (board.boardId.toLowerCase().contains(wanted) ||
          board.title.toLowerCase().contains(wanted) ||
          board.description.toLowerCase().contains(wanted))
        board,
  ];
}

/// The boards of a site, with a picker for the site.
class BoardsPane extends ConsumerStatefulWidget {
  const BoardsPane({
    super.key,
    this.filter = '',
    this.onClearFilter,
    this.onBoardSelected,
    this.tapStars = false,
  });

  /// Shows only the boards that match this.
  final String filter;
  final VoidCallback? onClearFilter;

  /// Called after a tap opened a board.
  final VoidCallback? onBoardSelected;

  /// Whether a tap on a board stars it instead of opening it.
  final bool tapStars;

  @override
  ConsumerState<BoardsPane> createState() => _BoardsPaneState();
}

class _BoardsPaneState extends ConsumerState<BoardsPane> {
  bool _syncing = false;
  bool _registering = false;

  @override
  Widget build(BuildContext context) {
    final registry = ref.watch(pluginRegistryProvider);
    final sources = ref
        .watch(sourcesProvider)
        .where((s) => s.isEnabled && registry.isEnabled(s.pluginId))
        .toList();
    final selectedSource = ref.watch(selectedSourceProvider);
    final selectedBoard = ref.watch(selectedBoardProvider);
    final boardsAsync = ref.watch(boardsProvider);
    final cachedBoards = selectedSource == null
        ? null
        : ref.read(boardThreadServiceProvider).peekBoards(selectedSource)?.data;
    final paintedBoardsAsync = paintCachedWhileLoading(
      boardsAsync,
      cachedBoards,
    );
    final favorites = ref.watch(favoritesListProvider);
    final subscribedBoardIds = {
      for (final f in favorites)
        if (f.kind == FavoriteKind.board) '${f.sourceId}:${f.boardId}',
    };

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final selectedId = selectedSource?.id;
              final selectedIsListed = sources.any((s) => s.id == selectedId);
              const buttonConstraints = BoxConstraints.tightFor(
                width: 34,
                height: 34,
              );
              final dropdown = Expanded(
                child: DropdownButtonFormField<String>(
                  icon: const Icon(OrbixaIcons.chevronDown, size: 18),
                  key: ValueKey(selectedIsListed ? selectedId : null),
                  initialValue: selectedIsListed ? selectedId : null,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    hintText: 'Source',
                    prefixIcon: Icon(OrbixaIcons.globe, size: 18),
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(vertical: 8),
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
                    final matches = sources.where((s) => s.id == id);
                    if (matches.isEmpty) return;
                    final next = matches.first;
                    ref.read(selectedSourceProvider.notifier).state = next;
                    ref.read(selectedBoardProvider.notifier).state = null;
                    ref.read(selectedThreadSummaryProvider.notifier).state =
                        null;
                  },
                ),
              );

              final syncButton = IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: buttonConstraints,
                icon: _syncing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(OrbixaIcons.sync, size: 20),
                tooltip: 'Sync from imageboards.net',
                onPressed: _syncing ? null : _syncSources,
              );

              final addButton = IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: buttonConstraints,
                icon: _registering
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(OrbixaIcons.addLink, size: 20),
                tooltip: 'Register Manual Source',
                onPressed: _registering ? null : _showAddSourceDialog,
              );

              if (constraints.maxWidth < 260) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        dropdown,
                        if (selectedSource != null) ...[
                          const SizedBox(width: 2),
                          _SourceHealthIndicator(
                            healthState: selectedSource.healthState,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        syncButton,
                        const SizedBox(width: 4),
                        addButton,
                      ],
                    ),
                  ],
                );
              }

              return Row(
                children: [
                  dropdown,
                  if (selectedSource != null) ...[
                    const SizedBox(width: 2),
                    _SourceHealthIndicator(
                      healthState: selectedSource.healthState,
                    ),
                  ],
                  const SizedBox(width: 2),
                  syncButton,
                  const SizedBox(width: 2),
                  addButton,
                ],
              );
            },
          ),
        ),
        const Divider(height: 1, thickness: 1),
        if (selectedSource != null)
          Builder(
            builder: (context) {
              final notice = ref.watch(
                cacheNoticesProvider,
              )[boardsCacheKey(selectedSource.id)];
              if (notice == null) return const SizedBox.shrink();
              return CacheStatusBanner.fromNotice(
                notice: notice,
                resourceLabel: 'boards',
                onRetry: () => ref.invalidate(boardsProvider),
              );
            },
          ),
        Expanded(
          child: OrbixaRefreshIndicator(
            onRefresh: () async {
              ref.invalidate(boardsProvider);
              await ref.read(boardsProvider.future);
            },
            child: paintedBoardsAsync.when(
              skipLoadingOnReload: paintedBoardsAsync.retrying,
              loading: () => _boardsRefreshFill(
                const Center(child: CircularProgressIndicator()),
              ),
              error: (err, _) {
                final userError = describeOrbixaError(err, resource: 'boards');
                return _boardsRefreshFill(
                  OrbixaStatusView(
                    icon: OrbixaIcons.cloudOff,
                    title: userError.title,
                    message: userError.message,
                    actionLabel: userError.canRetry ? 'Retry' : null,
                    onAction: userError.canRetry
                        ? () => ref.invalidate(boardsProvider)
                        : null,
                  ),
                );
              },
              data: (boards) {
                if (boards.isEmpty) {
                  return _boardsRefreshFill(
                    OrbixaStatusView(
                      icon: OrbixaIcons.forum,
                      message: 'No boards available.',
                      actionLabel: 'Retry',
                      onAction: () => ref.invalidate(boardsProvider),
                    ),
                  );
                }

                final showNsfw = ref.watch(showNsfwBoardsProvider);
                final availableBoards = showNsfw
                    ? boards
                    : boards.where((b) => !b.isNsfw).toList();
                final matching = matchingBoards(availableBoards, widget.filter);

                if (matching.isEmpty) {
                  return _boardsRefreshFill(
                    OrbixaStatusView(
                      icon: OrbixaIcons.searchOff,
                      message: 'No boards match "${widget.filter.trim()}".',
                      actionLabel: 'Clear Filter',
                      onAction: widget.onClearFilter,
                    ),
                  );
                }

                final starred = matching
                    .where((b) => subscribedBoardIds.contains(b.scopedId))
                    .toList();
                final unstarred = matching
                    .where((b) => !subscribedBoardIds.contains(b.scopedId))
                    .toList();
                final visible = [...starred, ...unstarred];

                return ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  cacheExtent: DevicePerformance.current.scrollCacheExtent,
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.paddingOf(context).bottom,
                  ),
                  itemCount: visible.length,
                  separatorBuilder: (_, _) =>
                      const Divider(height: 1, thickness: 1),
                  itemBuilder: (context, index) {
                    final board = visible[index];
                    final isSelected =
                        selectedBoard?.scopedId == board.scopedId;
                    final isSubscribed = subscribedBoardIds.contains(
                      board.scopedId,
                    );
                    void toggleStar() => ref
                        .read(libraryServiceProvider)
                        .toggleBoard(board, sourceName: selectedSource?.name);
                    return BoardTile(
                      board: board,
                      isSelected: isSelected,
                      isStarred: isSubscribed,
                      onToggleStar: toggleStar,
                      onTap: widget.tapStars
                          ? toggleStar
                          : () {
                              ref.read(libraryServiceProvider).openBoard(board);
                              widget.onBoardSelected?.call();
                            },
                    );
                  },
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _syncSources() async {
    setState(() => _syncing = true);
    try {
      await syncSourcesFromImageboardsNet(context: context, ref: ref);
    } finally {
      if (mounted) {
        setState(() => _syncing = false);
      }
    }
  }

  Future<void> _showAddSourceDialog() async {
    await showRegisterManualSourceDialog(
      context: context,
      ref: ref,
      onBusy: (busy) {
        if (mounted) setState(() => _registering = busy);
      },
    );
  }
}

/// One board: its name, and a button that stars it.
class BoardTile extends StatelessWidget {
  const BoardTile({
    super.key,
    required this.board,
    required this.isStarred,
    required this.onTap,
    required this.onToggleStar,
    this.isSelected = false,
  });

  final Board board;
  final bool isStarred;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onToggleStar;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      selected: isSelected,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      title: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '/${board.boardId}/',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: colors.onSurface,
              ),
            ),
            TextSpan(
              text: ' — ${board.title}',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w400,
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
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
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Text(
                '18+',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colors.error,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(
              isStarred ? OrbixaIcons.starFilled : OrbixaIcons.star,
              size: 20,
              color: isStarred ? colors.onSurface : colors.onSurfaceVariant,
            ),
            tooltip: isStarred
                ? 'Unsubscribe from /${board.boardId}/'
                : 'Subscribe to /${board.boardId}/',
            onPressed: onToggleStar,
          ),
        ],
      ),
      onTap: onTap,
    );
  }
}

class _SourceHealthIndicator extends StatelessWidget {
  const _SourceHealthIndicator({required this.healthState});

  final SourceHealthState healthState;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (Color color, String label) = switch (healthState) {
      SourceHealthState.operational => (
        const Color(0xFF5CE08A),
        'Source status: Operational',
      ),
      SourceHealthState.reachable => (
        const Color(0xFF5CE08A),
        'Source status: Reachable',
      ),
      SourceHealthState.partiallySupported => (
        const Color(0xFFF5B74E),
        'Source status: Partially supported',
      ),
      SourceHealthState.authenticationRequired => (
        const Color(0xFFF5B74E),
        'Source status: Authentication required',
      ),
      SourceHealthState.temporarilyUnavailable => (
        colors.error,
        'Source status: Temporarily unavailable',
      ),
      SourceHealthState.permanentlyUnavailable => (
        colors.error,
        'Source status: Permanently unavailable',
      ),
      SourceHealthState.unknown => (
        colors.onSurfaceVariant,
        'Source status: Unknown',
      ),
    };

    return IconButton(
      tooltip: label,
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      padding: EdgeInsets.zero,
      onPressed: () {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(label)));
      },
      icon: Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: colors.surface, width: 1.5),
        ),
      ),
    );
  }
}
