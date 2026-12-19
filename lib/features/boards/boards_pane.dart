import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../../app/providers.dart';
import '../../app/widgets/cache_status_banner.dart';
import '../../app/widgets/orbixa_status_view.dart';
import '../../core/errors/orbixa_error.dart';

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
    final sources = ref.watch(sourcesProvider);
    final selectedSource = ref.watch(selectedSourceProvider);
    final selectedBoard = ref.watch(selectedBoardProvider);
    final boardsAsync = ref.watch(boardsProvider);
    final favorites = ref.watch(favoritesListProvider);
    final showNsfw = ref.watch(showNsfwBoardsProvider);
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
              final dropdown = Expanded(
                child: DropdownButtonFormField<String>(
                  key: ValueKey(selectedSource?.id),
                  initialValue: selectedSource?.id,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    hintText: 'Source',
                    prefixIcon: Icon(Icons.public_rounded),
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
              border: const OutlineInputBorder(),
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
          child: boardsAsync.when(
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
              final nsfwFiltered = showNsfw
                  ? boards
                  : boards.where((b) => !b.isNsfw).toList();
              if (nsfwFiltered.isEmpty) {
                return OrbixaStatusView(
                  icon: Icons.forum_outlined,
                  message: boards.isEmpty
                      ? 'No boards available.'
                      : 'No SFW boards available.',
                  actionLabel: 'Retry',
                  onAction: () => ref.invalidate(boardsProvider),
                );
              }

              final q = _searchQuery.trim().toLowerCase();
              final matching = q.isEmpty
                  ? nsfwFiltered
                  : nsfwFiltered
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

              return ListView.builder(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.paddingOf(context).bottom,
                ),
                itemCount: visible.length,
                itemBuilder: (context, index) {
                  final board = visible[index];
                  final isSelected = selectedBoard?.scopedId == board.scopedId;
                  final isSubscribed = subscribedBoardIds.contains(
                    board.scopedId,
                  );
                  return ListTile(
                    selected: isSelected,
                    visualDensity: VisualDensity.compact,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                    leading: CircleAvatar(
                      radius: 16,
                      child: Text(
                        board.boardId.length > 3
                            ? board.boardId.substring(0, 3)
                            : board.boardId,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    title: Text(
                      '/${board.boardId}/ — ${board.title}',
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
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Theme.of(
                                  context,
                                ).colorScheme.error.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.error.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Text(
                                '18+',
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.error,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ),
                          ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            ref
                                    .watch(nsfwBlurOverrideBoardsProvider)
                                    .contains(board.scopedId)
                                ? Icons.blur_on_rounded
                                : Icons.blur_off_rounded,
                            size: 18,
                            color:
                                ref
                                    .watch(nsfwBlurOverrideBoardsProvider)
                                    .contains(board.scopedId)
                                ? Theme.of(context).colorScheme.primary
                                : null,
                          ),
                          tooltip: 'Blur thumbnails for /${board.boardId}/',
                          onPressed: () {
                            final current = ref.read(
                              nsfwBlurOverrideBoardsProvider,
                            );
                            final next = current.contains(board.scopedId)
                                ? current
                                      .where((id) => id != board.scopedId)
                                      .toList()
                                : [...current, board.scopedId];
                            ref
                                    .read(
                                      nsfwBlurOverrideBoardsProvider.notifier,
                                    )
                                    .state =
                                next;
                          },
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            isSubscribed
                                ? Icons.star_rounded
                                : Icons.star_outline_rounded,
                            color: isSubscribed
                                ? Theme.of(context).colorScheme.secondary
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
                      widget.onBoardSelected?.call();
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

  Future<void> _syncSources() async {
    setState(() => _syncing = true);
    try {
      final result = await ref
          .read(discoveryServiceProvider)
          .syncFromImageboardsNet();
      ref.read(sourcesProvider.notifier).state = result.sources;
      if (mounted) {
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
    } catch (e, st) {
      logOrbixaError('BoardsPane.syncDirectory', e, st);
      if (mounted) {
        final userError = describeOrbixaError(e, resource: 'directory');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Sync failed: ${userError.message}')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _syncing = false);
      }
    }
  }

  Future<void> _showAddSourceDialog() async {
    final urlController = TextEditingController();
    final nameController = TextEditingController();
    String? urlError;

    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            scrollable: true,
            title: const Text('Register Imageboard Source'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: urlController,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: 'Base URL (HTTPS)',
                      hintText: 'https://example-board.org',
                      errorText: urlError,
                    ),
                    onChanged: (_) {
                      if (urlError != null) {
                        setDialogState(() => urlError = null);
                      }
                    },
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
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final raw = urlController.text.trim();
                  final uri = Uri.tryParse(raw);
                  if (raw.isEmpty ||
                      uri == null ||
                      uri.scheme.toLowerCase() != 'https' ||
                      uri.host.isEmpty) {
                    setDialogState(
                      () => urlError = 'Enter a valid https:// URL',
                    );
                    return;
                  }
                  Navigator.pop(ctx, true);
                },
                child: const Text('Verify & Add'),
              ),
            ],
          ),
        ),
      );
      if (confirmed != true) return;

      final rawUrl = urlController.text.trim();
      final customName = nameController.text.trim();

      setState(() => _registering = true);
      try {
        final source = await ref
            .read(discoveryServiceProvider)
            .registerManualSource(rawUrl, customName: customName);
        final updated = ref.read(databaseProvider).getSources();
        ref.read(sourcesProvider.notifier).state = updated;
        ref.read(selectedSourceProvider.notifier).state = source;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Added source: ${source.name}')),
          );
        }
      } catch (e, st) {
        logOrbixaError('BoardsPane.registerManualSource', e, st);
        if (mounted) {
          final userError = describeOrbixaError(e, resource: 'source');
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Could not add source: ${userError.message}'),
            ),
          );
        }
      } finally {
        if (mounted) {
          setState(() => _registering = false);
        }
      }
    } finally {
      urlController.dispose();
      nameController.dispose();
    }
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
