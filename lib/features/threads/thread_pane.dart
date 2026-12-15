import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../../app/providers.dart';
import '../../app/widgets/cache_status_banner.dart';
import '../../app/widgets/linkified_text.dart';
import '../../app/widgets/orbixa_status_view.dart';
import '../../core/errors/orbixa_error.dart';
import '../media/media_viewer_screen.dart';
import '../media/orbixa_cached_image.dart';

/// Read-only thread reader with quote links, backlinks, inline media, archiving, and batch downloads.
class ThreadPane extends ConsumerStatefulWidget {
  const ThreadPane({super.key});

  @override
  ConsumerState<ThreadPane> createState() => _ThreadPaneState();
}

class _ThreadPaneState extends ConsumerState<ThreadPane> {
  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _postKeys = {};
  String? _lastThreadScopedId;
  String? _restoredThreadScopedId;
  final Set<String> _knownPostIds = {};
  int _newRepliesCount = 0;
  String? _firstNewPostId;
  bool _showMutedPosts = false;
  Thread? _overrideThread;
  String? _overrideBannerLabel;
  bool _isSearchingArchive = false;
  Timer? _autoRefreshTimer;

  @override
  void initState() {
    super.initState();
    _syncAutoRefreshTimer(ref.read(threadAutoRefreshProvider));
  }

  void _syncAutoRefreshTimer(bool enabled) {
    if (enabled) {
      _autoRefreshTimer ??= Timer.periodic(const Duration(seconds: 45), (_) {
        if (mounted) {
          ref.invalidate(activeThreadProvider);
        }
      });
    } else {
      _autoRefreshTimer?.cancel();
      _autoRefreshTimer = null;
    }
  }

  void _saveCurrentScrollOffset([String? scopedId]) {
    final targetId = scopedId ?? _lastThreadScopedId;
    if (targetId == null || !_scrollController.hasClients) return;
    ref
        .read(threadScrollPositionsProvider.notifier)
        .saveOffset(targetId, _scrollController.offset);
  }

  @override
  void dispose() {
    _saveCurrentScrollOffset();
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = null;
    _scrollController.dispose();
    super.dispose();
  }

  GlobalKey _keyForPost(Post post) {
    return _postKeys.putIfAbsent(post.scopedId, GlobalKey.new);
  }

  int _jumpEpoch = 0;

  bool _isPostMuted(Post post, List<String> muted) {
    if (muted.isEmpty) return false;
    final posterId = post.posterId?.toLowerCase() ?? '';
    final author = post.author.toLowerCase();
    final tripcode = post.tripcode?.toLowerCase() ?? '';
    final subject = post.subject?.toLowerCase() ?? '';
    final body = post.commentText.toLowerCase();
    for (final raw in muted) {
      final kw = raw.trim().toLowerCase();
      if (kw.isEmpty) continue;
      if (posterId == kw ||
          author.contains(kw) ||
          tripcode.contains(kw) ||
          subject.contains(kw) ||
          body.contains(kw)) {
        return true;
      }
    }
    return false;
  }

