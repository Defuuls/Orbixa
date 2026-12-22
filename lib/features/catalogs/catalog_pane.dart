import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../../app/providers.dart';
import '../../app/widgets/apple_status_bar_scroll.dart';
import '../../app/widgets/orbixa_refresh_indicator.dart';
import '../../platform/device_performance.dart';
import '../../app/theme.dart';
import '../../app/widgets/cache_status_banner.dart';
import '../../app/widgets/linkified_text.dart';
import '../../app/widgets/orbixa_status_view.dart';
import '../../core/errors/orbixa_error.dart';
import '../media/hover_scrub_video_thumbnail.dart';
import '../media/orbixa_cached_image.dart';
import '../media/stealth_image_wrapper.dart';
import 'catalog_prefetch.dart';
import 'catalog_refresh.dart';

/// Width of one catalog column before the library wall's 190px density rule
/// adds another column. Phone panes stay at two columns; wider desktop panes
/// grow up to six.
const double kCatalogGridColumnTargetWidth = 190;

/// Fallback catalog thumb height when the OP attachment omits width/height.
const double kCatalogCardFallbackImageHeight = 122;

const double kCatalogGridPadding = 12;
const double kCatalogGridSpacing = 10;

/// Column count for the catalog dense grid from the pane's current width.
int catalogGridColumnCount(double maxWidth) {
  if (!maxWidth.isFinite || maxWidth <= 0) {
    return 2;
  }
  return (maxWidth / kCatalogGridColumnTargetWidth).floor().clamp(2, 6);
}

/// Image-box height for a catalog card. Uses the OP attachment aspect when
/// the API provided dimensions; otherwise [kCatalogCardFallbackImageHeight].
double catalogCardImageHeight({
  required double cardWidth,
  Attachment? attachment,
}) {
  final aspect = attachment?.aspectRatio;
  if (aspect != null && aspect > 0 && cardWidth.isFinite && cardWidth > 0) {
    return cardWidth / aspect;
  }
  return kCatalogCardFallbackImageHeight;
}

/// Catalog & paginated board browser with keyword content filtering.
class CatalogPane extends ConsumerStatefulWidget {
  const CatalogPane({super.key, this.onThreadSelected});

  final VoidCallback? onThreadSelected;

  @override
  ConsumerState<CatalogPane> createState() => _CatalogPaneState();
}

class _CatalogPaneState extends ConsumerState<CatalogPane> {
  final TextEditingController _filterCtrl = TextEditingController();
  final FocusNode _filterFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  String? _catalogViewKey;
  List<Thread>? _heldThreads;
  bool _holdUntilApply = false;
  bool _refreshInFlight = false;
  int _pendingChangeCount = 0;
  String _pendingPillLabel = '';
  late final CatalogPrefetchController _catalogPrefetch;

  @override
  void initState() {
    super.initState();
    _catalogPrefetch = CatalogPrefetchController(
      onPrefetch: _prefetchHoveredCatalogThread,
    );
  }

