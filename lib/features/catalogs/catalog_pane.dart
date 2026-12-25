import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/library_service.dart';
import '../../app/orbixa_icons.dart';
import '../../app/post_actions.dart';
import '../../app/providers.dart';
import '../../app/widgets/apple_status_bar_scroll.dart';
import '../../app/widgets/orbixa_refresh_indicator.dart';
import '../../platform/device_performance.dart';
import '../../app/theme.dart';
import '../../app/widgets/cache_status_banner.dart';
import '../../app/widgets/orbixa_status_view.dart';
import '../../app/widgets/post_layout.dart';
import '../../app/widgets/refresh_pill.dart';
import '../../core/errors/orbixa_error.dart';
import '../media/media_route.dart';
import '../media/orbixa_cached_image.dart';
import 'catalog_layout.dart';
import 'catalog_prefetch.dart';
import 'catalog_refresh.dart';
import 'catalog_rows.dart';
import 'catalog_toolbar.dart';

/// Catalog & paginated board browser with keyword content filtering.
/// Shows the feed that was opened last: a board, or all starred boards.
class SelectedCatalogPane extends ConsumerWidget {
  const SelectedCatalogPane({super.key, this.showBoardTabs = true});

  /// See [CatalogPane.showBoardTabs].
  final bool showBoardTabs;

  @override
  Widget build(BuildContext context, WidgetRef ref) => CatalogPane(
    board: ref.watch(selectedBoardProvider),
    showBoardTabs: showBoardTabs,
  );
}

/// The feed of one board, or of all starred boards.
class CatalogPane extends ConsumerStatefulWidget {
  const CatalogPane({
    super.key,
    required this.board,
    this.showBoardTabs = true,
    this.foldTools = false,
    this.onBoardSelected,
    this.onThreadSelected,
  });

  /// The board to show, or null for all starred boards.
  final Board? board;

  /// Whether the starred boards can be picked above the feed.
  final bool showBoardTabs;

  /// Whether the filter and layout buttons wait behind a button beside the
  /// board tabs. Without tabs they always show.
  final bool foldTools;

  /// Called after one of the board tabs picked another board.
  final VoidCallback? onBoardSelected;
  final VoidCallback? onThreadSelected;

  @override
  ConsumerState<CatalogPane> createState() => _CatalogPaneState();
}

class _CatalogPaneState extends ConsumerState<CatalogPane> {
  final TextEditingController _filterCtrl = TextEditingController();
  final FocusNode _filterFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  /// Whether folded tools were opened.
  bool _toolsOpen = false;

  String? _catalogViewKey;
  _SavedCopyKey? _savedCopyKey;
  List<Thread>? _savedCopyThreads;
  List<Thread>? _heldThreads;