  Future<void> _jumpToPost(Thread thread, String postId) async {
    final epoch = ++_jumpEpoch;
    final muted = _showMutedPosts
        ? const <String>[]
        : ref.read(mutedKeywordsProvider);
    final posts = muted.isEmpty
        ? thread.posts
        : thread.posts.where((p) => !_isPostMuted(p, muted)).toList();
    final targetIndex = posts.indexWhere((p) => p.postId == postId);
    if (targetIndex < 0) return;

    final targetPost = posts[targetIndex];
    final key = _keyForPost(targetPost);
    if (key.currentContext != null) {
      await Scrollable.ensureVisible(
        key.currentContext!,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
      if (mounted && epoch == _jumpEpoch) {
        _saveCurrentScrollOffset(thread.scopedId);
      }
      return;
    }

    if (!_scrollController.hasClients || posts.isEmpty) return;
    final maxExtent = _scrollController.position.maxScrollExtent;
    final denominator = posts.length > 1 ? posts.length - 1 : 1;
    final fraction = (targetIndex / denominator).clamp(0.0, 1.0);
    final estimatedOffset = (maxExtent * fraction).clamp(0.0, maxExtent);
    _scrollController.jumpTo(estimatedOffset);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || epoch != _jumpEpoch) return;
    if (key.currentContext != null) {
      await Scrollable.ensureVisible(
        key.currentContext!,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    }
    if (mounted && epoch == _jumpEpoch) {
      _saveCurrentScrollOffset(thread.scopedId);
    }
  }

  Future<void> _openMediaViewer(
    BuildContext context,
    Thread thread,
    List<Attachment> allAttachments,
    int initialIndex,
  ) async {
    Attachment? lastViewed;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MediaViewerScreen(
          attachments: allAttachments,
          initialIndex: initialIndex < 0 ? 0 : initialIndex,
          onAttachmentChanged: (att) {
            lastViewed = att;
            if (mounted) {
              final currentThread =
                  ref.read(activeThreadProvider).value ?? thread;
              unawaited(_jumpToPost(currentThread, att.postId));
            }
          },
        ),
      ),
    );
    if (mounted && lastViewed != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          final currentThread = ref.read(activeThreadProvider).value ?? thread;
          unawaited(_jumpToPost(currentThread, lastViewed!.postId));
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final threadAsync = ref.watch(activeThreadProvider);
    final summary = ref.watch(selectedThreadSummaryProvider);
    final favorites = ref.watch(favoritesListProvider);
    final mutedKeywords = ref.watch(mutedKeywordsProvider);
    final highlightedKeywords = ref.watch(highlightedKeywordsProvider);
    final autoRefresh = ref.watch(threadAutoRefreshProvider);
    ref.listen<bool>(threadAutoRefreshProvider, (_, next) {
      _syncAutoRefreshTimer(next);
    });

    if (summary == null) {
      return const OrbixaStatusView(
        icon: Icons.forum_outlined,
        message: 'Select a thread from the catalog to read.',
      );
    }

    if (_lastThreadScopedId != summary.scopedId) {
      _saveCurrentScrollOffset(_lastThreadScopedId);
      _lastThreadScopedId = summary.scopedId;
      _restoredThreadScopedId = null;
      _postKeys.clear();
      _knownPostIds.clear();
      _newRepliesCount = 0;
      _firstNewPostId = null;
      _showMutedPosts = false;
      _overrideThread = null;
      _overrideBannerLabel = null;
      _isSearchingArchive = false;
    }

    Widget buildThreadBody(Thread thread, {CacheNotice? cacheNotice}) {
      if (_restoredThreadScopedId != thread.scopedId) {
        _restoredThreadScopedId = thread.scopedId;
        final savedOffset = ref
            .read(threadScrollPositionsProvider.notifier)
            .getOffset(thread.scopedId);
        if (savedOffset > 0) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !_scrollController.hasClients) return;
            final maxExtent = _scrollController.position.maxScrollExtent;
            final target = savedOffset.clamp(0.0, maxExtent);
            if (target > 0) {
              _scrollController.jumpTo(target);
            }
          });
        }
      }

      if (_knownPostIds.isEmpty) {
        _knownPostIds.addAll(thread.posts.map((p) => p.postId));
      } else {
        final addedPosts = thread.posts
            .where((p) => !_knownPostIds.contains(p.postId))
            .toList();
        if (addedPosts.isNotEmpty) {
          _knownPostIds.addAll(addedPosts.map((p) => p.postId));
          _firstNewPostId ??= addedPosts.first.postId;
          _newRepliesCount += addedPosts.length;
        }
      }

      final mutedPostCount = mutedKeywords.isEmpty
          ? 0
          : thread.posts.where((p) => _isPostMuted(p, mutedKeywords)).length;
      final visiblePosts = (_showMutedPosts || mutedKeywords.isEmpty)
          ? thread.posts
          : thread.posts.where((p) => !_isPostMuted(p, mutedKeywords)).toList();

      final allAttachments = visiblePosts.expand((p) => p.attachments).toList();
      final postById = {for (final p in thread.posts) p.postId: p};
      final backlinks = <String, List<String>>{};
      for (final p in thread.posts) {
        for (final target in p.replyToIds) {
          backlinks.putIfAbsent(target, () => <String>[]).add(p.postId);
        }
      }

      final isFavorited = favorites.any((f) => f.id == thread.scopedId);
      final colors = Theme.of(context).colorScheme;

      return Column(
        children: [
          if (_overrideBannerLabel != null)
            CacheStatusBanner(
              icon: Icons.history_toggle_off_rounded,
              message: _overrideBannerLabel!,
              actionLabel: 'Check Live',
              onAction: () {
                setState(() {
                  _overrideThread = null;
                  _overrideBannerLabel = null;
                });
                ref.invalidate(activeThreadProvider);
              },
            )
          else if (cacheNotice != null)
            CacheStatusBanner.fromNotice(
              notice: cacheNotice,
              resourceLabel: 'thread',
              onRetry: () => ref.invalidate(activeThreadProvider),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: Theme.of(context).dividerColor),
              ),
            ),
            child: LayoutBuilder(
              builder: (context, headerConstraints) {
                final titleRow = Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primary.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '/${thread.boardId}/ #${thread.threadId}',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            thread.displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            '${thread.posts.length} posts • ${allAttachments.length} media',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ],
                );

                final actions = <Widget>[
                  IconButton(
                    icon: const Icon(Icons.vertical_align_top_rounded),
                    tooltip: 'Jump to Top',
                    onPressed: () {
                      if (_scrollController.hasClients) {
                        _scrollController.animateTo(
                          0,
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOutCubic,
                        );
                      }
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.vertical_align_bottom_rounded),
                    tooltip: 'Jump to Bottom',
                    onPressed: () {
                      if (_scrollController.hasClients) {
                        _scrollController.animateTo(
                          _scrollController.position.maxScrollExtent,
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOutCubic,
                        );
                      }
                    },
                  ),
                  IconButton(
                    icon: Icon(
                      autoRefresh
                          ? Icons.sync_rounded
                          : Icons.sync_disabled_rounded,
                      color: autoRefresh ? colors.primary : null,
                    ),
                    tooltip: autoRefresh
                        ? 'Disable auto-refresh'
                        : 'Auto-refresh (45s)',
                    onPressed: () {
                      ref.read(threadAutoRefreshProvider.notifier).state =
                          !autoRefresh;
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded),
                    tooltip: 'Refresh Thread',
                    onPressed: () => ref.invalidate(activeThreadProvider),
                  ),
                  IconButton(
                    icon: Icon(
                      isFavorited
                          ? Icons.bookmark_rounded
                          : Icons.bookmark_add_outlined,
                      color: isFavorited ? colors.primary : null,
                    ),
                    tooltip: isFavorited
                        ? 'Remove from Favorites'
                        : 'Add to Favorites',
                    onPressed: () {
                      final db = ref.read(databaseProvider);
                      if (isFavorited) {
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
                                '/${thread.boardId}/ • ${thread.posts.length} posts',
                            createdAt: DateTime.now(),
                          ),
                        );
                      }
                      ref.read(favoritesListProvider.notifier).state = db
                          .getFavorites();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            isFavorited
                                ? 'Removed from Favorites'
                                : 'Saved to Favorites',
                          ),
                        ),
                      );
                    },
                  ),
                  if (ref.watch(archivesEnabledProvider))
                    PopupMenuButton<ArchivePreservationMode>(
                      icon: const Icon(Icons.archive_outlined),
                      tooltip: 'Preserve Thread',
                      onSelected: (mode) async {
                        final svc = ref.read(archiveServiceProvider);
                        await svc.preserveThread(thread, mode: mode);
                        ref.read(archiveSnapshotsProvider.notifier).state = svc
                            .getLocalSnapshots();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                mode ==
                                        ArchivePreservationMode
                                            .completeLocalArchive
                                    ? 'Complete local archive saved'
                                    : 'Thread snapshot saved locally',
                              ),
                            ),
                          );
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: ArchivePreservationMode.threadSnapshot,
                          child: Text('Save Thread Snapshot'),
                        ),
                        PopupMenuItem(
                          value: ArchivePreservationMode.completeLocalArchive,
                          child: Text('Save Complete Archive (+ Media)'),
                        ),
                      ],
                    ),
                  IconButton(
                    icon: const Icon(Icons.download_for_offline_outlined),
                    tooltip: 'Download All Media',
                    onPressed: allAttachments.isEmpty
                        ? null
                        : () {
                            final svc = ref.read(downloadServiceProvider);
                            final queued = svc.enqueueThreadBatch(thread);
                            ref.read(downloadsListProvider.notifier).state = svc
                                .getQueue();
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Queued ${queued.length} attachments',
                                ),
                              ),
                            );
                          },
                  ),
                ];
                if (headerConstraints.maxWidth >= 640) {
                  return Row(
                    children: [
                      Expanded(child: titleRow),
                      ...actions,
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    titleRow,
                    const SizedBox(height: 4),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(children: actions),
                    ),
                  ],
                );
              },
            ),
          ),
          if (mutedPostCount > 0)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
                border: Border(
                  bottom: BorderSide(color: Theme.of(context).dividerColor),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _showMutedPosts
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 16,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _showMutedPosts
                          ? 'Showing $mutedPostCount muted ${mutedPostCount == 1 ? 'post' : 'posts'}'
                          : '$mutedPostCount muted ${mutedPostCount == 1 ? 'post' : 'posts'} hidden',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() => _showMutedPosts = !_showMutedPosts);
                    },
                    child: Text(_showMutedPosts ? 'Hide' : 'Show'),
                  ),
                ],
              ),
            ),
          Expanded(
            child: visiblePosts.isEmpty && mutedPostCount > 0
                ? OrbixaStatusView(
                    icon: Icons.visibility_off_outlined,
                    message:
                        'All posts in this thread are hidden by your mute filters.',
                    actionLabel: 'Show Muted Posts',
                    onAction: () => setState(() => _showMutedPosts = true),
                  )
                : Stack(
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final constrainWidth = constraints.maxWidth >= 820;
                          return NotificationListener<ScrollEndNotification>(
                            onNotification: (_) {
                              _saveCurrentScrollOffset(thread.scopedId);
                              return false;
                            },
                            child: RefreshIndicator(
                              onRefresh: () =>
                                  ref.refresh(activeThreadProvider.future),
                              child: ListView.separated(
                                controller: _scrollController,
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: EdgeInsets.fromLTRB(
                                  12,
                                  12,
                                  12,
                                  12 +
                                      MediaQuery.paddingOf(context).bottom +
                                      (_newRepliesCount > 0 ? 64.0 : 0.0),
                                ),
                                itemCount: visiblePosts.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 8),
                                itemBuilder: (context, index) {
                                  final post = visiblePosts[index];
                                  final replies =
                                      backlinks[post.postId] ??
                                      const <String>[];

                                  final card = Card(
                                    key: _keyForPost(post),
                                    child: Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          if (post.subject != null &&
                                              post.subject!
                                                  .trim()
                                                  .isNotEmpty) ...[
                                            Text(
                                              post.subject!.trim(),
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleSmall
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                            ),
                                            const SizedBox(height: 4),
                                          ],
                                          Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Expanded(
                                                child: Wrap(
                                                  crossAxisAlignment:
                                                      WrapCrossAlignment.center,
                                                  spacing: 8,
                                                  runSpacing: 4,
                                                  children: [
                                                    Text(
                                                      post.author,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: colors.primary,
                                                      ),
                                                    ),
                                                    if (post.tripcode != null &&
                                                        post
                                                            .tripcode!
                                                            .isNotEmpty)
                                                      Text(
                                                        post.tripcode!,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: Theme.of(context)
                                                            .textTheme
                                                            .labelSmall
                                                            ?.copyWith(
                                                              color: colors
                                                                  .secondary,
                                                            ),
                                                      ),
                                                    if (post.posterId != null &&
                                                        post
                                                            .posterId!
                                                            .isNotEmpty)
                                                      Container(
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 6,
                                                              vertical: 1,
                                                            ),
                                                        decoration: BoxDecoration(
                                                          color: colors
                                                              .surfaceContainerHighest,
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                4,
                                                              ),
                                                          border: Border.all(
                                                            color: Theme.of(
                                                              context,
                                                            ).dividerColor,
                                                          ),
                                                        ),
                                                        child: Text(
                                                          'ID:${post.posterId}',
                                                          style:
                                                              Theme.of(context)
                                                                  .textTheme
                                                                  .labelSmall
                                                                  ?.copyWith(
                                                                    fontSize:
                                                                        12,
                                                                  ),
                                                        ),
                                                      ),
                                                    Text(
                                                      'No.${post.postId}',
                                                      style: Theme.of(
                                                        context,
                                                      ).textTheme.labelSmall,
                                                    ),
                                                    Text(
                                                      _formatTimestamp(
                                                        post.timestamp,
                                                      ),
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .labelSmall
                                                          ?.copyWith(
                                                            color: colors
                                                                .onSurfaceVariant,
                                                          ),
                                                    ),
                                                    if (post.isOp)
                                                      Container(
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 6,
                                                              vertical: 2,
                                                            ),
                                                        decoration: BoxDecoration(
                                                          color: colors.primary
                                                              .withValues(
                                                                alpha: 0.16,
                                                              ),
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                6,
                                                              ),
                                                        ),
                                                        child: Text(
                                                          'OP',
                                                          style: Theme.of(context)
                                                              .textTheme
                                                              .labelSmall
                                                              ?.copyWith(
                                                                color: colors
                                                                    .primary,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700,
                                                                fontSize: 12,
                                                              ),
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              ),
                                              PopupMenuButton<String>(
                                                icon: const Icon(
                                                  Icons.more_vert_rounded,
                                                  size: 18,
                                                ),
                                                tooltip: 'Post options',
                                                constraints:
                                                    const BoxConstraints(
                                                      minWidth: 48,
                                                      minHeight: 48,
                                                    ),
                                                onSelected: (value) {
                                                  if (value == 'mute_id') {
                                                    final posterId =
                                                        post.posterId;
                                                    if (posterId != null &&
                                                        posterId.isNotEmpty) {
                                                      final current = ref.read(
                                                        mutedKeywordsProvider,
                                                      );
                                                      if (!current.contains(
                                                        posterId,
                                                      )) {
                                                        ref
                                                            .read(
                                                              mutedKeywordsProvider
                                                                  .notifier,
                                                            )
                                                            .state = [
                                                          ...current,
                                                          posterId,
                                                        ];
                                                      }
                                                      ScaffoldMessenger.of(
                                                        context,
                                                      ).showSnackBar(
                                                        SnackBar(
                                                          content: Text(
                                                            'Muted poster ID: $posterId',
                                                          ),
                                                        ),
                                                      );
                                                    }
                                                  } else if (value ==
                                                      'mute_keyword') {
                                                    _showMuteKeywordDialog(
                                                      context,
                                                    );
                                                  }
                                                },
                                                itemBuilder: (_) => [
                                                  if (post.posterId != null &&
                                                      post.posterId!.isNotEmpty)
                                                    PopupMenuItem<String>(
                                                      value: 'mute_id',
                                                      child: Text(
                                                        'Mute Poster ID (${post.posterId})',
                                                      ),
                                                    ),
                                                  const PopupMenuItem<String>(
                                                    value: 'mute_keyword',
                                                    child: Text(
                                                      'Mute Keyword from Post...',
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                          if (post.replyToIds.isNotEmpty) ...[
                                            const SizedBox(height: 6),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 4,
                                              children: post.replyToIds.map((
                                                targetId,
                                              ) {
                                                final target =
                                                    postById[targetId];
                                                return _QuotePill(
                                                  label: '>>$targetId',
                                                  onTap: target == null
                                                      ? null
                                                      : () => _showPostPreview(
                                                          context,
                                                          thread,
                                                          target,
                                                          allAttachments,
                                                        ),
                                                );
                                              }).toList(),
                                            ),
                                          ],
                                          if (post.attachments.isNotEmpty) ...[
                                            const SizedBox(height: 8),
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 8,
                                              children: post.attachments.map((
                                                att,
                                              ) {
                                                final globalIdx = allAttachments
                                                    .indexWhere(
                                                      (a) =>
                                                          a.attachmentId ==
                                                              att.attachmentId &&
                                                          a.postId ==
                                                              att.postId,
                                                    );
                                                return _PostAttachmentTile(
                                                  attachment: att,
                                                  onTap: () => unawaited(
                                                    _openMediaViewer(
                                                      context,
                                                      thread,
                                                      allAttachments,
                                                      globalIdx,
                                                    ),
                                                  ),
                                                );
                                              }).toList(),
                                            ),
                                          ],
                                          if (post.commentText.isNotEmpty) ...[
                                            const SizedBox(height: 8),
                                            SelectableText.rich(
                                              _buildCommentSpan(
                                                context,
                                                post.commentText,
                                                postById,
                                                (target) => _jumpToPost(
                                                  thread,
                                                  target.postId,
                                                ),
                                                highlightKeywords:
                                                    highlightedKeywords,
                                              ),
                                            ),
                                          ],
                                          if (replies.isNotEmpty) ...[
                                            const SizedBox(height: 8),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 4,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                Text(
                                                  'Replies:',
                                                  style: Theme.of(
                                                    context,
                                                  ).textTheme.labelSmall,
                                                ),
                                                ...replies.map((rid) {
                                                  final target = postById[rid];
                                                  return _QuotePill(
                                                    label: '>>$rid',
                                                    onTap: target == null
                                                        ? null
                                                        : () =>
                                                              _showPostPreview(
                                                                context,
                                                                thread,
                                                                target,
                                                                allAttachments,
                                                              ),
                                                  );
                                                }),
                                              ],
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  );
                                  if (constrainWidth) {
                                    return Center(
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 820,
                                        ),
                                        child: SizedBox(
                                          width: double.infinity,
                                          child: card,
                                        ),
                                      ),
                                    );
                                  }
                                  return card;
                                },
                              ),
                            ),
                          );
                        },
                      ),
                      if (_newRepliesCount > 0 && _firstNewPostId != null)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 16 + MediaQuery.paddingOf(context).bottom,
                          child: Center(
                            child: FilledButton.icon(
                              icon: const Icon(
                                Icons.arrow_downward_rounded,
                                size: 18,
                              ),
                              label: Text('$_newRepliesCount new replies'),
                              onPressed: () {
                                final targetId = _firstNewPostId!;
                                setState(() {
                                  _newRepliesCount = 0;
                                  _firstNewPostId = null;
                                });
                                _jumpToPost(thread, targetId);
                              },
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      );
    }

    if (_overrideThread != null) {
      return buildThreadBody(_overrideThread!);
    }

    return threadAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) {
        final userError = describeOrbixaError(err, resource: 'thread');
        if (userError.kind == OrbixaErrorKind.notFound) {
          return _buildPrunedThreadView(context, summary, userError);
        }
        return OrbixaStatusView(
          icon: userError.kind == OrbixaErrorKind.rateLimited
              ? Icons.hourglass_top_rounded
              : Icons.cloud_off_rounded,
          title: userError.title,
          message: userError.message,
          actionLabel: userError.canRetry ? 'Retry' : null,
          onAction: userError.canRetry
              ? () => ref.invalidate(activeThreadProvider)
              : null,
        );
      },
      data: (thread) {
        if (thread == null) {
          return OrbixaStatusView(
            icon: Icons.search_off_rounded,
            message: 'Thread not found.',
            actionLabel: 'Retry',
            onAction: () => ref.invalidate(activeThreadProvider),
          );
        }
        final notice = ref.watch(
          cacheNoticesProvider,
        )[threadCacheKey(thread.sourceId, thread.boardId, thread.threadId)];
        return buildThreadBody(thread, cacheNotice: notice);
      },
    );
  }

  Thread _threadFromSnapshot(ArchiveSnapshot snap) {
    final op = snap.posts.isNotEmpty
        ? snap.posts.firstWhere((p) => p.isOp, orElse: () => snap.posts.first)
        : Post(
            sourceId: snap.sourceId,
            boardId: snap.boardId,
            threadId: snap.threadId,
            postId: snap.threadId,
            timestamp: snap.capturedAt,
            subject: snap.title,
            isOp: true,
          );
    return Thread(
      sourceId: snap.sourceId,
      boardId: snap.boardId,
      threadId: snap.threadId,
      opPost: op,
      subject: snap.title,
      replyCount: snap.posts.length > 1 ? snap.posts.length - 1 : 0,
      imageCount: snap.attachmentCount,
      isArchived: true,
      lastModified: snap.capturedAt,
      posts: snap.posts,
    );
  }

  Widget _buildPrunedThreadView(
    BuildContext context,
    Thread summary,
    OrbixaUserError userError,
  ) {
    final snapshots = ref.watch(archiveSnapshotsProvider);
    final matchingSnapshots = snapshots
        .where(
          (s) =>
              s.sourceId == summary.sourceId &&
              s.boardId == summary.boardId &&
              s.threadId == summary.threadId,
        )
        .toList();
    final savedSnapshot = matchingSnapshots.isNotEmpty
        ? matchingSnapshots.first
        : null;
    final cachedThread = ref
        .read(databaseProvider)
        .getCachedThread(summary.sourceId, summary.boardId, summary.threadId);
    final sources = ref.watch(sourcesProvider);
    final matchingSource = sources.where((s) => s.id == summary.sourceId);
    final supportsArchiveLookup =
        summary.sourceId == 'fourchan' ||
        (matchingSource.isNotEmpty && matchingSource.first.supportsArchives);

    final actions = <Widget>[
      if (savedSnapshot != null)
        FilledButton.tonalIcon(
          icon: const Icon(Icons.inventory_2_outlined, size: 18),
          label: const Text('Open Saved Snapshot'),
          onPressed: () {
            setState(() {
              _overrideThread = _threadFromSnapshot(savedSnapshot);
              _overrideBannerLabel =
                  'Viewing saved snapshot (${_formatTimestamp(savedSnapshot.capturedAt)}).';
            });
          },
        ),
      if (cachedThread != null)
        FilledButton.tonalIcon(
          icon: const Icon(Icons.offline_pin_outlined, size: 18),
          label: const Text('Open Cached Copy'),
          onPressed: () {
            setState(() {
              _overrideThread = cachedThread;
              _overrideBannerLabel =
                  'Viewing cached copy — thread is no longer live on the board.';
            });
          },
        ),
      if (supportsArchiveLookup)
        OutlinedButton.icon(
          icon: _isSearchingArchive
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.manage_search_rounded, size: 18),
          label: Text(
            _isSearchingArchive ? 'Searching Archive...' : 'Search Archive',
          ),
          onPressed: _isSearchingArchive
              ? null
              : () => _lookupPrunedThreadInArchive(summary),
        ),
    ];

    return OrbixaStatusView(
      icon: Icons.history_toggle_off_rounded,
      title: userError.title,
      message: actions.isEmpty
          ? '${userError.message} No local cache or saved snapshot is available.'
          : userError.message,
      extraActions: actions,
    );
  }

  Future<void> _lookupPrunedThreadInArchive(Thread summary) async {
    setState(() => _isSearchingArchive = true);
    try {
      final svc = ref.read(archiveServiceProvider);
      final snap = await svc.lookupExternalThread(
        archive: const Archive(
          id: 'ext_desuarchive',
          name: 'desuarchive.org',
          baseUrl: 'https://desuarchive.org',
        ),
        pluginId: 'builtin.foolfuuka',
        sourceId: summary.sourceId,
        boardId: summary.boardId,
        threadId: summary.threadId,
      );
      if (!mounted) return;
      if (snap != null) {
        ref.read(archiveSnapshotsProvider.notifier).state = svc
            .getLocalSnapshots();
        setState(() {
          _overrideThread = _threadFromSnapshot(snap);
          _overrideBannerLabel =
              'Recovered from external archive (${snap.postCount} posts).';
        });
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Thread was not found in the external archive.'),
          ),
        );
      }
    } catch (e, st) {
      logOrbixaError('ThreadPane.lookupArchive', e, st);
      if (mounted) {
        final err = describeOrbixaError(e, resource: 'archive');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Archive lookup failed: ${err.message}')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSearchingArchive = false);
      }
    }
  }

  TextSpan _buildCommentSpan(
    BuildContext context,
    String text,
    Map<String, Post> postById,
    void Function(Post target) onQuoteTap, {
    List<String> highlightKeywords = const <String>[],
  }) {
    final baseStyle = Theme.of(context).textTheme.bodyMedium;
    final quoteColor = Theme.of(context).colorScheme.primary;
    const greentextStyle = TextStyle(color: Color(0xFF8FD175));
    final quoteRegex = RegExp(r'>>(\d+)');

    final lines = text.split('\n');
    final spans = <InlineSpan>[];

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final trimmed = line.trimLeft();
      final isGreentext = trimmed.startsWith('>') && !trimmed.startsWith('>>');
      final lineStyle = isGreentext ? greentextStyle : null;

      var cursor = 0;
      for (final match in quoteRegex.allMatches(line)) {
        if (match.start > cursor) {
          spans.addAll(
            buildLinkifiedSpans(
              line.substring(cursor, match.start),
              baseStyle: lineStyle,
              linkColor: quoteColor,
              highlightKeywords: highlightKeywords,
              onLinkTap: (url) => unawaited(openOrbixaHyperlink(context, url)),
            ),
          );
        }
        final targetId = match.group(1)!;
        final target = postById[targetId];
        spans.add(
          TextSpan(
            text: match.group(0),
            style: TextStyle(
              color: quoteColor,
              fontWeight: FontWeight.w500,
              decoration: target != null ? TextDecoration.underline : null,
            ),
            recognizer: target != null
                ? (TapGestureRecognizer()..onTap = () => onQuoteTap(target))
                : null,
          ),
        );
        cursor = match.end;
      }

      if (cursor < line.length) {
        spans.addAll(
          buildLinkifiedSpans(
            line.substring(cursor),
            baseStyle: lineStyle,
            linkColor: quoteColor,
            highlightKeywords: highlightKeywords,
            onLinkTap: (url) => unawaited(openOrbixaHyperlink(context, url)),
          ),
        );
      }
      if (i < lines.length - 1) {
        spans.add(const TextSpan(text: '\n'));
      }
    }

    return TextSpan(style: baseStyle, children: spans);
  }

  void _showPostPreview(
    BuildContext context,
    Thread thread,
    Post post,
    List<Attachment> allAttachments,
  ) {
    final colors = Theme.of(context).colorScheme;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${post.author} • No.${post.postId}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              _formatTimestamp(post.timestamp),
              style: Theme.of(
                ctx,
              ).textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (post.attachments.isNotEmpty) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: post.attachments.map((att) {
                      final globalIdx = allAttachments.indexWhere(
                        (a) =>
                            a.attachmentId == att.attachmentId &&
                            a.postId == att.postId,
                      );
                      return _PostAttachmentTile(
                        attachment: att,
                        size: 88,
                        onTap: () {
                          Navigator.pop(ctx);
                          unawaited(
                            _openMediaViewer(
                              context,
                              thread,
                              allAttachments,
                              globalIdx,
                            ),
                          );
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                ],
                if (post.commentText.isNotEmpty)
                  LinkifiedText(
                    post.commentText,
                    selectable: true,
                    highlightKeywords: ref.read(highlightedKeywordsProvider),
                  )
                else
                  Text(
                    '(No comment text)',
                    style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _jumpToPost(thread, post.postId);
            },
            child: const Text('Jump to post'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _showMuteKeywordDialog(BuildContext context) async {
    final controller = TextEditingController();
    try {
      final keyword = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Mute Keyword'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Keyword',
              hintText: 'Enter keyword to mute',
            ),
            onSubmitted: (value) => Navigator.pop(ctx, value.trim()),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text.trim()),
              child: const Text('Mute'),
            ),
          ],
        ),
      );
      if (keyword == null || keyword.isEmpty) return;

      final current = ref.read(mutedKeywordsProvider);
      if (!current.contains(keyword)) {
        ref.read(mutedKeywordsProvider.notifier).state = [...current, keyword];
      }
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Muted keyword: $keyword')));
      }
    } finally {
      controller.dispose();
    }
  }
}