  @override
  void dispose() {
    _catalogPrefetch.dispose();
    _filterCtrl.dispose();
    _filterFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _prefetchHoveredCatalogThread(Thread thread) async {
    if (!mounted) return;
    if (ref.read(offlineOnlyProvider)) return;
    final sourcesById = {for (final s in ref.read(sourcesProvider)) s.id: s};
    final source =
        sourcesById[thread.sourceId] ?? ref.read(selectedSourceProvider);
    if (source == null) return;
    final selectedBoard = ref.read(selectedBoardProvider);
    final board =
        (selectedBoard != null &&
            selectedBoard.sourceId == thread.sourceId &&
            selectedBoard.boardId == thread.boardId)
        ? selectedBoard
        : Board(
            sourceId: thread.sourceId,
            boardId: thread.boardId,
            title: thread.boardId,
          );
    final service = ref.read(boardThreadServiceProvider);
    final cache = ref.read(diskMediaCacheProvider);
    final catalogThumb = catalogOpThumbnailUrl(thread);
    final jobs = <Future<void>>[
      () async {
        try {
          await service.prefetchThread(source, board, thread.threadId);
        } catch (_) {}
      }(),
    ];
    if (catalogThumb != null) {
      jobs.add(
        OrbixaCachedImage.prefetchThumbnail(url: catalogThumb, cache: cache),
      );
    }
    await Future.wait(jobs);
  }

  Widget _wrapCatalogPrefetch(Thread thread, Widget child) {
    return CatalogPrefetchTarget(
      key: ValueKey<String>('catalog_prefetch_${thread.scopedId}'),
      thread: thread,
      controller: _catalogPrefetch,
      child: child,
    );
  }

  void _resetHoldForView(String viewKey) {
    if (_catalogViewKey == viewKey) return;
    _catalogViewKey = viewKey;
    _heldThreads = null;
    _holdUntilApply = false;
    _refreshInFlight = false;
    _pendingChangeCount = 0;
    _pendingPillLabel = '';
    _catalogPrefetch.cancelPending();
  }

  void _armCatalogRefreshHold() {
    if (_heldThreads != null && _heldThreads!.isNotEmpty) {
      _heldThreads = List<Thread>.of(_heldThreads!);
      _holdUntilApply = true;
    }
    _refreshInFlight = true;
  }

  void _applyPendingCatalog() {
    setState(() {
      _holdUntilApply = false;
      _refreshInFlight = false;
      _pendingChangeCount = 0;
      _pendingPillLabel = '';
      _heldThreads = null;
    });
  }

  bool _providerBusy(AsyncValue<dynamic> value) =>
      value.isLoading || value.isRefreshing || value.isReloading;

  Future<void> _refreshCatalog({
    required bool showAllStarred,
    required bool usePaged,
  }) async {
    _armCatalogRefreshHold();
    try {
      if (showAllStarred) {
        final pending = ref.refresh(starredCatalogProvider.future);
        await pending;
      } else if (usePaged) {
        final pending = ref.refresh(boardPageProvider.future);
        await pending;
      } else {
        final pending = ref.refresh(catalogProvider.future);
        await pending;
      }
    } finally {
      if (mounted) {
        setState(() {
          _refreshInFlight = false;
        });
      }
    }
  }

  String _formatStarredFailureSummary(
    List<StarredBoardFailure> failures,
    int totalBoards,
  ) {
    final boards = failures.map((f) => '/${f.boardId}/').join(', ');
    final noun = totalBoards == 1 ? 'board' : 'boards';
    if (totalBoards > 0 && failures.length >= totalBoards) {
      return 'All $totalBoards starred $noun failed to load ($boards).';
    }
    return '${failures.length} of $totalBoards starred $noun didn\'t load ($boards).';
  }

  void _invalidateCatalog({
    required bool showAllStarred,
    required bool usePaged,
  }) {
    unawaited(
      _refreshCatalog(showAllStarred: showAllStarred, usePaged: usePaged),
    );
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
    final highlightedKeywords = ref.watch(highlightedKeywordsProvider);
    final hiddenThreadIds = ref.watch(hiddenThreadIdsProvider);
    final hiddenSet = hiddenThreadIds.toSet();
    final usePaged = ref.watch(usePagedBoardViewProvider);
    final cardStyle = ref.watch(catalogCardStyleProvider);
    final globalViewMode = ref.watch(catalogViewModeProvider);
    final boardProfiles = ref.watch(boardLayoutProfilesProvider);
    final boardProfile = board != null ? boardProfiles[board.scopedId] : null;
    final viewMode = switch (boardProfile) {
      'compact' => CatalogViewMode.compactList,
      'masonry' => CatalogViewMode.masonryGrid,
      _ => globalViewMode,
    };
    final pageNum = ref.watch(boardPageNumberProvider);
    final activeThread = ref.watch(selectedThreadSummaryProvider);
    final favorites = ref.watch(favoritesListProvider);
    final snapshots = ref.watch(archiveSnapshotsProvider);
    final archivedThreadIds = {
      for (final s in snapshots) '${s.sourceId}:${s.boardId}:${s.threadId}',
    };
    final starredBoards = ref.watch(starredBoardsProvider);
    final favoriteIds = {for (final f in favorites) f.id};
    final showAllStarred = board == null && starredBoards.isNotEmpty;

    if (board == null && !showAllStarred) {
      return const OrbixaStatusView(
        icon: Icons.grid_view_rounded,
        message: 'Select a board to browse its catalog.',
      );
    }

    final AsyncValue<StarredCatalogResult>? starredAsync = showAllStarred
        ? ref.watch(starredCatalogProvider)
        : null;
    final StarredCatalogResult? starredResult = starredAsync?.asData?.value;
    final List<StarredBoardFailure> starredFailures =
        starredResult?.failures ?? const <StarredBoardFailure>[];
    final int starredTotalBoards = starredResult?.totalBoards ?? 0;

    final CacheNotice? catalogCacheNotice = () {
      if (showAllStarred || board == null) return null;
      final notices = ref.watch(cacheNoticesProvider);
      if (usePaged) {
        return notices[boardPageCacheKey(
          board.sourceId,
          board.boardId,
          pageNum,
        )];
      }
      return notices[catalogCacheKey(board.sourceId, board.boardId)];
    }();

    final AsyncValue<List<Thread>> threadsAsync = showAllStarred
        ? starredAsync!.whenData((r) => r.threads)
        : (usePaged
              ? ref
                    .watch(boardPageProvider)
                    .whenData((p) => p?.threads ?? const [])
              : ref.watch(catalogProvider));

    final service = ref.read(boardThreadServiceProvider);
    final source = ref.watch(selectedSourceProvider);
    List<Thread>? cachedPaint;
    if (!threadsAsync.hasError) {
      if (showAllStarred) {
        final sourcesById = {
          for (final s in ref.watch(sourcesProvider)) s.id: s,
        };
        final merged = <Thread>[];
        final seen = <String>{};
        for (final fav in starredBoards) {
          final favSource = sourcesById[fav.sourceId];
          if (favSource == null) continue;
          final peeked = service.peekCatalog(
            favSource,
            Board(
              sourceId: fav.sourceId,
              boardId: fav.boardId,
              title: fav.title,
            ),
          );
          if (peeked == null) continue;
          for (final thread in peeked.data) {
            if (seen.add(thread.scopedId)) merged.add(thread);
          }
        }
        merged.sort((a, b) {
          final aTime = a.lastModified ?? a.opPost.timestamp;
          final bTime = b.lastModified ?? b.opPost.timestamp;
          return bTime.compareTo(aTime);
        });
        if (merged.isNotEmpty) cachedPaint = merged;
      } else if (source != null && board != null) {
        if (usePaged) {
          final peeked = service.peekBoardPage(source, board, pageNum);
          if (peeked != null && peeked.data.threads.isNotEmpty) {
            cachedPaint = peeked.data.threads;
          }
        } else {
          final peeked = service.peekCatalog(source, board);
          if (peeked != null && peeked.data.isNotEmpty) {
            cachedPaint = peeked.data;
          }
        }
      }
    }
    final AsyncValue<List<Thread>> paintedThreads = paintCachedWhileLoading(
      threadsAsync,
      cachedPaint,
    );

    final viewKey = catalogRefreshViewKey(
      showAllStarred: showAllStarred,
      boardScopedId: board?.scopedId,
      usePaged: usePaged,
      pageNum: pageNum,
    );
    _resetHoldForView(viewKey);

    if (_providerBusy(threadsAsync) &&
        _heldThreads != null &&
        _heldThreads!.isNotEmpty) {
      _holdUntilApply = true;
      _refreshInFlight = true;
    } else if (_refreshInFlight && !_providerBusy(threadsAsync)) {
      _refreshInFlight = false;
    }

    final liveThreads = threadsAsync.asData?.value;
    final cacheRevalidating = catalogCacheNotice?.isRevalidating ?? false;
    final fetchSettled =
        !_providerBusy(threadsAsync) &&
        (threadsAsync.hasValue || threadsAsync.hasError) &&
        !cacheRevalidating;
    if (threadsAsync.hasError) {
      _holdUntilApply = false;
      _pendingChangeCount = 0;
      _pendingPillLabel = '';
    } else if (showAllStarred && (starredResult?.allFailed ?? false)) {
      _holdUntilApply = false;
      _pendingChangeCount = 0;
      _pendingPillLabel = '';
      if (liveThreads != null) {
        _heldThreads = List<Thread>.of(liveThreads);
      }
    } else if (!_refreshInFlight &&
        fetchSettled &&
        liveThreads != null &&
        _holdUntilApply &&
        _heldThreads != null) {
      final diff = diffCatalogRefresh(_heldThreads!, liveThreads);
      if (diff.shouldHold) {
        _pendingChangeCount = diff.pillCount;
        _pendingPillLabel = diff.pillLabel;
      } else {
        _holdUntilApply = false;
        _pendingChangeCount = 0;
        _pendingPillLabel = '';
        _heldThreads = List<Thread>.of(liveThreads);
      }
    } else if (!_holdUntilApply && fetchSettled && liveThreads != null) {
      _heldThreads = List<Thread>.of(liveThreads);
    }

    final AsyncValue<List<Thread>> viewThreads =
        (_holdUntilApply && _heldThreads != null && !threadsAsync.hasError)
        ? AsyncData<List<Thread>>(_heldThreads!)
        : paintedThreads;

    ref.listen<int>(catalogSearchFocusTriggerProvider, (_, _) {
      if (mounted) {
        _filterFocusNode.requestFocus();
      }
    });

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _filterCtrl,
                  focusNode: _filterFocusNode,
                  decoration: InputDecoration(
                    hintText: showAllStarred
                        ? 'Filter ${starredBoards.length} starred boards...'
                        : 'Filter /${board!.boardId}/...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: filter.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close),
                            tooltip: 'Clear filter',
                            onPressed: () {
                              _filterCtrl.clear();
                              ref.read(catalogFilterProvider.notifier).state =
                                  '';
                            },
                          )
                        : null,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) =>
                      ref.read(catalogFilterProvider.notifier).state = v,
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  viewMode == CatalogViewMode.masonryGrid
                      ? Icons.view_list_rounded
                      : Icons.dashboard_rounded,
                  size: 22,
                ),
                tooltip: viewMode == CatalogViewMode.masonryGrid
                    ? 'Switch to Compact List View'
                    : 'Switch to Dense Grid View',
                onPressed: () {
                  final next = viewMode == CatalogViewMode.masonryGrid
                      ? CatalogViewMode.compactList
                      : CatalogViewMode.masonryGrid;
                  ref.read(catalogViewModeProvider.notifier).state = next;
                  if (board != null) {
                    final profiles = Map<String, String>.from(
                      ref.read(boardLayoutProfilesProvider),
                    );
                    profiles[board.scopedId] =
                        next == CatalogViewMode.compactList
                        ? 'compact'
                        : 'masonry';
                    ref.read(boardLayoutProfilesProvider.notifier).state =
                        profiles;
                  }
                },
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  cardStyle == CatalogCardStyle.fullHeightMedia
                      ? Icons.view_agenda_rounded
                      : Icons.view_day_outlined,
                  size: 22,
                ),
                tooltip: cardStyle == CatalogCardStyle.fullHeightMedia
                    ? 'Switch to Compact Card View'
                    : 'Switch to Full-Height Card View',
                onPressed: () {
                  ref
                      .read(catalogCardStyleProvider.notifier)
                      .state = cardStyle == CatalogCardStyle.fullHeightMedia
                      ? CatalogCardStyle.compact
                      : CatalogCardStyle.fullHeightMedia;
                },
              ),
              if (!showAllStarred)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    usePaged
                        ? Icons.view_list_rounded
                        : Icons.grid_view_rounded,
                    size: 22,
                  ),
                  tooltip: usePaged ? 'Switch to Catalog' : 'Switch to Pages',
                  onPressed: () =>
                      ref.read(usePagedBoardViewProvider.notifier).state =
                          !usePaged,
                ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.refresh_rounded, size: 22),
                tooltip: 'Refresh',
                onPressed: () => _invalidateCatalog(
                  showAllStarred: showAllStarred,
                  usePaged: usePaged,
                ),
              ),
            ],
          ),
        ),
        if (starredBoards.isNotEmpty || hiddenThreadIds.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (hiddenThreadIds.isNotEmpty) ...[
                    ActionChip(
                      avatar: const Icon(
                        Icons.visibility_off_outlined,
                        size: 16,
                      ),
                      label: Text('${hiddenThreadIds.length} hidden • Show'),
                      tooltip: 'Restore hidden threads',
                      onPressed: () {
                        ref.read(hiddenThreadIdsProvider.notifier).state =
                            const <String>[];
                      },
                    ),
                    if (starredBoards.isNotEmpty) const SizedBox(width: 6),
                  ],
                  if (starredBoards.isNotEmpty)
                    ChoiceChip(
                      label: Text('All Starred (${starredBoards.length})'),
                      selected: showAllStarred,
                      onSelected: (_) {
                        ref.read(selectedBoardProvider.notifier).state = null;
                      },
                    ),
                  for (final fav in starredBoards) ...[
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: Text('/${fav.boardId}/'),
                      selected:
                          board?.scopedId == '${fav.sourceId}:${fav.boardId}',
                      onSelected: (_) {
                        final loadedBoards =
                            ref.read(boardsProvider).asData?.value ??
                            const <Board>[];
                        final match = loadedBoards.where(
                          (b) =>
                              b.sourceId == fav.sourceId &&
                              b.boardId == fav.boardId,
                        );
                        final targetBoard = match.isNotEmpty
                            ? match.first
                            : Board(
                                sourceId: fav.sourceId,
                                boardId: fav.boardId,
                                title: fav.title,
                              );
                        ref.read(selectedBoardProvider.notifier).state =
                            targetBoard;
                        ref.read(boardPageNumberProvider.notifier).state = 1;
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        if (!showAllStarred && usePaged && board != null)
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
                Flexible(
                  child: Text(
                    'Page $pageNum / ${board.pages}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ),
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
        if (showAllStarred &&
            starredFailures.isNotEmpty &&
            !(starredResult?.allFailed ?? false))
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Material(
              color: Theme.of(
                context,
              ).colorScheme.errorContainer.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _formatStarredFailureSummary(
                          starredFailures,
                          starredTotalBoards,
                        ),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    TextButton(
                      onPressed: () => _invalidateCatalog(
                        showAllStarred: showAllStarred,
                        usePaged: usePaged,
                      ),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (catalogCacheNotice != null)
          CacheStatusBanner.fromNotice(
            notice: catalogCacheNotice,
            resourceLabel: 'catalog',
            onRetry: () => _invalidateCatalog(
              showAllStarred: showAllStarred,
              usePaged: usePaged,
            ),
          )
        else if (cachedPaint != null &&
            !threadsAsync.hasValue &&
            !threadsAsync.hasError)
          CacheStatusBanner.fromNotice(
            notice: CacheNotice(
              cachedAt: DateTime.now(),
              liveError: const OrbixaUserError(
                kind: OrbixaErrorKind.unknown,
                title: 'Checking for updates',
                message:
                    'Showing the last saved copy while Orbixa reloads this view.',
              ),
              isRevalidating: true,
            ),
            resourceLabel: 'catalog',
            onRetry: () => _invalidateCatalog(
              showAllStarred: showAllStarred,
              usePaged: usePaged,
            ),
          ),
        Expanded(
          child: viewThreads.when(
            skipLoadingOnReload: viewThreads.retrying,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) {
              final userError = describeOrbixaError(err, resource: 'catalog');
              return OrbixaStatusView(
                icon: Icons.cloud_off_rounded,
                title: userError.title,
                message: userError.message,
                actionLabel: userError.canRetry ? 'Retry' : null,
                onAction: userError.canRetry
                    ? () => _invalidateCatalog(
                        showAllStarred: showAllStarred,
                        usePaged: usePaged,
                      )
                    : null,
              );
            },
            data: (threads) {
              final q = filter.trim().toLowerCase();
              final filtered = threads.where((t) {
                if (hiddenSet.contains(t.scopedId)) return false;
                final title = t.displayTitle.toLowerCase();
                final body = t.opPost.commentText.toLowerCase();
                final posterId = t.opPost.posterId?.toLowerCase() ?? '';
                final author = t.opPost.author.toLowerCase();
                final tripcode = t.opPost.tripcode?.toLowerCase() ?? '';
                if (muted.any((raw) {
                  final kw = raw.trim().toLowerCase();
                  if (kw.isEmpty) return false;
                  return posterId == kw ||
                      title.contains(kw) ||
                      body.contains(kw) ||
                      author.contains(kw) ||
                      tripcode.contains(kw);
                })) {
                  return false;
                }
                if (q.isEmpty) return true;
                return title.contains(q) || body.contains(q);
              }).toList();

              if (filtered.isEmpty) {
                if (showAllStarred && (starredResult?.allFailed ?? false)) {
                  return OrbixaStatusView(
                    icon: Icons.cloud_off_rounded,
                    title: 'Failed to load starred boards',
                    message: _formatStarredFailureSummary(
                      starredFailures,
                      starredTotalBoards,
                    ),
                    actionLabel: 'Retry',
                    onAction: () => _invalidateCatalog(
                      showAllStarred: showAllStarred,
                      usePaged: usePaged,
                    ),
                  );
                }
                final hasFilter = q.isNotEmpty;
                return OrbixaStatusView(
                  icon: hasFilter
                      ? Icons.search_off_rounded
                      : Icons.inbox_outlined,
                  message: hasFilter
                      ? 'No threads match "$filter".'
                      : 'No matching threads.',
                  actionLabel: hasFilter ? 'Clear Filter' : 'Retry',
                  onAction: () {
                    if (hasFilter) {
                      _filterCtrl.clear();
                      ref.read(catalogFilterProvider.notifier).state = '';
                    } else {
                      _invalidateCatalog(
                        showAllStarred: showAllStarred,
                        usePaged: usePaged,
                      );
                    }
                  },
                );
              }

              final storageKey = PageStorageKey<String>(
                'catalog_scroll_${showAllStarred ? 'starred' : board?.scopedId ?? 'none'}',
              );

              return LayoutBuilder(
                builder: (context, constraints) {
                  final gridColumns = catalogGridColumnCount(
                    constraints.maxWidth,
                  );

                  Widget buildThreadItem(BuildContext context, int index) {
                    final thread = filtered[index];
                    final selected = activeThread?.scopedId == thread.scopedId;
                    final opAttachment = thread.opPost.attachments.isNotEmpty
                        ? thread.opPost.attachments.first
                        : null;
                    final thumb = opAttachment?.thumbnailUrl;
                    final isFav = favoriteIds.contains(thread.scopedId);
                    final isLocallyArchived = archivedThreadIds.contains(
                      thread.scopedId,
                    );

                    void onSelect() {
                      ref.read(selectedThreadSummaryProvider.notifier).state =
                          thread;
                      widget.onThreadSelected?.call();
                    }

                    void onToggleFav() {
                      final db = ref.read(databaseProvider);
                      if (isFav) {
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
                      ref.read(favoritesListProvider.notifier).state = db
                          .getFavorites();
                    }

                    void onHideThread() {
                      final current = ref.read(hiddenThreadIdsProvider);
                      if (!current.contains(thread.scopedId)) {
                        ref.read(hiddenThreadIdsProvider.notifier).state = [
                          ...current,
                          thread.scopedId,
                        ];
                      }
                    }

                    final swipeLeft = ref.watch(catalogSwipeLeftActionProvider);
                    final swipeRight = ref.watch(
                      catalogSwipeRightActionProvider,
                    );

                    Future<bool> handleSwipeAction(String action) async {
                      switch (action) {
                        case 'archive':
                          unawaited(
                            ref
                                .read(archiveProgressProvider.notifier)
                                .archiveThread(thread),
                          );
                          return false;
                        case 'hide':
                          onHideThread();
                          return false;
                        case 'favorite':
                          onToggleFav();
                          return false;
                        default:
                          return false;
                      }
                    }

                    Widget wrapWithSwipe(Widget child) {
                      if (swipeLeft == 'none' && swipeRight == 'none') {
                        return child;
                      }
                      final dir = swipeLeft != 'none' && swipeRight != 'none'
                          ? DismissDirection.horizontal
                          : (swipeLeft != 'none'
                                ? DismissDirection.endToStart
                                : DismissDirection.startToEnd);
                      return Dismissible(
                        key: ValueKey('swipe_${thread.scopedId}_$index'),
                        direction: dir,
                        background: Container(
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Text(
                            swipeRight.toUpperCase(),
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        secondaryBackground: Container(
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Text(
                            swipeLeft.toUpperCase(),
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        confirmDismiss: (direction) => handleSwipeAction(
                          direction == DismissDirection.endToStart
                              ? swipeLeft
                              : swipeRight,
                        ),
                        child: child,
                      );
                    }

                    if (cardStyle == CatalogCardStyle.fullHeightMedia) {
                      final card = _FullHeightThreadCard(
                        thread: thread,
                        attachment: opAttachment,
                        selected: selected,
                        isFavorite: isFav,
                        showBoardBadge: showAllStarred,
                        highlightKeywords: highlightedKeywords,
                        onTap: onSelect,
                        onToggleFavorite: onToggleFav,
                        onHide: onHideThread,
                      );
                      return _wrapCatalogPrefetch(thread, wrapWithSwipe(card));
                    }

                    if (viewMode == CatalogViewMode.masonryGrid) {
                      return _wrapCatalogPrefetch(
                        thread,
                        _MasonryCatalogCard(
                          thread: thread,
                          attachment: opAttachment,
                          selected: selected,
                          isFavorite: isFav,
                          isLocallyArchived: isLocallyArchived,
                          showBoardBadge: showAllStarred,
                          highlightKeywords: highlightedKeywords,
                          onTap: onSelect,
                          onToggleFavorite: onToggleFav,
                          onHide: onHideThread,
                        ),
                      );
                    }

                    return _wrapCatalogPrefetch(
                      thread,
                      wrapWithSwipe(
                        Card(
                          clipBehavior: Clip.antiAlias,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                            side: BorderSide(
                              color: selected
                                  ? Theme.of(context).colorScheme.primary
                                  : Theme.of(context).dividerColor,
                              width: selected ? 1.5 : 1,
                            ),
                          ),
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(18),
                              onTap: onSelect,
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: LayoutBuilder(
                                  builder: (context, cardConstraints) {
                                    final favButton = IconButton(
                                      icon: Icon(
                                        isFav
                                            ? Icons.bookmark_rounded
                                            : Icons.bookmark_border_rounded,
                                        color: isFav
                                            ? Theme.of(
                                                context,
                                              ).colorScheme.primary
                                            : null,
                                      ),
                                      tooltip: isFav
                                          ? 'Remove from Favorites'
                                          : 'Save to Favorites',
                                      onPressed: onToggleFav,
                                    );
                                    final optionsButton =
                                        PopupMenuButton<String>(
                                          icon: const Icon(
                                            Icons.more_vert_rounded,
                                            size: 20,
                                          ),
                                          tooltip: 'Thread options',
                                          constraints: const BoxConstraints(
                                            minWidth: 44,
                                            minHeight: 44,
                                          ),
                                          onSelected: (value) {
                                            if (value == 'hide') {
                                              onHideThread();
                                            }
                                          },
                                          itemBuilder: (_) => const [
                                            PopupMenuItem<String>(
                                              value: 'hide',
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    Icons
                                                        .visibility_off_outlined,
                                                    size: 18,
                                                  ),
                                                  SizedBox(width: 8),
                                                  Text('Hide thread'),
                                                ],
                                              ),
                                            ),
                                          ],
                                        );

                                    return Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        if (thumb != null) ...[
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                            child: OrbixaCachedImage(
                                              url: thumb,
                                              fallbackUrl:
                                                  opAttachment != null &&
                                                      opAttachment.mediaKind !=
                                                          MediaKind.video
                                                  ? opAttachment.mediaUrl
                                                  : null,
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
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                thread.displayTitle,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .titleSmall
                                                    ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                              ),
                                              if (thread
                                                  .opPost
                                                  .commentText
                                                  .isNotEmpty) ...[
                                                const SizedBox(height: 3),
                                                LinkifiedText(
                                                  thread.opPost.commentText,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  highlightKeywords:
                                                      highlightedKeywords,
                                                  style: Theme.of(
                                                    context,
                                                  ).textTheme.bodySmall,
                                                ),
                                              ],
                                              const SizedBox(height: 6),
                                              _ThreadStatPills(
                                                thread: thread,
                                                showBoardBadge: showAllStarred,
                                              ),
                                            ],
                                          ),
                                        ),
                                        Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [favButton, optionsButton],
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }

                  final bottomPadding =
                      12.0 + MediaQuery.paddingOf(context).bottom;
                  return Stack(
                    children: [
                      AppleStatusBarScroll(
                        controller: _scrollController,
                        child: OrbixaRefreshIndicator(
                          onRefresh: () => _refreshCatalog(
                            showAllStarred: showAllStarred,
                            usePaged: usePaged,
                          ),
                          child:
                              cardStyle != CatalogCardStyle.fullHeightMedia &&
                                  viewMode == CatalogViewMode.masonryGrid
                              ? CustomScrollView(
                                  key: storageKey,
                                  controller: _scrollController,
                                  cacheExtent: DevicePerformance
                                      .current
                                      .scrollCacheExtent,
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  slivers: [
                                    SliverPadding(
                                      padding: EdgeInsets.fromLTRB(
                                        kCatalogGridPadding,
                                        0,
                                        kCatalogGridPadding,
                                        bottomPadding,
                                      ),
                                      sliver: SliverList(
                                        delegate: SliverChildBuilderDelegate(
                                          (context, rowIndex) {
                                            final rowCount =
                                                (filtered.length / gridColumns)
                                                    .ceil();
                                            return Padding(
                                              padding: EdgeInsets.only(
                                                bottom: rowIndex == rowCount - 1
                                                    ? 0
                                                    : kCatalogGridSpacing,
                                              ),
                                              child: Row(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  for (
                                                    var col = 0;
                                                    col < gridColumns;
                                                    col++
                                                  ) ...[
                                                    if (col > 0)
                                                      const SizedBox(
                                                        width:
                                                            kCatalogGridSpacing,
                                                      ),
                                                    Expanded(
                                                      child: Builder(
                                                        builder: (context) {
                                                          final index =
                                                              rowIndex *
                                                                  gridColumns +
                                                              col;
                                                          if (index >=
                                                              filtered.length) {
                                                            return const SizedBox.shrink();
                                                          }
                                                          return buildThreadItem(
                                                            context,
                                                            index,
                                                          );
                                                        },
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            );
                                          },
                                          childCount:
                                              (filtered.length / gridColumns)
                                                  .ceil(),
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : ListView.separated(
                                  key: storageKey,
                                  controller: _scrollController,
                                  cacheExtent: DevicePerformance
                                      .current
                                      .scrollCacheExtent,
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  padding: EdgeInsets.fromLTRB(
                                    12,
                                    0,
                                    12,
                                    bottomPadding,
                                  ),
                                  itemCount: filtered.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: 8),
                                  itemBuilder: buildThreadItem,
                                ),
                        ),
                      ),
                      if (_pendingChangeCount > 0 &&
                          _pendingPillLabel.isNotEmpty)
                        Positioned(
                          top: 8,
                          left: 0,
                          right: 0,
                          child: Center(
                            child: FilledButton.icon(
                              key: const ValueKey('catalog_refresh_pill'),
                              icon: const Icon(
                                Icons.arrow_upward_rounded,
                                size: 18,
                              ),
                              label: Text(_pendingPillLabel),
                              onPressed: _applyPendingCatalog,
                            ),
                          ),
                        ),
                    ],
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

List<Widget> _buildStatusBadges(BuildContext context, Thread thread) {
  final badges = <Widget>[];
  if (thread.isSticky) {
    badges.add(
      const _ThreadStatusBadge(label: 'Sticky', icon: Icons.push_pin_rounded),
    );
  }
  if (thread.isLocked) {
    badges.add(
      const _ThreadStatusBadge(label: 'Locked', icon: Icons.lock_rounded),
    );
  }
  if (thread.isArchived) {
    badges.add(
      const _ThreadStatusBadge(
        label: 'Archived',
        icon: Icons.inventory_2_outlined,
      ),
    );
  }
  return badges;
}

class _ThreadStatusBadge extends StatelessWidget {
  const _ThreadStatusBadge({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: colors.primary.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: colors.primary),
          const SizedBox(width: 3),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: colors.primary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

String _formatRelativeBump(DateTime? dt) {
  if (dt == null) return '';
  final diff = DateTime.now().difference(dt);
  if (diff.inSeconds < 60) return 'now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m';
  if (diff.inHours < 24) return '${diff.inHours}h';
  if (diff.inDays < 30) return '${diff.inDays}d';
  return '${(diff.inDays / 30).floor()}mo';
}

class _StatPill extends StatelessWidget {
  const _StatPill({required this.label, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final themeColors = OrbixaThemeColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: themeColors.statPillBg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: themeColors.statPillFg),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: themeColors.statPillFg,
              fontSize: 11,
              fontWeight: FontWeight.w500,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

class _ThreadStatPills extends StatelessWidget {
  const _ThreadStatPills({required this.thread, required this.showBoardBadge});

  final Thread thread;
  final bool showBoardBadge;

  @override
  Widget build(BuildContext context) {
    final bumpLabel = _formatRelativeBump(
      thread.lastModified ?? thread.opPost.timestamp,
    );
    return Wrap(
      spacing: 5,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (showBoardBadge) _StatPill(label: '/${thread.boardId}/'),
        _StatPill(
          icon: Icons.chat_bubble_outline_rounded,
          label: '${thread.replyCount}',
        ),
        _StatPill(icon: Icons.image_outlined, label: '${thread.imageCount}'),
        if (bumpLabel.isNotEmpty)
          _StatPill(icon: Icons.schedule_rounded, label: bumpLabel),
        ..._buildStatusBadges(context, thread),
      ],
    );
  }
}

class _MasonryCatalogCard extends StatelessWidget {
  const _MasonryCatalogCard({
    required this.thread,
    required this.attachment,
    required this.selected,
    required this.isFavorite,
    this.isLocallyArchived = false,
    required this.showBoardBadge,
    this.highlightKeywords = const <String>[],
    required this.onTap,
    required this.onToggleFavorite,
    required this.onHide,
  });

  final Thread thread;
  final Attachment? attachment;
  final bool selected;
  final bool isFavorite;
  final bool isLocallyArchived;
  final bool showBoardBadge;
  final List<String> highlightKeywords;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final thumbnailUrl = attachment?.thumbnailUrl;
    final mediaUrl = attachment?.mediaUrl;
    final isVideo = attachment?.mediaKind == MediaKind.video;
    final primaryUrl = (thumbnailUrl != null && thumbnailUrl.isNotEmpty)
        ? thumbnailUrl
        : (!isVideo && mediaUrl != null && mediaUrl.isNotEmpty
              ? mediaUrl
              : null);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Card(
        elevation: selected ? 3 : 0,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: selected ? colors.primary : Theme.of(context).dividerColor,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final imageHeight = catalogCardImageHeight(
                cardWidth: constraints.maxWidth,
                attachment: attachment,
              );
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: imageHeight,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (primaryUrl != null)
                          Consumer(
                            builder: (context, ref, _) {
                              final blurred = ref.watch(
                                stealthPrivacyModeProvider,
                              );
                              final animatedThumbs = ref.watch(
                                animatedCatalogThumbnailsProvider,
                              );
                              final thumb =
                                  (isVideo &&
                                      attachment != null &&
                                      animatedThumbs)
                                  ? HoverScrubVideoThumbnail(
                                      attachment: attachment!,
                                      width: double.infinity,
                                      height: imageHeight,
                                      fit: BoxFit.cover,
                                    )
                                  : OrbixaCachedImage(
                                      url: primaryUrl,
                                      fallbackUrl: !isVideo ? mediaUrl : null,
                                      width: double.infinity,
                                      height: imageHeight,
                                      fit: BoxFit.cover,
                                      errorWidget: Container(
                                        color: colors.surfaceContainerHighest,
                                        alignment: Alignment.center,
                                        child: Icon(
                                          Icons.image_not_supported_outlined,
                                          color: colors.onSurfaceVariant,
                                        ),
                                      ),
                                    );
                              return StealthImageWrapper(
                                blurred: blurred,
                                child: thumb,
                              );
                            },
                          )
                        else
                          Container(
                            color: colors.surfaceContainerHighest.withValues(
                              alpha: 0.65,
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.article_outlined,
                              size: 28,
                              color: colors.onSurfaceVariant.withValues(
                                alpha: 0.7,
                              ),
                            ),
                          ),
                        if (isLocallyArchived || thread.isArchived)
                          Positioned(
                            top: 8,
                            left: 8,
                            child: Tooltip(
                              message: 'Archived locally',
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.surface.withValues(alpha: 0.84),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 7,
                                      height: 7,
                                      decoration: BoxDecoration(
                                        color: colors.primary,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Saved',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                            fontSize: 10,
                                            color: colors.onSurface,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        if (isVideo)
                          Positioned(
                            left: 6,
                            bottom: 6,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.68),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.play_arrow_rounded,
                                      size: 13,
                                      color: Colors.white,
                                    ),
                                    SizedBox(width: 2),
                                    Text(
                                      'Video',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        Positioned(
                          top: 4,
                          right: 4,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.surface.withValues(alpha: 0.78),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: Icon(
                                    isFavorite
                                        ? Icons.bookmark_rounded
                                        : Icons.bookmark_border_rounded,
                                    size: 18,
                                    color: isFavorite ? colors.primary : null,
                                  ),
                                  tooltip: isFavorite
                                      ? 'Remove from Favorites'
                                      : 'Save to Favorites',
                                  onPressed: onToggleFavorite,
                                ),
                                PopupMenuButton<String>(
                                  icon: const Icon(
                                    Icons.more_vert_rounded,
                                    size: 18,
                                  ),
                                  tooltip: 'Thread options',
                                  onSelected: (value) {
                                    if (value == 'hide') {
                                      onHide();
                                    }
                                  },
                                  itemBuilder: (_) => const [
                                    PopupMenuItem<String>(
                                      value: 'hide',
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.visibility_off_outlined,
                                            size: 18,
                                          ),
                                          SizedBox(width: 8),
                                          Text('Hide thread'),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          thread.displayTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                                height: 1.25,
                              ),
                        ),
                        if (thread.opPost.commentText.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          LinkifiedText(
                            thread.opPost.commentText,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            highlightKeywords: highlightKeywords,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  fontSize: 11.5,
                                  color: colors.onSurfaceVariant,
                                  height: 1.3,
                                ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        _ThreadStatPills(
                          thread: thread,
                          showBoardBadge: showBoardBadge,
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _FullHeightThreadCard extends StatelessWidget {
  const _FullHeightThreadCard({
    required this.thread,
    required this.attachment,
    required this.selected,
    required this.isFavorite,
    required this.showBoardBadge,
    this.highlightKeywords = const <String>[],
    required this.onTap,
    required this.onToggleFavorite,
    required this.onHide,
  });

  final Thread thread;
  final Attachment? attachment;
  final bool selected;
  final bool isFavorite;
  final bool showBoardBadge;
  final List<String> highlightKeywords;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) {
    final mediaUrl = attachment?.mediaUrl;
    final thumbnailUrl = attachment?.thumbnailUrl;
    final isImage = attachment?.mediaKind == MediaKind.image;
    final isVideo = attachment?.mediaKind == MediaKind.video;
    final primaryUrl = isImage
        ? ((mediaUrl != null && mediaUrl.isNotEmpty) ? mediaUrl : thumbnailUrl)
        : ((thumbnailUrl != null && thumbnailUrl.isNotEmpty)
              ? thumbnailUrl
              : null);
    final width = attachment?.width;
    final height = attachment?.height;
    final hasDimensions =
        width != null && height != null && width > 0 && height > 0;

    Widget? mediaSection;
    if (primaryUrl != null && primaryUrl.isNotEmpty) {
      // A portrait clip (phone video) used to shrink to its aspect ratio and
      // then sit on the trailing edge, because the card stretches the stack
      // and the stack aligned its child bottom-right. Keep the file's
      // orientation and center that frame in the card.
      mediaSection = LayoutBuilder(
        builder: (context, constraints) {
          const maxMediaHeight = 460.0;
          final maxWidth =
              constraints.maxWidth.isFinite && constraints.maxWidth > 0
              ? constraints.maxWidth
              : 320.0;
          final aspect = hasDimensions
              ? (width / height).clamp(0.45, 2.4)
              : 16 / 9;
          var frameWidth = maxWidth;
          var frameHeight = frameWidth / aspect;
          if (frameHeight > maxMediaHeight) {
            frameHeight = maxMediaHeight;
            frameWidth = frameHeight * aspect;
          }
          final image = OrbixaCachedImage(
            url: primaryUrl,
            fallbackUrl: thumbnailUrl != primaryUrl ? thumbnailUrl : null,
            width: frameWidth,
            height: frameHeight,
            fit: BoxFit.cover,
            errorWidget: Container(
              width: frameWidth,
              height: frameHeight,
              color: Colors.black26,
              alignment: Alignment.center,
              child: const Icon(Icons.image_not_supported),
            ),
          );
          return Align(
            alignment: Alignment.center,
            child: SizedBox(
              width: frameWidth,
              height: frameHeight,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  image,
                  if (isVideo)
                    const Positioned(
                      right: 8,
                      bottom: 8,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Color(0xA6000000),
                          borderRadius: BorderRadius.all(Radius.circular(16)),
                        ),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.play_arrow_rounded,
                                size: 16,
                                color: Colors.white,
                              ),
                              SizedBox(width: 2),
                              Text(
                                'Video',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Card(
        elevation: selected ? 4 : 0,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: selected
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).dividerColor,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ?mediaSection,
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      thread.displayTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (thread.opPost.commentText.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      LinkifiedText(
                        thread.opPost.commentText,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        highlightKeywords: highlightKeywords,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _ThreadStatPills(
                            thread: thread,
                            showBoardBadge: showBoardBadge,
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            isFavorite
                                ? Icons.bookmark_rounded
                                : Icons.bookmark_border_rounded,
                            color: isFavorite
                                ? Theme.of(context).colorScheme.primary
                                : null,
                          ),
                          tooltip: isFavorite
                              ? 'Remove from Favorites'
                              : 'Save to Favorites',
                          onPressed: onToggleFavorite,
                        ),
                        PopupMenuButton<String>(
                          icon: const Icon(Icons.more_vert_rounded, size: 20),
                          tooltip: 'Thread options',
                          constraints: const BoxConstraints(
                            minWidth: 44,
                            minHeight: 44,
                          ),
                          onSelected: (value) {
                            if (value == 'hide') {
                              onHide();
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem<String>(
                              value: 'hide',
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.visibility_off_outlined, size: 18),
                                  SizedBox(width: 8),
                                  Text('Hide thread'),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