  /// The loaded feed that [_heldThreads] was last compared with.
  List<Thread>? _comparedLive;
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
    if (ref.read(catalogFilterFocusRequestProvider)) _takeFilterFocusSoon();
  }

  void _takeFilterFocusSoon() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // The feeds of the other tabs are open too, but not on the screen.
      if (!mounted || !TickerMode.valuesOf(context).enabled) return;
      ref.read(catalogFilterFocusRequestProvider.notifier).state = false;
      if (widget.foldTools && !_toolsOpen) {
        // The field is there after the next build.
        setState(() => _toolsOpen = true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _filterFocusNode.requestFocus();
        });
        return;
      }
      _filterFocusNode.requestFocus();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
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
    final shown = widget.board;
    final board =
        (shown != null &&
            shown.sourceId == thread.sourceId &&
            shown.boardId == thread.boardId)
        ? shown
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
    _comparedLive = null;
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
      ref.read(starredFeedOnScreenProvider).threads = null;
    });
    // The new threads are at the top.
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  bool _providerBusy(AsyncValue<dynamic> value) =>
      value.isLoading || value.isRefreshing || value.isReloading;

  Future<void> _refreshCatalog({
    required bool showAllStarred,
    required bool usePaged,
  }) async {
    final board = widget.board;
    _armCatalogRefreshHold();
    try {
      if (showAllStarred) {
        await _refreshStarred();
      } else if (usePaged) {
        final pending = ref.refresh(
          boardPageProvider((
            board: boardKeyOf(board!),
            page: ref.read(boardPageNumberProvider(boardKeyOf(board))),
          )).future,
        );
        await pending;
      } else {
        final pending = ref.refresh(catalogProvider(boardKeyOf(board!)).future);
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

  /// The feed as it was last saved. Read once each time a view opens, because
  /// typing in the filter or scrolling redraws the page many times.
  List<Thread>? _savedCopy({
    required String viewKey,
    required ImageboardSource? source,
    required Board? board,
    required int? page,
  }) {
    final key = (viewKey: viewKey, source: source);
    if (key == _savedCopyKey) return _savedCopyThreads;
    _savedCopyKey = key;
    final service = ref.read(boardThreadServiceProvider);
    List<Thread>? threads;
    if (source != null && board != null) {
      threads = page != null
          ? service.peekBoardPage(source, board, page)?.data.threads
          : service.peekCatalog(source, board)?.data;
    }
    return _savedCopyThreads = (threads?.isEmpty ?? true) ? null : threads;
  }

  /// Decides whether a board's feed shows what just loaded or keeps what the
  /// reader has on screen.
  void _trackBoardFeed(
    AsyncValue<List<Thread>> threadsAsync,
    CacheNotice? cacheNotice,
  ) {
    if (_providerBusy(threadsAsync) &&
        _heldThreads != null &&
        _heldThreads!.isNotEmpty) {
      _holdUntilApply = true;
      _refreshInFlight = true;
    } else if (_refreshInFlight && !_providerBusy(threadsAsync)) {
      _refreshInFlight = false;
    }

    final liveThreads = threadsAsync.asData?.value;
    final cacheRevalidating = cacheNotice?.isRevalidating ?? false;
    final fetchSettled =
        !_providerBusy(threadsAsync) &&
        (threadsAsync.hasValue || threadsAsync.hasError) &&
        !cacheRevalidating;
    if (threadsAsync.hasError) {
      _holdUntilApply = false;
      _pendingChangeCount = 0;
      _pendingPillLabel = '';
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
  }

  /// Decides what the Home feed shows while boards come in one by one: what
  /// the reader has on screen stays, and the rest waits behind the pill.
  void _trackStarredFeed(StarredCatalogResult result, List<Favorite> starred) {
    final onScreen = ref.read(starredFeedOnScreenProvider);
    final live = result.threads;
    if (live.isEmpty) {
      _showStarred(onScreen, null);
      return;
    }
    final boards = {for (final f in starred) (f.sourceId, f.boardId)};
    final held = (_heldThreads ?? onScreen.threads)
        ?.where((t) => boards.contains((t.sourceId, t.boardId)))
        .toList();
    // With nothing saved, boards flow in for a reader who hasn't scrolled yet.
    final isAtTop =
        !_scrollController.hasClients || _scrollController.offset <= 0;
    final flowsIn = result.startedEmpty && isAtTop && _pendingChangeCount == 0;
    if (held == null || held.isEmpty || flowsIn) {
      _showStarred(onScreen, live);
      return;
    }
    if (identical(live, _comparedLive) && held.length == _heldThreads?.length) {
      return;
    }
    final diff = diffCatalogRefresh(held, live);
    if (!diff.shouldHold) {
      _showStarred(onScreen, live);
      return;
    }
    _comparedLive = live;
    _heldThreads = onScreen.threads = held;
    _holdUntilApply = true;
    _pendingChangeCount = diff.pillCount;
    _pendingPillLabel = diff.pillLabel;
  }

  void _showStarred(StarredFeedOnScreen onScreen, List<Thread>? threads) {
    _heldThreads = onScreen.threads = threads;
    _comparedLive = threads;
    _holdUntilApply = threads != null;
    _pendingChangeCount = 0;
    _pendingPillLabel = '';
  }

  /// Loads the starred boards again and waits for the last one.
  Future<void> _refreshStarred() async {
    ref.invalidate(starredCatalogProvider);
    final done = Completer<void>();
    final subscription = ref.listenManual(starredCatalogProvider, (_, next) {
      final isDone = next.hasError || (next.value?.isComplete ?? false);
      if (!next.isLoading && isDone && !done.isCompleted) done.complete();
    }, fireImmediately: true);
    try {
      await done.future;
    } finally {
      subscription.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final board = widget.board;
    final feedKey = board == null ? null : boardKeyOf(board);
    final filterProvider = catalogFilterProvider(feedKey);
    final filter = ref.watch(filterProvider);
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
    final pageNum = feedKey == null
        ? 1
        : ref.watch(boardPageNumberProvider(feedKey));
    final activeThread = ref.watch(selectedThreadSummaryProvider);
    final favorites = ref.watch(favoritesListProvider);
    final links = ref.watch(threadLinksProvider);
    final snapshots = ref.watch(archiveSnapshotsProvider);
    final archivedThreadIds = {
      for (final s in snapshots) '${s.sourceId}:${s.boardId}:${s.threadId}',
    };
    final starredBoards = ref.watch(starredBoardsProvider);
    final favoriteIds = {for (final f in favorites) f.id};
    final showAllStarred = board == null && starredBoards.isNotEmpty;

    if (board == null && !showAllStarred) {
      return const OrbixaStatusView(
        icon: OrbixaIcons.grid,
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
                    .watch(
                      boardPageProvider((
                        board: boardKeyOf(board!),
                        page: pageNum,
                      )),
                    )
                    .whenData((p) => p?.threads ?? const [])
              : ref.watch(catalogProvider(boardKeyOf(board!))));

    final viewKey = catalogRefreshViewKey(
      showAllStarred: showAllStarred,
      boardScopedId: board?.scopedId,
      usePaged: usePaged,
      pageNum: pageNum,
    );
    final sources = ref.watch(sourcesProvider);
    final source =
        sources.where((s) => s.id == board?.sourceId).firstOrNull ??
        ref.watch(selectedSourceProvider);
    // Only looked at while the live feed loads.
    final cachedPaint =
        !showAllStarred && threadsAsync.isLoading && !threadsAsync.hasError
        ? _savedCopy(
            viewKey: viewKey,
            source: source,
            board: board,
            page: usePaged ? pageNum : null,
          )
        : null;
    final AsyncValue<List<Thread>> paintedThreads = paintCachedWhileLoading(
      threadsAsync,
      cachedPaint,
    );

    _resetHoldForView(viewKey);

    if (showAllStarred) {
      if (starredResult != null) {
        _trackStarredFeed(starredResult, starredBoards);
      }
    } else {
      _trackBoardFeed(threadsAsync, catalogCacheNotice);
    }

    final AsyncValue<List<Thread>> viewThreads =
        (_holdUntilApply && _heldThreads != null && !threadsAsync.hasError)
        ? AsyncData<List<Thread>>(_heldThreads!)
        : paintedThreads;

    ref.listen(catalogFilterFocusRequestProvider, (_, requested) {
      if (requested) _takeFilterFocusSoon();
    });
    ref.listen(homeScrollToTopProvider, (_, _) {
      if (_scrollController.hasClients) {
        if (MediaQuery.disableAnimationsOf(context)) {
          _scrollController.jumpTo(0);
        } else {
          unawaited(
            _scrollController.animateTo(
              0,
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutCubic,
            ),
          );
        }
      }
    });

    void refresh() => unawaited(
      _refreshCatalog(showAllStarred: showAllStarred, usePaged: usePaged),
    );

    final foldTools =
        widget.foldTools &&
        widget.showBoardTabs &&
        ref.watch(starredBoardsProvider).isNotEmpty;
    // A filter never works out of sight.
    final showTools = !foldTools || _toolsOpen || filter.isNotEmpty;
    final toolbar = CatalogToolbar(
      controller: _filterCtrl,
      focusNode: _filterFocusNode,
      board: showAllStarred ? null : board,
      viewMode: viewMode,
      onRefresh: refresh,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CatalogBoardTabs(
          board: board,
          showBoards: widget.showBoardTabs,
          onSelected: widget.onBoardSelected,
          trailing: foldTools
              ? IconButton(
                  isSelected: showTools,
                  icon: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      const Icon(OrbixaIcons.tune, size: 22),
                      if (filter.isNotEmpty ||
                          viewMode != CatalogViewMode.compactList ||
                          cardStyle != CatalogCardStyle.compact)
                        Positioned(
                          right: -2,
                          top: -2,
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: OrbixaTheme.accentBlue,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                  tooltip: showTools
                      ? 'Close filter and layout'
                      : 'Filter and layout',
                  onPressed: () {
                    setState(() => _toolsOpen = !showTools);
                    if (showTools) {
                      ref.read(filterProvider.notifier).state = '';
                    }
                  },
                )
              : null,
        ),
        if (!foldTools || showTools) toolbar,
        if (!showAllStarred && usePaged && board != null)
          CatalogPageBar(board: boardKeyOf(board), pageCount: board.pages),
        if (showAllStarred &&
            starredFailures.isNotEmpty &&
            starredResult!.threads.isNotEmpty)
          CatalogFailureBar(
            message: _formatStarredFailureSummary(
              starredFailures,
              starredTotalBoards,
            ),
            onRetry: refresh,
          ),
        if (catalogCacheNotice != null)
          CacheStatusBanner.fromNotice(
            notice: catalogCacheNotice,
            resourceLabel: 'catalog',
            onRetry: refresh,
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
            onRetry: refresh,
          ),
        Expanded(
          child: viewThreads.when(
            skipLoadingOnReload: viewThreads.retrying,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) {
              final userError = describeOrbixaError(err, resource: 'catalog');
              return OrbixaStatusView(
                icon: OrbixaIcons.cloudOff,
                title: userError.title,
                message: userError.message,
                actionLabel: userError.canRetry ? 'Retry' : null,
                onAction: userError.canRetry ? refresh : null,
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
                if (q.isEmpty && !(starredResult?.isComplete ?? true)) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (showAllStarred && (starredResult?.allFailed ?? false)) {
                  return OrbixaStatusView(
                    icon: OrbixaIcons.cloudOff,
                    title: 'Failed to load starred boards',
                    message: _formatStarredFailureSummary(
                      starredFailures,
                      starredTotalBoards,
                    ),
                    actionLabel: 'Retry',
                    onAction: refresh,
                  );
                }
                final hasFilter = q.isNotEmpty;
                return OrbixaStatusView(
                  icon: hasFilter ? OrbixaIcons.searchOff : OrbixaIcons.inbox,
                  message: hasFilter
                      ? 'No threads match "$filter".'
                      : 'No matching threads.',
                  actionLabel: hasFilter ? 'Clear Filter' : 'Retry',
                  onAction: () {
                    if (hasFilter) {
                      _filterCtrl.clear();
                      ref.read(filterProvider.notifier).state = '';
                    } else {
                      refresh();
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
                      ref.read(libraryServiceProvider).toggleThread(thread);
                    }

                    void onHideThread() {
                      final current = ref.read(hiddenThreadIdsProvider);
                      if (!current.contains(thread.scopedId)) {
                        ref.read(hiddenThreadIdsProvider.notifier).state = [
                          ...current,
                          thread.scopedId,
                        ];
                        showOrbixaSnackBar(
                          context,
                          'Thread hidden',
                          undoLabel: 'Undo',
                          onUndo: () {
                            ref
                                .read(hiddenThreadIdsProvider.notifier)
                                .state = ref
                                .read(hiddenThreadIdsProvider)
                                .where((id) => id != thread.scopedId)
                                .toList();
                          },
                        );
                      }
                    }

                    final disableRowSwipeForBoardTabs =
                        widget.showBoardTabs &&
                        ref.watch(starredBoardsProvider).isNotEmpty &&
                        MediaQuery.sizeOf(context).width < 600;
                    Widget wrapWithSwipe(Widget child) =>
                        disableRowSwipeForBoardTabs
                        ? child
                        : SwipeableThread(
                            key: ValueKey('swipe_${thread.scopedId}_$index'),
                            onAction: (action) {
                              switch (action) {
                                case 'archive':
                                  unawaited(
                                    ref
                                        .read(archiveProgressProvider.notifier)
                                        .archiveThread(thread),
                                  );
                                case 'hide':
                                  onHideThread();
                                case 'favorite':
                                  onToggleFav();
                              }
                            },
                            child: child,
                          );

                    final isFullHeight =
                        cardStyle == CatalogCardStyle.fullHeightMedia;
                    if (viewMode == CatalogViewMode.masonryGrid) {
                      return _wrapCatalogPrefetch(
                        thread,
                        MediaWallTile(
                          thread: thread,
                          attachment: opAttachment,
                          selected: selected,
                          isLocallyArchived: isLocallyArchived,
                          onTap: onSelect,
                        ),
                      );
                    }

                    final link = links.of(thread);
                    return _wrapCatalogPrefetch(
                      thread,
                      wrapWithSwipe(
                        TimelineThreadRow(
                          thread: thread,
                          attachment: opAttachment,
                          selected: selected,
                          isBookmarked: isFav,
                          isLocallyArchived: isLocallyArchived,
                          fullHeightMedia: isFullHeight,
                          highlightKeywords: highlightedKeywords,
                          onTap: onSelect,
                          onOpenMedia: opAttachment == null
                              ? null
                              : () {
                                  final cached = ref
                                      .read(databaseProvider)
                                      .getCachedThread(
                                        thread.sourceId,
                                        thread.boardId,
                                        thread.threadId,
                                      );
                                  final attachments = cached != null
                                      ? cached.posts
                                            .expand((p) => p.attachments)
                                            .toList()
                                      : thread.opPost.attachments;
                                  final list = attachments.isNotEmpty
                                      ? attachments
                                      : [opAttachment];
                                  ref
                                          .read(
                                            selectedThreadSummaryProvider
                                                .notifier,
                                          )
                                          .state =
                                      thread;
                                  unawaited(
                                    openOrbixaMedia(
                                      context,
                                      sourceId: thread.sourceId,
                                      boardId: thread.boardId,
                                      threadId: thread.threadId,
                                      attachmentId: opAttachment.attachmentId,
                                      attachments: list,
                                    ),
                                  );
                                },
                          onToggleBookmark: onToggleFav,
                          onShare: link == null
                              ? null
                              : () => sharePostLink(context, ref, link),
                          onHide: onHideThread,
                        ),
                      ),
                    );
                  }

                  final bottomPadding =
                      12.0 + MediaQuery.paddingOf(context).bottom;
                  final pillVisible =
                      _pendingChangeCount > 0 && _pendingPillLabel.isNotEmpty;
                  // Pill sits at top 10 and is about 48px tall. Leave a gap
                  // so the first thread title stays readable under it.
                  final pillClearance = pillVisible ? 72.0 : 0.0;
                  final starredBoards = ref.watch(starredBoardsProvider);
                  void switchStarredBoard(int delta) {
                    if (starredBoards.isEmpty) return;
                    final currentIdx = board == null
                        ? -1
                        : starredBoards.indexWhere(
                            (f) =>
                                '${f.sourceId}:${f.boardId}' == board.scopedId,
                          );
                    final nextIdx = currentIdx + delta;
                    if (nextIdx < -1 || nextIdx >= starredBoards.length) return;
                    if (nextIdx == -1) {
                      ref
                          .read(libraryServiceProvider)
                          .openBoard(null, keepThreadAndFilter: true);
                    } else {
                      ref
                          .read(libraryServiceProvider)
                          .openFavoriteBoard(
                            starredBoards[nextIdx],
                            keepThreadAndFilter: true,
                          );
                    }
                    widget.onBoardSelected?.call();
                  }

                  final feedStack = Stack(
                    children: [
                      AppleStatusBarScroll(
                        controller: _scrollController,
                        child: OrbixaRefreshIndicator(
                          // The new-threads pill floats over the top of the
                          // feed. Leave that band clear so the star can spin.
                          topInset: pillClearance,
                          onRefresh: () => _refreshCatalog(
                            showAllStarred: showAllStarred,
                            usePaged: usePaged,
                          ),
                          child: viewMode == CatalogViewMode.masonryGrid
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
                                        kCatalogGridPadding + pillClearance,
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
                                    top: pillClearance,
                                    bottom: bottomPadding,
                                  ),
                                  itemCount: filtered.length,
                                  separatorBuilder: (_, _) =>
                                      const Divider(height: 1, thickness: 1),
                                  itemBuilder: buildThreadItem,
                                ),
                        ),
                      ),
                      if (starredResult != null && !starredResult.isComplete)
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: LinearProgressIndicator(
                            minHeight: 2,
                            value:
                                1 -
                                starredResult.waitingBoards /
                                    starredResult.totalBoards,
                            semanticsLabel: 'Loading starred boards',
                          ),
                        ),
                      if (_pendingChangeCount > 0 &&
                          _pendingPillLabel.isNotEmpty)
                        Positioned(
                          top: 10,
                          left: 0,
                          right: 0,
                          child: Center(
                            child: RefreshPill(
                              key: const ValueKey('catalog_refresh_pill'),
                              icon: OrbixaIcons.arrowUp,
                              label: _pendingPillLabel,
                              onPressed: _applyPendingCatalog,
                            ),
                          ),
                        ),
                    ],
                  );
                  if (!widget.showBoardTabs ||
                      starredBoards.isEmpty ||
                      MediaQuery.sizeOf(context).width >= 600) {
                    return feedStack;
                  }
                  return GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragEnd: (details) {
                      final v = details.primaryVelocity ?? 0;
                      if (v < -350) {
                        switchStarredBoard(1);
                      } else if (v > 350) {
                        switchStarredBoard(-1);
                      }
                    },
                    child: feedStack,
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

/// What the saved copy of the feed was read for.
typedef _SavedCopyKey = ({String viewKey, ImageboardSource? source});
