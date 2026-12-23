import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../../app/providers.dart';
import '../../app/widgets/apple_status_bar_scroll.dart';
import '../../app/widgets/orbixa_refresh_indicator.dart';
import '../../platform/device_performance.dart';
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

const double kCatalogGridPadding = 2;
const double kCatalogGridSpacing = 2;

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
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: filter.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close, size: 18),
                            tooltip: 'Clear filter',
                            onPressed: () {
                              _filterCtrl.clear();
                              ref.read(catalogFilterProvider.notifier).state =
                                  '';
                            },
                          )
                        : null,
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
                    ? 'Switch to Timeline View'
                    : 'Switch to Media Grid View',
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
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  if (hiddenThreadIds.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: ActionChip(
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
                    ),
                    if (starredBoards.isNotEmpty) const SizedBox(width: 8),
                  ],
                  if (starredBoards.isNotEmpty)
                    _CatalogBoardTab(
                      label: 'All Starred (${starredBoards.length})',
                      selected: showAllStarred,
                      onTap: () {
                        ref.read(selectedBoardProvider.notifier).state = null;
                      },
                    ),
                  for (final fav in starredBoards)
                    _CatalogBoardTab(
                      label: '/${fav.boardId}/',
                      selected:
                          board?.scopedId == '${fav.sourceId}:${fav.boardId}',
                      onTap: () {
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
              ),
            ),
          )
        else
          const Divider(height: 1, thickness: 1),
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
                      final row = _TimelineThreadRow(
                        thread: thread,
                        attachment: opAttachment,
                        selected: selected,
                        isFavorite: isFav,
                        isLocallyArchived: isLocallyArchived,
                        showBoardBadge: showAllStarred,
                        fullHeightMedia: true,
                        highlightKeywords: highlightedKeywords,
                        onTap: onSelect,
                        onToggleFavorite: onToggleFav,
                        onHide: onHideThread,
                      );
                      return _wrapCatalogPrefetch(thread, wrapWithSwipe(row));
                    }

                    if (viewMode == CatalogViewMode.masonryGrid) {
                      return _wrapCatalogPrefetch(
                        thread,
                        _MediaWallTile(
                          thread: thread,
                          attachment: opAttachment,
                          selected: selected,
                          isLocallyArchived: isLocallyArchived,
                          onTap: onSelect,
                        ),
                      );
                    }

                    return _wrapCatalogPrefetch(
                      thread,
                      wrapWithSwipe(
                        _TimelineThreadRow(
                          thread: thread,
                          attachment: opAttachment,
                          selected: selected,
                          isFavorite: isFav,
                          isLocallyArchived: isLocallyArchived,
                          showBoardBadge: showAllStarred,
                          fullHeightMedia: false,
                          highlightKeywords: highlightedKeywords,
                          onTap: onSelect,
                          onToggleFavorite: onToggleFav,
                          onHide: onHideThread,
                        ),
                      ),
                    );
                  }

                  final bottomPadding =
                      12.0 + MediaQuery.paddingOf(context).bottom;
                  final isDark =
                      Theme.of(context).brightness == Brightness.dark;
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
                                        kCatalogGridPadding,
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
                                  padding: EdgeInsets.only(
                                    bottom: bottomPadding,
                                  ),
                                  itemCount: filtered.length,
                                  separatorBuilder: (_, _) =>
                                      const Divider(height: 1, thickness: 1),
                                  itemBuilder: buildThreadItem,
                                ),
                        ),
                      ),
                      if (_pendingChangeCount > 0 &&
                          _pendingPillLabel.isNotEmpty)
                        Positioned(
                          top: 10,
                          left: 0,
                          right: 0,
                          child: Center(
                            child: FilledButton.icon(
                              key: const ValueKey('catalog_refresh_pill'),
                              style: FilledButton.styleFrom(
                                backgroundColor: isDark
                                    ? const Color(0xFF16181C)
                                    : const Color(0xFF0F1419),
                                foregroundColor: Colors.white,
                                side: BorderSide(
                                  color: isDark
                                      ? const Color(0xFF2F3336)
                                      : Colors.transparent,
                                ),
                                elevation: 2,
                                minimumSize: const Size(0, 38),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                              ),
                              icon: const Icon(
                                Icons.arrow_upward_rounded,
                                size: 16,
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

class _CatalogBoardTab extends StatelessWidget {
  const _CatalogBoardTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? colors.onSurface : colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              height: 3,
              width: selected ? 32 : 0,
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ],
        ),
      ),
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
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: colors.onSurfaceVariant),
        const SizedBox(width: 3),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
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

class _ThreadMetaRow extends StatelessWidget {
  const _ThreadMetaRow({
    required this.thread,
    required this.showBoardBadge,
    this.isLocallyArchived = false,
  });

  final Thread thread;
  final bool showBoardBadge;
  final bool isLocallyArchived;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final metaStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
      fontSize: 13,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Wrap(
      spacing: 16,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (showBoardBadge)
          Text('/${thread.boardId}/', style: metaStyle),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.chat_bubble_outline_rounded,
              size: 15,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Text('${thread.replyCount}', style: metaStyle),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.image_outlined,
              size: 15,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Text('${thread.imageCount}', style: metaStyle),
          ],
        ),
        if (isLocallyArchived)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.inventory_2_outlined,
                size: 14,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Text('Saved', style: metaStyle),
            ],
          ),
        ..._buildStatusBadges(context, thread),
      ],
    );
  }
}

