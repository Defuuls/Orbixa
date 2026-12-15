import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../../app/providers.dart';
import '../../app/widgets/cache_status_banner.dart';
import '../../app/widgets/linkified_text.dart';
import '../../app/widgets/orbixa_status_view.dart';
import '../../core/errors/orbixa_error.dart';
import '../media/orbixa_cached_image.dart';

/// Catalog & paginated board browser with keyword content filtering.
class CatalogPane extends ConsumerStatefulWidget {
  const CatalogPane({super.key, this.onThreadSelected});

  final VoidCallback? onThreadSelected;

  @override
  ConsumerState<CatalogPane> createState() => _CatalogPaneState();
}

class _CatalogPaneState extends ConsumerState<CatalogPane> {
  final TextEditingController _filterCtrl = TextEditingController();

  @override
  void dispose() {
    _filterCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshCatalog({
    required bool showAllStarred,
    required bool usePaged,
  }) {
    if (showAllStarred) {
      return ref.refresh(starredCatalogProvider.future);
    } else if (usePaged) {
      return ref.refresh(boardPageProvider.future);
    } else {
      return ref.refresh(catalogProvider.future);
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
    if (showAllStarred) {
      ref.invalidate(starredCatalogProvider);
    } else if (usePaged) {
      ref.invalidate(boardPageProvider);
    } else {
      ref.invalidate(catalogProvider);
    }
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
    final pageNum = ref.watch(boardPageNumberProvider);
    final activeThread = ref.watch(selectedThreadSummaryProvider);
    final favorites = ref.watch(favoritesListProvider);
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

    final CacheNotice? catalogCacheNotice =
        (!showAllStarred && !usePaged && board != null)
        ? ref.watch(cacheNoticesProvider)[catalogCacheKey(
            board.sourceId,
            board.boardId,
          )]
        : null;

    final AsyncValue<List<Thread>> threadsAsync = showAllStarred
        ? starredAsync!.whenData((r) => r.threads)
        : (usePaged
              ? ref
                    .watch(boardPageProvider)
                    .whenData((p) => p?.threads ?? const [])
              : ref.watch(catalogProvider));

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _filterCtrl,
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
              const SizedBox(width: 6),
              IconButton(
                icon: Icon(
                  cardStyle == CatalogCardStyle.fullHeightMedia
                      ? Icons.view_agenda_rounded
                      : Icons.view_day_outlined,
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
                  icon: Icon(
                    usePaged
                        ? Icons.view_list_rounded
                        : Icons.grid_view_rounded,
                  ),
                  tooltip: usePaged ? 'Switch to Catalog' : 'Switch to Pages',
                  onPressed: () =>
                      ref.read(usePagedBoardViewProvider.notifier).state =
                          !usePaged,
                ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded),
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
          ),
        Expanded(
          child: threadsAsync.when(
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

              return LayoutBuilder(
                builder: (context, constraints) {
                  final isWideCompact =
                      constraints.maxWidth >= 620 &&
                      cardStyle == CatalogCardStyle.compact;
                  final constrainFullHeight =
                      constraints.maxWidth >= 640 &&
                      cardStyle == CatalogCardStyle.fullHeightMedia;

                  Widget buildThreadItem(BuildContext context, int index) {
                    final thread = filtered[index];
                    final selected = activeThread?.scopedId == thread.scopedId;
                    final opAttachment = thread.opPost.attachments.isNotEmpty
                        ? thread.opPost.attachments.first
                        : null;
                    final thumb = opAttachment?.thumbnailUrl;
                    final isFav = favoriteIds.contains(thread.scopedId);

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
                      if (constrainFullHeight) {
                        return Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 640),
                            child: SizedBox(
                              width: double.infinity,
                              child: card,
                            ),
                          ),
                        );
                      }
                      return card;
                    }

                    return Card(
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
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
                          borderRadius: BorderRadius.circular(14),
                          onTap: onSelect,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: LayoutBuilder(
                              builder: (context, cardConstraints) {
                                final isNarrowCard =
                                    cardConstraints.maxWidth < 380;
                                final favButton = IconButton(
                                  icon: Icon(
                                    isFav
                                        ? Icons.bookmark_rounded
                                        : Icons.bookmark_border_rounded,
                                    color: isFav
                                        ? Theme.of(context).colorScheme.primary
                                        : null,
                                  ),
                                  tooltip: isFav
                                      ? 'Remove from Favorites'
                                      : 'Save to Favorites',
                                  onPressed: onToggleFav,
                                );
                                final optionsButton = PopupMenuButton<String>(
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
                                            Icons.visibility_off_outlined,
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
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (thumb != null) ...[
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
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
                                                  fontWeight: FontWeight.w600,
                                                ),
                                          ),
                                          const SizedBox(height: 4),
                                          Flexible(
                                            fit: FlexFit.loose,
                                            child: LinkifiedText(
                                              thread.opPost.commentText,
                                              maxLines: 3,
                                              overflow: TextOverflow.ellipsis,
                                              highlightKeywords:
                                                  highlightedKeywords,
                                              style: Theme.of(
                                                context,
                                              ).textTheme.bodySmall,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Wrap(
                                            spacing: 6,
                                            runSpacing: 4,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            children: [
                                              Text(
                                                '${showAllStarred ? '/${thread.boardId}/ • ' : ''}R: ${thread.replyCount} • I: ${thread.imageCount}',
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .labelSmall
                                                    ?.copyWith(
                                                      color: Theme.of(
                                                        context,
                                                      ).colorScheme.primary,
                                                    ),
                                              ),
                                              ..._buildStatusBadges(
                                                context,
                                                thread,
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (isNarrowCard)
                                      Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [favButton, optionsButton],
                                      )
                                    else
                                      Row(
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
                    );
                  }

                  final bottomPadding =
                      12.0 + MediaQuery.paddingOf(context).bottom;
                  return RefreshIndicator(
                    onRefresh: () => _refreshCatalog(
                      showAllStarred: showAllStarred,
                      usePaged: usePaged,
                    ),
                    child: isWideCompact
                        ? GridView.builder(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: EdgeInsets.fromLTRB(
                              12,
                              0,
                              12,
                              bottomPadding,
                            ),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 2,
                                  mainAxisExtent: 148,
                                  crossAxisSpacing: 10,
                                  mainAxisSpacing: 10,
                                ),
                            itemCount: filtered.length,
                            itemBuilder: buildThreadItem,
                          )
                        : ListView.separated(
                            physics: const AlwaysScrollableScrollPhysics(),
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
      final image = OrbixaCachedImage(
        url: primaryUrl,
        fallbackUrl: thumbnailUrl,
        width: double.infinity,
        fit: BoxFit.fitWidth,
        errorWidget: Container(
          width: double.infinity,
          height: 180,
          color: Colors.black26,
          alignment: Alignment.center,
          child: const Icon(Icons.image_not_supported),
        ),
      );
      final sizedMedia = ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 460),
        child: hasDimensions
            ? AspectRatio(aspectRatio: width / height, child: image)
            : image,
      );
      mediaSection = isVideo
          ? Stack(
              alignment: Alignment.bottomRight,
              children: [
                sizedMedia,
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
                            style: TextStyle(color: Colors.white, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            )
          : sizedMedia;
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Card(
        elevation: selected ? 4 : 0,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).dividerColor,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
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
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '${showBoardBadge ? '/${thread.boardId}/ • ' : ''}R: ${thread.replyCount} • I: ${thread.imageCount}',
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                    ),
                              ),
                              ..._buildStatusBadges(context, thread),
                            ],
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