class _QuotePill extends StatelessWidget {
  const _QuotePill({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Center(
            widthFactor: 1,
            child: Material(
              color: enabled
                  ? colors.primary.withValues(alpha: 0.14)
                  : colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: enabled ? colors.primary : colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PostAttachmentTile extends StatelessWidget {
  const _PostAttachmentTile({
    required this.attachment,
    required this.onTap,
    this.size = 110,
  });

  final Attachment attachment;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final isVideo = attachment.mediaKind == MediaKind.video;
    final sizeLabel = _formatBytes(attachment.fileSizeBytes);
    final metaText = sizeLabel.isNotEmpty
        ? '${attachment.fullFilename} ($sizeLabel)'
        : attachment.fullFilename;

    return SizedBox(
      width: size,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: true,
            label:
                'Open ${isVideo ? 'video' : 'image'} ${attachment.fullFilename}',
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      OrbixaCachedImage(
                        url: attachment.thumbnailUrl ?? attachment.mediaUrl,
                        fallbackUrl: attachment.mediaKind == MediaKind.video
                            ? null
                            : attachment.mediaUrl,
                        width: size,
                        height: size,
                        fit: BoxFit.cover,
                        errorWidget: Container(
                          width: size,
                          height: size,
                          color: Colors.black26,
                          child: const Icon(Icons.broken_image),
                        ),
                      ),
                      if (isVideo)
                        Padding(
                          padding: const EdgeInsets.all(4),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.68),
                              borderRadius: BorderRadius.circular(10),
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
                                    size: 12,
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
              ),
            ),
          ),
          if (metaText.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              metaText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

String _formatTimestamp(DateTime dt) {
  final local = dt.toLocal();
  final y = local.year.toString().padLeft(4, '0');
  final m = local.month.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '$y-$m-$d $hh:$mm';
}

String _formatBytes(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