/// X-style full-bleed hairline timeline row for a catalog OP thread.
class _TimelineThreadRow extends StatelessWidget {
  const _TimelineThreadRow({
    required this.thread,
    required this.attachment,
    required this.selected,
    required this.isFavorite,
    required this.isLocallyArchived,
    required this.showBoardBadge,
    required this.fullHeightMedia,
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
  final bool fullHeightMedia;
  final List<String> highlightKeywords;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final mediaUrl = attachment?.mediaUrl;
    final thumbnailUrl = attachment?.thumbnailUrl;
    final isImage = attachment?.mediaKind == MediaKind.image;
    final isVideo = attachment?.mediaKind == MediaKind.video;
    final primaryUrl = fullHeightMedia && isImage
        ? ((mediaUrl != null && mediaUrl.isNotEmpty) ? mediaUrl : thumbnailUrl)
        : ((thumbnailUrl != null && thumbnailUrl.isNotEmpty)
              ? thumbnailUrl
              : (!isVideo && mediaUrl != null && mediaUrl.isNotEmpty
                    ? mediaUrl
                    : null));
    final width = attachment?.width;
    final height = attachment?.height;
    final hasDimensions =
        width != null && height != null && width > 0 && height > 0;
    final bumpLabel = _formatRelativeBump(
      thread.lastModified ?? thread.opPost.timestamp,
    );

    Widget? mediaSection;
    if (primaryUrl != null && primaryUrl.isNotEmpty) {
      mediaSection = LayoutBuilder(
        builder: (context, constraints) {
          final maxMediaHeight = fullHeightMedia ? 460.0 : 320.0;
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
            if (fullHeightMedia) {
              frameWidth = frameHeight * aspect;
            }
          }
          if (frameHeight < 120.0) {
            frameHeight = 120.0;
          }
          return Consumer(
            builder: (context, ref, _) {
              final blurred = ref.watch(stealthPrivacyModeProvider);
              final animatedThumbs = ref.watch(
                animatedCatalogThumbnailsProvider,
              );
              final image =
                  (isVideo && attachment != null && animatedThumbs)
                  ? HoverScrubVideoThumbnail(
                      attachment: attachment!,
                      width: frameWidth,
                      height: frameHeight,
                      fit: BoxFit.cover,
                    )
                  : OrbixaCachedImage(
                      url: primaryUrl,
                      fallbackUrl: !isVideo && mediaUrl != primaryUrl
                          ? mediaUrl
                          : (thumbnailUrl != primaryUrl ? thumbnailUrl : null),
                      width: frameWidth,
                      height: frameHeight,
                      fit: BoxFit.cover,
                      errorWidget: Container(
                        width: frameWidth,
                        height: frameHeight,
                        color: colors.surfaceContainer,
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.image_not_supported_outlined,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    );
              return Align(
                alignment: Alignment.center,
                child: Container(
                  width: frameWidth,
                  height: frameHeight,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: colors.outlineVariant),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      StealthImageWrapper(blurred: blurred, child: image),
                      if (isVideo)
                        const Positioned(
                          left: 10,
                          bottom: 10,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Color(0xB3000000),
                              borderRadius: BorderRadius.all(
                                Radius.circular(6),
                              ),
                            ),
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.play_arrow_rounded,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                  SizedBox(width: 2),
                                  Text(
                                    'Video',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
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
        },
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Material(
        color: selected
            ? colors.onSurface.withValues(alpha: 0.05)
            : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              thread.displayTitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: colors.onSurface,
                                height: 1.25,
                              ),
                            ),
                          ),
                          if (bumpLabel.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Text(
                              '· $bumpLabel',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w400,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    PopupMenuButton<String>(
                      icon: Icon(
                        Icons.more_horiz_rounded,
                        size: 20,
                        color: colors.onSurfaceVariant,
                      ),
                      tooltip: 'Thread options',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 36,
                        minHeight: 36,
                      ),
                      onSelected: (value) {
                        if (value == 'favorite') {
                          onToggleFavorite();
                        } else if (value == 'hide') {
                          onHide();
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem<String>(
                          value: 'favorite',
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isFavorite
                                    ? Icons.bookmark_rounded
                                    : Icons.bookmark_border_rounded,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                isFavorite
                                    ? 'Remove from Favorites'
                                    : 'Save to Favorites',
                              ),
                            ],
                          ),
                        ),
                        const PopupMenuItem<String>(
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
                if (thread.opPost.commentText.isNotEmpty &&
                    thread.opPost.commentText.trim() !=
                        thread.displayTitle.trim()) ...[
                  const SizedBox(height: 4),
                  LinkifiedText(
                    thread.opPost.commentText,
                    maxLines: fullHeightMedia ? 5 : 3,
                    overflow: TextOverflow.ellipsis,
                    highlightKeywords: highlightKeywords,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
                if (mediaSection != null) ...[
                  const SizedBox(height: 10),
                  mediaSection,
                ],
                const SizedBox(height: 10),
                _ThreadMetaRow(
                  thread: thread,
                  showBoardBadge: showBoardBadge,
                  isLocallyArchived: isLocallyArchived,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tight X profile-media style grid tile: no card chrome, no bookmark overlay.
class _MediaWallTile extends StatelessWidget {
  const _MediaWallTile({
    required this.thread,
    required this.attachment,
    required this.selected,
    this.isLocallyArchived = false,
    required this.onTap,
  });

  final Thread thread;
  final Attachment? attachment;
  final bool selected;
  final bool isLocallyArchived;
  final VoidCallback onTap;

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
      child: GestureDetector(
        onTap: onTap,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final imageHeight = catalogCardImageHeight(
              cardWidth: constraints.maxWidth,
              attachment: attachment,
            );
            return Container(
              height: imageHeight,
              decoration: BoxDecoration(
                border: selected
                    ? Border.all(color: colors.primary, width: 2)
                    : null,
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (primaryUrl != null)
                    Consumer(
                      builder: (context, ref, _) {
                        final blurred = ref.watch(stealthPrivacyModeProvider);
                        final animatedThumbs = ref.watch(
                          animatedCatalogThumbnailsProvider,
                        );
                        final thumb =
                            (isVideo && attachment != null && animatedThumbs)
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
                                  color: colors.surfaceContainer,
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
                      color: colors.surfaceContainer,
                      padding: const EdgeInsets.all(8),
                      alignment: Alignment.bottomLeft,
                      child: Text(
                        thread.displayTitle,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  if (isVideo)
                    const Positioned(
                      left: 6,
                      bottom: 6,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Color(0xB3000000),
                          borderRadius: BorderRadius.all(Radius.circular(4)),
                        ),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          child: Icon(
                            Icons.play_arrow_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  if (isLocallyArchived || thread.isArchived)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: colors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
