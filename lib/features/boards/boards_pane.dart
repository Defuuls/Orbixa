import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/providers.dart';
import '../../platform/device_performance.dart';
import '../../app/widgets/cache_status_banner.dart';
import '../../app/widgets/orbixa_status_view.dart';
import '../../core/errors/orbixa_error.dart';
import '../discovery/source_management_actions.dart';

/// Source & Board discovery panel (left column on tablet, tab on phone).
class BoardsPane extends ConsumerStatefulWidget {
  const BoardsPane({super.key, this.onBoardSelected});

  final VoidCallback? onBoardSelected;

  @override
  ConsumerState<BoardsPane> createState() => _BoardsPaneState();
}

class _BoardsPaneState extends ConsumerState<BoardsPane> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  bool _syncing = false;
  bool _registering = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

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
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final selectedId = selectedSource?.id;
              final selectedIsListed = sources.any((s) => s.id == selectedId);
              final dropdown = Expanded(
                child: DropdownButtonFormField<String>(
                  key: ValueKey(selectedIsListed ? selectedId : null),
                  initialValue: selectedIsListed ? selectedId : null,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    hintText: 'Source',
                    prefixIcon: Icon(Icons.public_rounded),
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
                icon: _syncing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.sync_rounded, size: 22),
                tooltip: 'Sync from imageboards.net',
                onPressed: _syncing ? null : _syncSources,
              );

              final addButton = IconButton(
                visualDensity: VisualDensity.compact,
                icon: _registering
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add_link_rounded, size: 22),
                tooltip: 'Register Manual Source',
                onPressed: _registering ? null : _showAddSourceDialog,
              );

              if (constraints.maxWidth < 340) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        dropdown,
                        if (selectedSource != null) ...[
                          const SizedBox(width: 4),
                          _SourceHealthIndicator(
                            healthState: selectedSource.healthState,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        syncButton,
                        const SizedBox(width: 6),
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
                    const SizedBox(width: 4),
                    _SourceHealthIndicator(
                      healthState: selectedSource.healthState,
                    ),
                  ],
                  const SizedBox(width: 4),
                  syncButton,
                  const SizedBox(width: 6),
                  addButton,
                ],
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              hintText: 'Filter boards...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded),
                      tooltip: 'Clear filter',
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _searchQuery = '');
                      },
                    )
                  : null,
              isDense: true,
            ),
            onChanged: (value) => setState(() => _searchQuery = value),
          ),
        ),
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
          child: paintedBoardsAsync.when(
            skipLoadingOnReload: paintedBoardsAsync.retrying,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) {
              final userError = describeOrbixaError(err, resource: 'boards');
              return OrbixaStatusView(
                icon: Icons.cloud_off_rounded,
                title: userError.title,
                message: userError.message,
                actionLabel: userError.canRetry ? 'Retry' : null,
                onAction: userError.canRetry
                    ? () => ref.invalidate(boardsProvider)
                    : null,
              );
            },
            data: (boards) {
              if (boards.isEmpty) {
                return OrbixaStatusView(
                  icon: Icons.forum_outlined,
                  message: 'No boards available.',
                  actionLabel: 'Retry',
                  onAction: () => ref.invalidate(boardsProvider),
                );
              }

              final q = _searchQuery.trim().toLowerCase();
              final matching = q.isEmpty
                  ? boards
                  : boards
                        .where(
                          (b) =>
                              b.boardId.toLowerCase().contains(q) ||
                              b.title.toLowerCase().contains(q) ||
                              b.description.toLowerCase().contains(q),
                        )
                        .toList();

              if (matching.isEmpty) {
                return OrbixaStatusView(
                  icon: Icons.search_off_rounded,
                  message: 'No boards match "$_searchQuery".',
                  actionLabel: 'Clear Filter',
                  onAction: () {
                    _searchCtrl.clear();
                    setState(() => _searchQuery = '');
                  },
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
                cacheExtent: DevicePerformance.current.scrollCacheExtent,
                padding: EdgeInsets.only(
                  bottom: MediaQuery.paddingOf(context).bottom,
                ),
                itemCount: visible.length,
                separatorBuilder: (_, _) => Divider(
                  height: 1,
                  thickness: 1,
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
                itemBuilder: (context, index) {
                  final board = visible[index];
                  final isSelected = selectedBoard?.scopedId == board.scopedId;
                  final isSubscribed = subscribedBoardIds.contains(
                    board.scopedId,
                  );
                  final colors = Theme.of(context).colorScheme;
                  return Material(
                    key: ValueKey('board-row-${board.scopedId}'),
                    color: isSelected
                        ? colors.onSurface.withValues(alpha: 0.06)
                        : colors.surface,
                    child: InkWell(
                      onTap: () {
                        ref.read(selectedBoardProvider.notifier).state = board;
                        ref.read(selectedThreadSummaryProvider.notifier).state =
                            null;
                        ref.read(catalogFilterProvider.notifier).state = '';
                        ref.read(boardPageNumberProvider.notifier).state = 1;
                        widget.onBoardSelected?.call();
                      },
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '/${board.boardId}/',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 15,
                                        ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    board.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: colors.onSurfaceVariant,
                                        ),
                                  ),
                                  if (board.description.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      board.description,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: colors.onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (board.isNsfw)
                              Padding(
                                padding: const EdgeInsets.only(right: 4),
                                child: Text(
                                  '18+',
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(
                                        color: colors.onSurfaceVariant,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                              ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                isSubscribed
                                    ? Icons.star_rounded
                                    : Icons.star_outline_rounded,
                                color: colors.onSurfaceVariant,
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
                                      title:
                                          '/${board.boardId}/ — ${board.title}',
                                      subtitle:
                                          selectedSource?.name ??
                                          board.sourceId,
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
