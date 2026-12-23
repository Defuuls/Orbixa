import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_database/imageboard_database.dart';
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
import '../media/media_route.dart';
import '../media/orbixa_cached_image.dart';
import 'thread_minimap_rail.dart';
import 'thread_refresh.dart';

/// Next offset to try while revealing post [targetIndex].
///
/// A custom list only builds the posts near the current offset, so a single
/// fraction of the scroll range misses posts of uneven height. Each step walks
/// about one viewport toward the nearest built post until the target exists.
double nextPostRevealOffset({
  required double pixels,
  required double minExtent,
  required double maxExtent,
  required double viewport,
  required int targetIndex,
  required int itemCount,
  required int? nearestBuiltIndex,
}) {
  final span = (maxExtent - minExtent).clamp(0.0, double.infinity);
  if (nearestBuiltIndex == null) {
    final denom = itemCount > 1 ? itemCount - 1 : 1;
    final fraction = (targetIndex / denom).clamp(0.0, 1.0);
    return minExtent + span * fraction;
  }
  if (nearestBuiltIndex == targetIndex) return pixels;
  final step = viewport > 1 ? viewport * 0.8 : 48.0;
  final direction = targetIndex > nearestBuiltIndex ? 1.0 : -1.0;
  return (pixels + direction * step).clamp(minExtent, maxExtent);
}

/// Read-only thread reader with quote links, backlinks, inline media, archiving, and batch downloads.
class ThreadPane extends ConsumerStatefulWidget {
  const ThreadPane({super.key, this.onBrowseSubscribedBoard});

  /// Called after a subscribed-board chip selects a board and leaves this thread.
  final VoidCallback? onBrowseSubscribedBoard;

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
  String? _lastVisitPostId;
  Thread? _heldThread;
  Thread? _pendingLiveThread;
  bool _holdUntilApply = false;
  bool _refreshInFlight = false;
  bool _showMutedPosts = false;
  bool _mediaOnlyFilter = false;
  String? _isolatedRootPostId;
  int _focusedPostIndex = -1;
  Thread? _overrideThread;
  String? _overrideBannerLabel;
  bool _isSearchingArchive = false;
  Timer? _autoRefreshTimer;
  final Set<String> _autoArchivedThreadIds = <String>{};
  final Set<String> _failedThumbKeys = <String>{};
  int _thumbRetryGeneration = 0;

  @override
  void initState() {
    super.initState();
    _syncAutoRefreshTimer(ref.read(threadAutoRefreshProvider));
  }

  void _syncAutoRefreshTimer(bool enabled) {
    if (enabled) {
      _autoRefreshTimer ??= Timer.periodic(const Duration(seconds: 45), (_) {
        if (mounted) {
          unawaited(_refreshActiveThread());
        }
      });
    } else {
      _autoRefreshTimer?.cancel();
      _autoRefreshTimer = null;
    }
  }

  String _thumbFailureKey(Attachment att) =>
      '${att.postId}:${att.attachmentId}';

  void _reportThumbFailure(String key, bool failed) {
    final changed = failed
        ? _failedThumbKeys.add(key)
        : _failedThumbKeys.remove(key);
    if (changed && mounted) {
      setState(() {});
    }
  }

  void _retryAllFailedThumbs() {
    if (!mounted) return;
    setState(() {
      _failedThumbKeys.clear();
      _thumbRetryGeneration++;
    });
  }

  bool _providerBusy(AsyncValue<dynamic> value) =>
      value.isLoading || value.isRefreshing || value.isReloading;

  String? _historyLastReadPostId(String scopedId) {
    return lastReadPostIdFromHistory(
      ref.read(databaseProvider).getHistory(limit: 500),
      scopedId,
    );
  }

  void _resetHoldForThread(String scopedId) {
    _heldThread = null;
    _pendingLiveThread = null;
    _holdUntilApply = false;
    _refreshInFlight = false;
    _lastVisitPostId = _historyLastReadPostId(scopedId);
  }

  void _armThreadRefreshHold() {
    if (_heldThread != null) {
      _holdUntilApply = true;
    }
    _refreshInFlight = true;
  }

  void _applyPendingReplies() {
    final pending = _pendingLiveThread;
    if (pending == null) {
      setState(() {
        _newRepliesCount = 0;
      });
      return;
    }
    setState(() {
      _heldThread = pending;
      _pendingLiveThread = null;
      _holdUntilApply = false;
      _refreshInFlight = false;
      _newRepliesCount = 0;
      _knownPostIds
        ..clear()
        ..addAll(pending.posts.map((post) => post.postId));
    });
  }

  Future<void> _refreshActiveThread() async {
    _armThreadRefreshHold();
    try {
      final pending = ref.refresh(activeThreadProvider.future);
      await pending;
    } catch (_) {
      // Settled errors, including a pruned 404, replace the held thread.
    } finally {
      if (mounted) {
        setState(() {
          _refreshInFlight = false;
        });
      }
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

  bool _matchesFilterRule(Post post, FilterRuleRecord rule, OrbixaDatabase db) {
    if (!rule.enabled) return false;
    final pattern = rule.pattern.trim();
    if (pattern.isEmpty) return false;
    switch (rule.kind) {
      case 'regex':
        try {
          final re = RegExp(pattern, caseSensitive: false);
          return re.hasMatch(post.commentText) ||
              (post.subject != null && re.hasMatch(post.subject!));
        } catch (_) {
          return false;
        }
      case 'filename':
        final lower = pattern.toLowerCase();
        return post.attachments.any(
          (a) => a.fullFilename.toLowerCase().contains(lower),
        );
      case 'phash':
        final target = pattern.toLowerCase();
        for (final att in post.attachments) {
          final hash = db.getMediaPerceptualHash(
            attachmentId: att.attachmentId,
            sourceId: att.sourceId,
          );
          if (hash != null &&
              OrbixaDatabase.hammingDistanceHex64(hash.toLowerCase(), target) <=
                  6) {
            return true;
          }
        }
        return false;
      default:
        final lower = pattern.toLowerCase();
        return post.commentText.toLowerCase().contains(lower) ||
            (post.subject?.toLowerCase().contains(lower) ?? false);
    }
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
    final jumpContext = key.currentContext;
    if (jumpContext != null && jumpContext.mounted) {
      try {
        await Scrollable.ensureVisible(
          jumpContext,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          alignment: 0.12,
        );
      } catch (_) {
        return;
      }
      if (mounted && epoch == _jumpEpoch) {
        _saveCurrentScrollOffset(thread.scopedId);
      }
      return;
    }

    if (!_scrollController.hasClients || posts.isEmpty) return;
    final attempts = posts.length.clamp(4, 24);
    for (var attempt = 0; attempt < attempts; attempt++) {
      if (!mounted || epoch != _jumpEpoch || !_scrollController.hasClients) {
        return;
      }
      final currentContext = key.currentContext;
      if (currentContext != null && currentContext.mounted) {
        try {
          await Scrollable.ensureVisible(
            currentContext,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: 0.12,
          );
        } catch (_) {
          return;
        }
        if (mounted && epoch == _jumpEpoch) {
          _saveCurrentScrollOffset(thread.scopedId);
        }
        return;
      }

      final position = _scrollController.position;
      int? nearestBuilt;
      var nearestDistance = 1 << 30;
      for (var i = 0; i < posts.length; i++) {
        final built = _keyForPost(posts[i]).currentContext;
        if (built == null) continue;
        final distance = (i - targetIndex).abs();
        if (distance < nearestDistance) {
          nearestDistance = distance;
          nearestBuilt = i;
        }
      }
      final next = nextPostRevealOffset(
        pixels: position.pixels,
        minExtent: position.minScrollExtent,
        maxExtent: position.maxScrollExtent,
        viewport: position.viewportDimension,
        targetIndex: targetIndex,
        itemCount: posts.length,
        nearestBuiltIndex: attempt == 0 ? null : nearestBuilt,
      );
      if ((next - position.pixels).abs() < 1) return;
      position.jumpTo(next);
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  Future<void> _openMediaViewer(
    BuildContext context,
    Thread thread,
    List<Attachment> allAttachments,
    int initialIndex,
  ) async {
    Attachment? lastViewed;
    final index = initialIndex < 0 ? 0 : initialIndex;
    final attachmentId = allAttachments.isEmpty
        ? '0'
        : allAttachments[index.clamp(0, allAttachments.length - 1)]
              .attachmentId;
    await openOrbixaMedia(
      context,
      sourceId: thread.sourceId,
      boardId: thread.boardId,
      threadId: thread.threadId,
      attachmentId: attachmentId,
      attachments: allAttachments,
      initialIndex: index,
      onAttachmentChanged: (att) {
        lastViewed = att;
        if (mounted) {
          final currentThread = ref.read(activeThreadProvider).value ?? thread;
          unawaited(_jumpToPost(currentThread, att.postId));
        }
      },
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

  void _browseSubscribedBoard(Favorite? favorite) {
    if (favorite == null) {
      ref.read(selectedBoardProvider.notifier).state = null;
    } else {
      final loaded = ref.read(boardsProvider).asData?.value ?? const <Board>[];
      final match = loaded.where(
        (board) =>
            board.sourceId == favorite.sourceId &&
            board.boardId == favorite.boardId,
      );
      ref.read(selectedBoardProvider.notifier).state = match.isNotEmpty
          ? match.first
          : Board(
              sourceId: favorite.sourceId,
              boardId: favorite.boardId,
              title: favorite.title,
            );
      ref.read(boardPageNumberProvider.notifier).state = 1;
    }
    ref.read(catalogFilterProvider.notifier).state = '';
    ref.read(selectedThreadSummaryProvider.notifier).state = null;
    widget.onBrowseSubscribedBoard?.call();
  }

  Widget _withSubscribedBoards(Widget child) {
    final starred = ref.watch(starredBoardsProvider);
    if (starred.isEmpty) return child;
    final board = ref.watch(selectedBoardProvider);
    return Column(
      children: [
        Material(
          color: Theme.of(context).colorScheme.surface,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ChoiceChip(
                    label: Text('All Starred (${starred.length})'),
                    selected: board == null,
                    tooltip: 'Browse all subscribed boards',
                    onSelected: (_) => _browseSubscribedBoard(null),
                  ),
                  for (final favorite in starred) ...[
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: Text('/${favorite.boardId}/'),
                      selected:
                          board?.scopedId ==
                          '${favorite.sourceId}:${favorite.boardId}',
                      tooltip: 'Browse /${favorite.boardId}/',
                      onSelected: (_) => _browseSubscribedBoard(favorite),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final threadAsync = ref.watch(activeThreadProvider);
    final summary = ref.watch(selectedThreadSummaryProvider);
    final cachedThread = summary == null
        ? null
        : ref
              .read(boardThreadServiceProvider)
              .peekThread(summary.sourceId, summary.boardId, summary.threadId)
              ?.data;
    final paintedThreadAsync = paintCachedWhileLoading(
      threadAsync,
      cachedThread,
    );
    final favorites = ref.watch(favoritesListProvider);
    final mutedKeywords = ref.watch(mutedKeywordsProvider);
    final highlightedKeywords = ref.watch(highlightedKeywordsProvider);
    final autoRefresh = ref.watch(threadAutoRefreshProvider);
    ref.listen<bool>(threadAutoRefreshProvider, (_, next) {
      _syncAutoRefreshTimer(next);
    });

    if (summary == null) {
      return _withSubscribedBoards(
        const OrbixaStatusView(
          icon: Icons.forum_outlined,
          message: 'Select a thread from the catalog to read.',
        ),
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
      _resetHoldForThread(summary.scopedId);
      _showMutedPosts = false;
      _mediaOnlyFilter = false;
      _isolatedRootPostId = null;
      _focusedPostIndex = -1;
      _overrideThread = null;
      _overrideBannerLabel = null;
      _isSearchingArchive = false;
      _failedThumbKeys.clear();
      _thumbRetryGeneration = 0;
    }

    final threadNotice = ref.watch(
      cacheNoticesProvider,
    )[threadCacheKey(summary.sourceId, summary.boardId, summary.threadId)];
    final cacheRevalidating = threadNotice?.isRevalidating ?? false;
    if (_providerBusy(threadAsync) && _heldThread != null) {
      _holdUntilApply = true;
      _refreshInFlight = true;
    } else if (_refreshInFlight && !_providerBusy(threadAsync)) {
      _refreshInFlight = false;
    }

    final liveThread = threadAsync.asData?.value;
    final fetchSettled =
        !_providerBusy(threadAsync) &&
        (threadAsync.hasValue || threadAsync.hasError) &&
        !cacheRevalidating;
    if (threadAsync.hasError) {
      _holdUntilApply = false;
      _pendingLiveThread = null;
      _newRepliesCount = 0;
    } else if (!_refreshInFlight &&
        fetchSettled &&
        liveThread != null &&
        _holdUntilApply &&
        _heldThread != null) {
      final diff = diffThreadRefresh(_heldThread!, liveThread);
      if (diff.shouldHold) {
        _pendingLiveThread = liveThread;
        _newRepliesCount = diff.newReplyCount;
        _firstNewPostId ??= diff.newPosts.first.postId;
      } else {
        _holdUntilApply = false;
        _pendingLiveThread = null;
        _newRepliesCount = 0;
        _heldThread = liveThread;
      }
    } else if (!_holdUntilApply && fetchSettled && liveThread != null) {
      _heldThread = liveThread;
    }

    final AsyncValue<Thread?> viewThreadAsync =
        (_holdUntilApply && _heldThread != null && !threadAsync.hasError)
        ? AsyncData<Thread?>(_heldThread)
        : paintedThreadAsync;

    Set<String> collectReplyChainIds(
      String rootPostId,
      Map<String, List<String>> backlinks,
    ) {
      final visited = <String>{rootPostId};
      final queue = <String>[rootPostId];
      while (queue.isNotEmpty) {
        final current = queue.removeAt(0);
        for (final replyId in backlinks[current] ?? const <String>[]) {
          if (visited.add(replyId)) {
            queue.add(replyId);
          }
        }
      }
      return visited;
    }

    bool isTextInputFocused() {
      final focusContext = FocusManager.instance.primaryFocus?.context;
      if (focusContext == null) return false;
      final editable = focusContext.widget is EditableText
          ? focusContext.widget as EditableText
          : focusContext.findAncestorWidgetOfExactType<EditableText>();
      return editable != null && !editable.readOnly;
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

      final postById = {for (final p in thread.posts) p.postId: p};
      final backlinks = <String, List<String>>{};
      for (final p in thread.posts) {
        for (final target in p.replyToIds) {
          backlinks.putIfAbsent(target, () => <String>[]).add(p.postId);
        }
      }

      final filterRules = ref.watch(filterRulesProvider);
      final dimDuplicates = ref.watch(dimDuplicatesInThreadProvider);
      final db = ref.read(databaseProvider);

      final hiddenPostIds = <String>{};
      final dimmedPostIds = <String>{};
      var hasRuleHidden = false;
      for (final p in thread.posts) {
        if (_isPostMuted(p, mutedKeywords)) {
          hiddenPostIds.add(p.postId);
          continue;
        }
        for (final rule in filterRules) {
          if (_matchesFilterRule(p, rule, db)) {
            if (rule.dimOnly) {
              dimmedPostIds.add(p.postId);
            } else {
              hiddenPostIds.add(p.postId);
              hasRuleHidden = true;
              break;
            }
          }
        }
      }

      final seenHashesInThread = <String>{};
      final duplicateAttachmentIds = <String>{};
      if (dimDuplicates) {
        for (final p in thread.posts) {
          for (final att in p.attachments) {
            final phash = db.getMediaPerceptualHash(
              attachmentId: att.attachmentId,
              sourceId: att.sourceId,
            );
            if (phash != null && phash.isNotEmpty) {
              final isDup = seenHashesInThread.any(
                (h) => OrbixaDatabase.hammingDistanceHex64(h, phash) <= 6,
              );
              if (isDup) {
                duplicateAttachmentIds.add('${p.postId}:${att.attachmentId}');
              } else {
                seenHashesInThread.add(phash);
              }
            }
          }
        }
      }

      final mutedPostCount = hiddenPostIds.length;
      var visiblePosts = (_showMutedPosts || hiddenPostIds.isEmpty)
          ? thread.posts
          : thread.posts
                .where((p) => !hiddenPostIds.contains(p.postId))
                .toList();

      if (_isolatedRootPostId != null) {
        final chainIds = collectReplyChainIds(_isolatedRootPostId!, backlinks);
        visiblePosts = visiblePosts
            .where((p) => chainIds.contains(p.postId))
            .toList();
      }
      if (_mediaOnlyFilter) {
        visiblePosts = visiblePosts
            .where((p) => p.attachments.isNotEmpty)
            .toList();
      }

      final allAttachments = visiblePosts.expand((p) => p.attachments).toList();

      final isFavorited = favorites.any((f) => f.id == thread.scopedId);
      final snapshots = ref.watch(archiveSnapshotsProvider);
      final isLocallyArchived = snapshots.any(
        (s) =>
            s.sourceId == thread.sourceId &&
            s.boardId == thread.boardId &&
            s.threadId == thread.threadId,
      );
      final autoArchiveWatched = ref.watch(autoArchiveWatchedProvider);
      if (autoArchiveWatched &&
          isFavorited &&
          !isLocallyArchived &&
          thread.posts.length >= 150 &&
          !_autoArchivedThreadIds.contains(thread.scopedId)) {
        _autoArchivedThreadIds.add(thread.scopedId);
        Future.microtask(() {
          if (mounted) {
            unawaited(
              ref.read(archiveProgressProvider.notifier).archiveThread(thread),
            );
          }
        });
      }
      final archiveProgress = ref.watch(archiveProgressProvider);
      final colors = Theme.of(context).colorScheme;

      void stepFocus(int delta) {
        if (isTextInputFocused() || visiblePosts.isEmpty) return;
        final next = _focusedPostIndex < 0
            ? (delta > 0 ? 0 : visiblePosts.length - 1)
            : (_focusedPostIndex + delta).clamp(0, visiblePosts.length - 1);
        setState(() => _focusedPostIndex = next);
        unawaited(_jumpToPost(thread, visiblePosts[next].postId));
      }

      void previewFocusedMedia() {
        if (isTextInputFocused() || allAttachments.isEmpty) return;
        Attachment? targetAtt;
        if (_focusedPostIndex >= 0 && _focusedPostIndex < visiblePosts.length) {
          final focusedPost = visiblePosts[_focusedPostIndex];
          if (focusedPost.attachments.isNotEmpty) {
            targetAtt = focusedPost.attachments.first;
          }
        }
        final idx = targetAtt == null
            ? 0
            : allAttachments.indexWhere(
                (a) =>
                    a.attachmentId == targetAtt!.attachmentId &&
                    a.postId == targetAtt.postId,
              );
        unawaited(_openMediaViewer(context, thread, allAttachments, idx));
      }

      final keybindings = ref.watch(customKeybindingsProvider);
      LogicalKeyboardKey keyFor(String action, LogicalKeyboardKey fallback) {
        final raw = keybindings[action]?.trim().toLowerCase();
        return switch (raw) {
          'a' => LogicalKeyboardKey.keyA,
          'b' => LogicalKeyboardKey.keyB,
          'c' => LogicalKeyboardKey.keyC,
          'd' => LogicalKeyboardKey.keyD,
          'e' => LogicalKeyboardKey.keyE,
          'f' => LogicalKeyboardKey.keyF,
          'g' => LogicalKeyboardKey.keyG,
          'h' => LogicalKeyboardKey.keyH,
          'i' => LogicalKeyboardKey.keyI,
          'j' => LogicalKeyboardKey.keyJ,
          'k' => LogicalKeyboardKey.keyK,
          'l' => LogicalKeyboardKey.keyL,
          'm' => LogicalKeyboardKey.keyM,
          'n' => LogicalKeyboardKey.keyN,
          'o' => LogicalKeyboardKey.keyO,
          'p' => LogicalKeyboardKey.keyP,
          'q' => LogicalKeyboardKey.keyQ,
          'r' => LogicalKeyboardKey.keyR,
          's' => LogicalKeyboardKey.keyS,
          't' => LogicalKeyboardKey.keyT,
          'u' => LogicalKeyboardKey.keyU,
          'v' => LogicalKeyboardKey.keyV,
          'w' => LogicalKeyboardKey.keyW,
          'x' => LogicalKeyboardKey.keyX,
          'y' => LogicalKeyboardKey.keyY,
          'z' => LogicalKeyboardKey.keyZ,
          'space' => LogicalKeyboardKey.space,
          '/' => LogicalKeyboardKey.slash,
          _ => fallback,
        };
      }

      final seenCoachMarks = ref.watch(seenCoachMarksProvider);
      final wideEnoughForHoverTip = MediaQuery.sizeOf(context).width >= 700;
      final showMinimapTip =
          wideEnoughForHoverTip &&
          allAttachments.isNotEmpty &&
          !seenCoachMarks.contains('thread_minimap');

      return CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          SingleActivator(keyFor('nextPost', LogicalKeyboardKey.keyJ)): () =>
              stepFocus(1),
          SingleActivator(keyFor('prevPost', LogicalKeyboardKey.keyK)): () =>
              stepFocus(-1),
          SingleActivator(keyFor('previewMedia', LogicalKeyboardKey.space)):
              previewFocusedMedia,
          SingleActivator(keyFor('pinMedia', LogicalKeyboardKey.keyP)): () {
            if (allAttachments.isNotEmpty) {
              ref.read(pinnedMediaProvider.notifier).state =
                  allAttachments.first;
            }
          },
          SingleActivator(
            keyFor('archiveThread', LogicalKeyboardKey.keyA),
          ): () => unawaited(
            ref.read(archiveProgressProvider.notifier).archiveThread(thread),
          ),
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (_isolatedRootPostId != null || _mediaOnlyFilter) {
              setState(() {
                _isolatedRootPostId = null;
                _mediaOnlyFilter = false;
              });
            }
          },
        },
        child: Focus(
          autofocus: true,
          child: Column(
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
                    unawaited(_refreshActiveThread());
                  },
                )
              else if (cacheNotice != null)
                CacheStatusBanner.fromNotice(
                  notice: cacheNotice,
                  resourceLabel: 'thread',
                  onRetry: () => unawaited(_refreshActiveThread()),
                ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: Theme.of(context).dividerColor),
                  ),
                ),
                child: LayoutBuilder(
                  builder: (context, _) {
                    final offlineOnly = ref.watch(offlineOnlyProvider);
                    final matchingSnap = snapshots
                        .where(
                          (s) =>
                              s.sourceId == thread.sourceId &&
                              s.boardId == thread.boardId &&
                              s.threadId == thread.threadId,
                        )
                        .firstOrNull;
                    final estimatedBytes = allAttachments.fold<int>(
                      0,
                      (sum, a) => sum + a.fileSizeBytes,
                    );
                    final costLabel = _formatBytes(estimatedBytes);

                    final String statePillLabel;
                    if (_overrideThread != null || thread.isArchived) {
                      statePillLabel = 'Archived';
                    } else if (cacheNotice != null || offlineOnly) {
                      final refTime =
                          cacheNotice?.cachedAt ?? matchingSnap?.capturedAt;
                      statePillLabel = refTime != null
                          ? 'Saved · ${_formatAgeShort(refTime)}'
                          : 'Offline';
                    } else if (matchingSnap != null) {
                      statePillLabel =
                          'Saved · ${_formatAgeShort(matchingSnap.capturedAt)}';
                    } else {
                      statePillLabel = 'Live';
                    }

                    final metaParts = <String>[
                      '/${thread.boardId}/ #${thread.threadId}',
                      '${thread.posts.length} posts',
                      '${allAttachments.length} media',
                      if (costLabel.isNotEmpty) 'Archive · $costLabel',
                    ];

                    final metaStyle = Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colors.onSurfaceVariant);

                    final titleRow = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          thread.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              metaParts.join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: metaStyle,
                            ),
                            Text(' · ', style: metaStyle),
                            Text(statePillLabel, style: metaStyle),
                            if ((isLocallyArchived || thread.isArchived) &&
                                statePillLabel != 'Archived') ...[
                              Text(' · ', style: metaStyle),
                              Text('Archived', style: metaStyle),
                            ],
                          ],
                        ),
                      ],
                    );

                    final actions = <Widget>[
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          Icons.refresh_rounded,
                          size: 20,
                          color: offlineOnly
                              ? colors.onSurfaceVariant.withValues(alpha: 0.4)
                              : colors.onSurfaceVariant,
                        ),
                        tooltip: offlineOnly
                            ? 'Refresh unavailable in Offline Mode'
                            : 'Refresh Thread',
                        onPressed: offlineOnly
                            ? null
                            : () => unawaited(_refreshActiveThread()),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          isFavorited
                              ? Icons.bookmark_rounded
                              : Icons.bookmark_add_outlined,
                          size: 20,
                          color: isFavorited
                              ? colors.primary
                              : colors.onSurfaceVariant,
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
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          isLocallyArchived
                              ? Icons.inventory_2_rounded
                              : Icons.archive_outlined,
                          size: 22,
                          color: isLocallyArchived ? colors.primary : null,
                        ),
                        tooltip: 'Archive Thread',
                        onPressed: (archiveProgress?.isRunning ?? false)
                            ? null
                            : () {
                                unawaited(
                                  ref
                                      .read(archiveProgressProvider.notifier)
                                      .archiveThread(thread),
                                );
                              },
                      ),
                      if (ref.watch(archivesEnabledProvider))
                        PopupMenuButton<ArchivePreservationMode>(
                          icon: const Icon(Icons.save_alt_rounded),
                          tooltip: 'Preserve Thread',
                          onSelected: (mode) async {
                            final svc = ref.read(archiveServiceProvider);
                            await svc.preserveThread(thread, mode: mode);
                            ref.read(archiveSnapshotsProvider.notifier).state =
                                svc.getLocalSnapshots();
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
                              value:
                                  ArchivePreservationMode.completeLocalArchive,
                              child: Text('Save Complete Archive (+ Media)'),
                            ),
                          ],
                        ),
                      PopupMenuButton<String>(
                        tooltip: 'Thread tools',
                        icon: const Icon(Icons.more_horiz_rounded, size: 22),
                        onSelected: (value) {
                          switch (value) {
                            case 'top':
                              if (_scrollController.hasClients) {
                                _scrollController.animateTo(
                                  0,
                                  duration: const Duration(milliseconds: 280),
                                  curve: Curves.easeOutCubic,
                                );
                              }
                            case 'bottom':
                              if (_scrollController.hasClients) {
                                _scrollController.animateTo(
                                  _scrollController.position.maxScrollExtent,
                                  duration: const Duration(milliseconds: 280),
                                  curve: Curves.easeOutCubic,
                                );
                              }
                            case 'auto':
                              if (offlineOnly) return;
                              ref
                                      .read(threadAutoRefreshProvider.notifier)
                                      .state =
                                  !autoRefresh;
                            case 'download':
                              if (allAttachments.isEmpty) return;
                              final svc = ref.read(downloadServiceProvider);
                              final queued = svc.enqueueThreadBatch(thread);
                              ref.read(downloadsListProvider.notifier).state =
                                  svc.getQueue();
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Queued ${queued.length} attachments',
                                  ),
                                ),
                              );
                          }
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: 'top',
                            child: Text('Jump to Top'),
                          ),
                          const PopupMenuItem(
                            value: 'bottom',
                            child: Text('Jump to Bottom'),
                          ),
                          PopupMenuItem(
                            value: 'auto',
                            enabled: !offlineOnly,
                            child: Text(
                              offlineOnly
                                  ? 'Auto-refresh unavailable in Offline Mode'
                                  : (autoRefresh
                                        ? 'Disable auto-refresh'
                                        : 'Auto-refresh (45s)'),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'download',
                            enabled: allAttachments.isNotEmpty,
                            child: const Text('Download All Media'),
                          ),
                        ],
                      ),
                    ];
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
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest.withValues(
                      alpha: 0.45,
                    ),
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
                              ? 'Showing $mutedPostCount ${hasRuleHidden ? 'filtered' : 'muted'} ${mutedPostCount == 1 ? 'post' : 'posts'}'
                              : (hasRuleHidden
                                    ? '$mutedPostCount ${mutedPostCount == 1 ? 'post' : 'posts'} hidden by active filters'
                                    : '$mutedPostCount muted ${mutedPostCount == 1 ? 'post' : 'posts'} hidden'),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colors.onSurfaceVariant),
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
              if (_failedThumbKeys.isNotEmpty)
                CacheStatusBanner(
                  icon: Icons.broken_image_outlined,
                  message:
                      '${_failedThumbKeys.length} ${_failedThumbKeys.length == 1 ? 'thumb' : 'thumbs'} failed',
                  actionLabel: 'Retry all',
                  onAction: _retryAllFailedThumbs,
                ),
              Expanded(
                child: visiblePosts.isEmpty && mutedPostCount > 0
                    ? OrbixaStatusView(
                        icon: Icons.visibility_off_outlined,
                        message:
                            'All posts in this thread are hidden by your active filters.',
                        actionLabel: 'Show Hidden Posts',
                        onAction: () => setState(() => _showMutedPosts = true),
                      )
                    : Stack(
                        children: [
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final showMinimap =
                                  visiblePosts.length >= 2 &&
                                  visiblePosts.any(
                                    (p) => p.attachments.isNotEmpty,
                                  );
                              return Row(
                                children: [
                                  Expanded(
                                    child: NotificationListener<ScrollEndNotification>(
                                      onNotification: (_) {
                                        _saveCurrentScrollOffset(
                                          thread.scopedId,
                                        );
                                        return false;
                                      },
                                      child: AppleStatusBarScroll(
                                        controller: _scrollController,
                                        child: OrbixaRefreshIndicator(
                                          onRefresh: _refreshActiveThread,
                                          child: ListView.separated(
                                            controller: _scrollController,
                                            cacheExtent: DevicePerformance
                                                .current
                                                .scrollCacheExtent,
                                            physics:
                                                const AlwaysScrollableScrollPhysics(),
                                            padding: EdgeInsets.fromLTRB(
                                              0,
                                              0,
                                              showMinimap ? 4 : 0,
                                              76 +
                                                  MediaQuery.paddingOf(
                                                    context,
                                                  ).bottom +
                                                  (_newRepliesCount > 0
                                                      ? 56.0
                                                      : 0.0),
                                            ),
                                            itemCount: visiblePosts.length,
                                            separatorBuilder: (_, _) =>
                                                const Divider(
                                                  height: 1,
                                                  thickness: 1,
                                                ),
                                            itemBuilder: (context, index) {
                                              final post = visiblePosts[index];
                                              final replies =
                                                  backlinks[post.postId] ??
                                                  const <String>[];
                                              final isFocusedPost =
                                                  index == _focusedPostIndex;
                                              final isSingleAttachment =
                                                  post.attachments.length == 1;

                                              final postRow = Container(
                                                key: _keyForPost(post),
                                                decoration: isFocusedPost
                                                    ? BoxDecoration(
                                                        color: colors.onSurface
                                                            .withValues(
                                                              alpha: 0.04,
                                                            ),
                                                        border: Border(
                                                          left: BorderSide(
                                                            color:
                                                                colors.primary,
                                                            width: 3,
                                                          ),
                                                        ),
                                                      )
                                                    : null,
                                                padding: EdgeInsets.fromLTRB(
                                                  isFocusedPost ? 13 : 16,
                                                  12,
                                                  12,
                                                  12,
                                                ),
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
                                                            .titleMedium
                                                            ?.copyWith(
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                            ),
                                                      ),
                                                      const SizedBox(height: 4),
                                                    ],
                                                    Row(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .center,
                                                      children: [
                                                        Expanded(
                                                          child: Wrap(
                                                            crossAxisAlignment:
                                                                WrapCrossAlignment
                                                                    .center,
                                                            spacing: 6,
                                                            runSpacing: 2,
                                                            children: [
                                                              Text(
                                                                post.author,
                                                                maxLines: 1,
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis,
                                                                style: TextStyle(
                                                                  fontSize: 15,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w700,
                                                                  color: colors
                                                                      .onSurface,
                                                                ),
                                                              ),
                                                              if (post.isOp)
                                                                Text(
                                                                  'OP',
                                                                  style: TextStyle(
                                                                    color: colors
                                                                        .primary,
                                                                    fontWeight:
                                                                        FontWeight
                                                                            .w700,
                                                                    fontSize:
                                                                        12,
                                                                  ),
                                                                ),
                                                              if (post.tripcode !=
                                                                      null &&
                                                                  post
                                                                      .tripcode!
                                                                      .isNotEmpty)
                                                                Text(
                                                                  post.tripcode!,
                                                                  maxLines: 1,
                                                                  overflow:
                                                                      TextOverflow
                                                                          .ellipsis,
                                                                  style: Theme.of(context)
                                                                      .textTheme
                                                                      .bodySmall
                                                                      ?.copyWith(
                                                                        color: colors
                                                                            .onSurfaceVariant,
                                                                      ),
                                                                ),
                                                              if (post.posterId !=
                                                                      null &&
                                                                  post
                                                                      .posterId!
                                                                      .isNotEmpty)
                                                                Text(
                                                                  'ID:${post.posterId}',
                                                                  style: Theme.of(context)
                                                                      .textTheme
                                                                      .bodySmall
                                                                      ?.copyWith(
                                                                        color: colors
                                                                            .onSurfaceVariant,
                                                                      ),
                                                                ),
                                                              Text(
                                                                'No.${post.postId}',
                                                                style: Theme.of(context)
                                                                    .textTheme
                                                                    .bodySmall
                                                                    ?.copyWith(
                                                                      color: colors
                                                                          .onSurfaceVariant,
                                                                      fontFeatures:
                                                                          const [
                                                                            FontFeature.tabularFigures(),
                                                                          ],
                                                                    ),
                                                              ),
                                                              Text(
                                                                '· ${_formatTimestamp(post.timestamp)}',
                                                                style: Theme.of(context)
                                                                    .textTheme
                                                                    .bodySmall
                                                                    ?.copyWith(
                                                                      color: colors
                                                                          .onSurfaceVariant,
                                                                    ),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                        PopupMenuButton<String>(
                                                          icon: Icon(
                                                            Icons
                                                                .more_horiz_rounded,
                                                            size: 18,
                                                            color: colors
                                                                .onSurfaceVariant,
                                                          ),
                                                          tooltip:
                                                              'Post options',
                                                          padding:
                                                              EdgeInsets.zero,
                                                          constraints:
                                                              const BoxConstraints(
                                                                minWidth: 36,
                                                                minHeight: 36,
                                                              ),
                                                          onSelected: (value) {
                                                            if (value ==
                                                                'mute_id') {
                                                              final posterId =
                                                                  post.posterId;
                                                              if (posterId !=
                                                                      null &&
                                                                  posterId
                                                                      .isNotEmpty) {
                                                                final current =
                                                                    ref.read(
                                                                      mutedKeywordsProvider,
                                                                    );
                                                                if (!current
                                                                    .contains(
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
                                                            if (post.posterId !=
                                                                    null &&
                                                                post
                                                                    .posterId!
                                                                    .isNotEmpty)
                                                              PopupMenuItem<
                                                                String
                                                              >(
                                                                value:
                                                                    'mute_id',
                                                                child: Text(
                                                                  'Mute Poster ID (${post.posterId})',
                                                                ),
                                                              ),
                                                            const PopupMenuItem<
                                                              String
                                                            >(
                                                              value:
                                                                  'mute_keyword',
                                                              child: Text(
                                                                'Mute Keyword from Post...',
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ],
                                                    ),
                                                    if (post
                                                        .replyToIds
                                                        .isNotEmpty) ...[
                                                      const SizedBox(height: 2),
                                                      Wrap(
                                                        spacing: 8,
                                                        runSpacing: 2,
                                                        children: post.replyToIds.map((
                                                          targetId,
                                                        ) {
                                                          final target =
                                                              postById[targetId];
                                                          return _QuotePill(
                                                            label:
                                                                '>>$targetId',
                                                            targetPost: target,
                                                            highlightKeywords:
                                                                highlightedKeywords,
                                                            onTap:
                                                                target == null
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
                                                    if (post
                                                        .commentText
                                                        .isNotEmpty) ...[
                                                      const SizedBox(height: 6),
                                                      SelectableText.rich(
                                                        _buildCommentSpan(
                                                          context,
                                                          post.commentText,
                                                          postById,
                                                          (target) =>
                                                              _jumpToPost(
                                                                thread,
                                                                target.postId,
                                                              ),
                                                          highlightKeywords:
                                                              highlightedKeywords,
                                                          isOp: post.isOp,
                                                        ),
                                                      ),
                                                    ],
                                                    if (post
                                                        .attachments
                                                        .isNotEmpty) ...[
                                                      const SizedBox(
                                                        height: 10,
                                                      ),
                                                      if (isSingleAttachment)
                                                        Builder(
                                                          builder: (context) {
                                                            final att = post
                                                                .attachments
                                                                .first;
                                                            final globalIdx =
                                                                allAttachments.indexWhere(
                                                                  (a) =>
                                                                      a.attachmentId ==
                                                                          att.attachmentId &&
                                                                      a.postId ==
                                                                          att.postId,
                                                                );
                                                            final isDup =
                                                                duplicateAttachmentIds
                                                                    .contains(
                                                                      '${post.postId}:${att.attachmentId}',
                                                                    );
                                                            final phash = db
                                                                .getMediaPerceptualHash(
                                                                  attachmentId:
                                                                      att.attachmentId,
                                                                  sourceId: att
                                                                      .sourceId,
                                                                );
                                                            final crossMatches =
                                                                phash != null
                                                                ? db.findThreadsWithPerceptualHash(
                                                                    phash,
                                                                    excludeThreadScopedId:
                                                                        '${thread.sourceId}/${thread.boardId}/${thread.threadId}',
                                                                  )
                                                                : const <
                                                                    PerceptualMatch
                                                                  >[];
                                                            return _PostAttachmentTile(
                                                              key: ValueKey(
                                                                'thumb-$_thumbRetryGeneration-${_thumbFailureKey(att)}',
                                                              ),
                                                              attachment: att,
                                                              fullWidth: true,
                                                              isDuplicate:
                                                                  isDup,
                                                              otherThreadMatches:
                                                                  crossMatches,
                                                              onFailedChanged:
                                                                  (
                                                                    failed,
                                                                  ) => _reportThumbFailure(
                                                                    _thumbFailureKey(
                                                                      att,
                                                                    ),
                                                                    failed,
                                                                  ),
                                                              onTap: () => unawaited(
                                                                _openMediaViewer(
                                                                  context,
                                                                  thread,
                                                                  allAttachments,
                                                                  globalIdx,
                                                                ),
                                                              ),
                                                            );
                                                          },
                                                        )
                                                      else if (post
                                                              .attachments
                                                              .length <=
                                                          4)
                                                        _PostMediaCollage(
                                                          attachments:
                                                              post.attachments,
                                                          isDuplicateFor: (att) =>
                                                              duplicateAttachmentIds
                                                                  .contains(
                                                                    '${post.postId}:${att.attachmentId}',
                                                                  ),
                                                          keyFor: (att) => ValueKey(
                                                            'thumb-$_thumbRetryGeneration-${_thumbFailureKey(att)}',
                                                          ),
                                                          onFailedChanged:
                                                              (
                                                                att,
                                                                failed,
                                                              ) => _reportThumbFailure(
                                                                _thumbFailureKey(
                                                                  att,
                                                                ),
                                                                failed,
                                                              ),
                                                          onTapAttachment: (att) {
                                                            final globalIdx =
                                                                allAttachments.indexWhere(
                                                                  (a) =>
                                                                      a.attachmentId ==
                                                                          att.attachmentId &&
                                                                      a.postId ==
                                                                          att.postId,
                                                                );
                                                            unawaited(
                                                              _openMediaViewer(
                                                                context,
                                                                thread,
                                                                allAttachments,
                                                                globalIdx,
                                                              ),
                                                            );
                                                          },
                                                        )
                                                      else
                                                        Wrap(
                                                          spacing: 8,
                                                          runSpacing: 8,
                                                          children: post.attachments.map((
                                                            att,
                                                          ) {
                                                            final globalIdx =
                                                                allAttachments.indexWhere(
                                                                  (a) =>
                                                                      a.attachmentId ==
                                                                          att.attachmentId &&
                                                                      a.postId ==
                                                                          att.postId,
                                                                );
                                                            final isDup =
                                                                duplicateAttachmentIds
                                                                    .contains(
                                                                      '${post.postId}:${att.attachmentId}',
                                                                    );
                                                            final phash = db
                                                                .getMediaPerceptualHash(
                                                                  attachmentId:
                                                                      att.attachmentId,
                                                                  sourceId: att
                                                                      .sourceId,
                                                                );
                                                            final crossMatches =
                                                                phash != null
                                                                ? db.findThreadsWithPerceptualHash(
                                                                    phash,
                                                                    excludeThreadScopedId:
                                                                        '${thread.sourceId}/${thread.boardId}/${thread.threadId}',
                                                                  )
                                                                : const <
                                                                    PerceptualMatch
                                                                  >[];
                                                            return _PostAttachmentTile(
                                                              key: ValueKey(
                                                                'thumb-$_thumbRetryGeneration-${_thumbFailureKey(att)}',
                                                              ),
                                                              attachment: att,
                                                              size: 160,
                                                              isDuplicate:
                                                                  isDup,
                                                              otherThreadMatches:
                                                                  crossMatches,
                                                              onFailedChanged:
                                                                  (
                                                                    failed,
                                                                  ) => _reportThumbFailure(
                                                                    _thumbFailureKey(
                                                                      att,
                                                                    ),
                                                                    failed,
                                                                  ),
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
                                                    if (post.isOp) ...[
                                                      const SizedBox(
                                                        height: 12,
                                                      ),
                                                      Text(
                                                        '${_formatTimestamp(post.timestamp)} · /${thread.boardId}/ · No.${post.postId}',
                                                        style: Theme.of(context)
                                                            .textTheme
                                                            .bodySmall
                                                            ?.copyWith(
                                                              color: colors
                                                                  .onSurfaceVariant,
                                                            ),
                                                      ),
                                                      const SizedBox(
                                                        height: 10,
                                                      ),
                                                      Container(
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              vertical: 10,
                                                            ),
                                                        decoration: BoxDecoration(
                                                          border: Border(
                                                            top: BorderSide(
                                                              color: colors
                                                                  .outlineVariant,
                                                            ),
                                                          ),
                                                        ),
                                                        child: Wrap(
                                                          spacing: 16,
                                                          runSpacing: 4,
                                                          children: [
                                                            Text.rich(
                                                              TextSpan(
                                                                children: [
                                                                  TextSpan(
                                                                    text:
                                                                        '${thread.posts.length > 0 ? thread.posts.length - 1 : 0}',
                                                                    style: TextStyle(
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .w700,
                                                                      color: colors
                                                                          .onSurface,
                                                                      fontSize:
                                                                          14,
                                                                    ),
                                                                  ),
                                                                  TextSpan(
                                                                    text:
                                                                        ' Replies',
                                                                    style: TextStyle(
                                                                      color: colors
                                                                          .onSurfaceVariant,
                                                                      fontSize:
                                                                          14,
                                                                    ),
                                                                  ),
                                                                ],
                                                              ),
                                                            ),
                                                            Text.rich(
                                                              TextSpan(
                                                                children: [
                                                                  TextSpan(
                                                                    text:
                                                                        '${allAttachments.length}',
                                                                    style: TextStyle(
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .w700,
                                                                      color: colors
                                                                          .onSurface,
                                                                      fontSize:
                                                                          14,
                                                                    ),
                                                                  ),
                                                                  TextSpan(
                                                                    text:
                                                                        ' Media',
                                                                    style: TextStyle(
                                                                      color: colors
                                                                          .onSurfaceVariant,
                                                                      fontSize:
                                                                          14,
                                                                    ),
                                                                  ),
                                                                ],
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    ],
                                                    if (replies.isNotEmpty) ...[
                                                      const SizedBox(height: 8),
                                                      Wrap(
                                                        spacing: 8,
                                                        runSpacing: 4,
                                                        crossAxisAlignment:
                                                            WrapCrossAlignment
                                                                .center,
                                                        children: [
                                                          InkWell(
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  999,
                                                                ),
                                                            onTap: () {
                                                              setState(() {
                                                                _isolatedRootPostId =
                                                                    _isolatedRootPostId ==
                                                                        post.postId
                                                                    ? null
                                                                    : post.postId;
                                                              });
                                                            },
                                                            child: Tooltip(
                                                              message:
                                                                  _isolatedRootPostId ==
                                                                      post.postId
                                                                  ? 'Show all posts'
                                                                  : 'Isolate reply chain',
                                                              child: Padding(
                                                                padding:
                                                                    const EdgeInsets.symmetric(
                                                                      horizontal:
                                                                          4,
                                                                      vertical:
                                                                          4,
                                                                    ),
                                                                child: Row(
                                                                  mainAxisSize:
                                                                      MainAxisSize
                                                                          .min,
                                                                  children: [
                                                                    Icon(
                                                                      Icons
                                                                          .chat_bubble_outline_rounded,
                                                                      size: 14,
                                                                      color:
                                                                          _isolatedRootPostId ==
                                                                              post.postId
                                                                          ? colors.primary
                                                                          : colors.onSurfaceVariant,
                                                                    ),
                                                                    const SizedBox(
                                                                      width: 4,
                                                                    ),
                                                                    Text(
                                                                      '${replies.length} ${replies.length == 1 ? 'reply' : 'replies'}',
                                                                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                                                        color:
                                                                            _isolatedRootPostId ==
                                                                                post.postId
                                                                            ? colors.primary
                                                                            : colors.onSurfaceVariant,
                                                                        fontWeight:
                                                                            FontWeight.w500,
                                                                      ),
                                                                    ),
                                                                  ],
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                          ...replies.map((rid) {
                                                            final target =
                                                                postById[rid];
                                                            return _QuotePill(
                                                              label: '>>$rid',
                                                              targetPost:
                                                                  target,
                                                              highlightKeywords:
                                                                  highlightedKeywords,
                                                              onTap:
                                                                  target == null
                                                                  ? null
                                                                  : () => _showPostPreview(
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
                                              );
                                              Widget renderedRow =
                                                  dimmedPostIds.contains(
                                                    post.postId,
                                                  )
                                                  ? Opacity(
                                                      opacity: 0.45,
                                                      child: postRow,
                                                    )
                                                  : postRow;
                                              if (post.postId ==
                                                  (firstPostIdAfter(
                                                        thread.posts,
                                                        _lastVisitPostId,
                                                      ) ??
                                                      _firstNewPostId)) {
                                                renderedRow = Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment
                                                          .stretch,
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Padding(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 16,
                                                            vertical: 8,
                                                          ),
                                                      child: Row(
                                                        children: [
                                                          Expanded(
                                                            child: Divider(
                                                              color: colors
                                                                  .primary
                                                                  .withValues(
                                                                    alpha: 0.5,
                                                                  ),
                                                            ),
                                                          ),
                                                          Padding(
                                                            padding:
                                                                const EdgeInsets.symmetric(
                                                                  horizontal:
                                                                      10,
                                                                ),
                                                            child: Text(
                                                              'New since last visit',
                                                              style: Theme.of(context)
                                                                  .textTheme
                                                                  .labelSmall
                                                                  ?.copyWith(
                                                                    color: colors
                                                                        .primary,
                                                                    fontWeight:
                                                                        FontWeight
                                                                            .w700,
                                                                  ),
                                                            ),
                                                          ),
                                                          Expanded(
                                                            child: Divider(
                                                              color: colors
                                                                  .primary
                                                                  .withValues(
                                                                    alpha: 0.5,
                                                                  ),
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    renderedRow,
                                                  ],
                                                );
                                              }
                                              return renderedRow;
                                            },
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (showMinimap)
                                    ThreadMinimapRail(
                                      posts: visiblePosts,
                                      onJumpToPostIndex: (idx) {
                                        if (idx < 0 ||
                                            idx >= visiblePosts.length) {
                                          return;
                                        }
                                        _jumpToPost(
                                          thread,
                                          visiblePosts[idx].postId,
                                        );
                                      },
                                    ),
                                ],
                              );
                            },
                          ),
                          if (showMinimapTip)
                            Positioned(
                              top: 8,
                              right: 32,
                              child: Material(
                                elevation: 4,
                                color: colors.surfaceContainer,
                                shape: StadiumBorder(
                                  side: BorderSide(
                                    color: colors.outlineVariant,
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.tips_and_updates_outlined,
                                        size: 14,
                                        color: colors.onSurfaceVariant,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Hover/drag rail to jump to media',
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall
                                            ?.copyWith(color: colors.onSurface),
                                      ),
                                      const SizedBox(width: 8),
                                      InkWell(
                                        onTap: () {
                                          ref
                                              .read(
                                                seenCoachMarksProvider.notifier,
                                              )
                                              .state = [
                                            ...seenCoachMarks,
                                            'thread_minimap',
                                          ];
                                        },
                                        child: Text(
                                          'Got it',
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall
                                              ?.copyWith(
                                                color: colors.primary,
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          if (_newRepliesCount > 0 && _firstNewPostId != null)
                            Positioned(
                              left: 0,
                              right: 0,
                              top: 10,
                              child: Center(
                                child: FilledButton.icon(
                                  key: const ValueKey('thread_refresh_pill'),
                                  style: FilledButton.styleFrom(
                                    backgroundColor:
                                        Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? const Color(0xFF16181C)
                                        : const Color(0xFF0F1419),
                                    foregroundColor: Colors.white,
                                    side: BorderSide(
                                      color:
                                          Theme.of(context).brightness ==
                                              Brightness.dark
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
                                    Icons.arrow_downward_rounded,
                                    size: 16,
                                  ),
                                  label: Text('$_newRepliesCount new replies'),
                                  onPressed: () {
                                    final targetId = _firstNewPostId!;
                                    final pending = _pendingLiveThread;
                                    final jumpThread = pending ?? thread;
                                    _applyPendingReplies();
                                    WidgetsBinding.instance
                                        .addPostFrameCallback((_) {
                                          if (!mounted) return;
                                          unawaited(
                                            _jumpToPost(jumpThread, targetId),
                                          );
                                        });
                                  },
                                ),
                              ),
                            ),
                          Positioned(
                            left: 12,
                            bottom: 12 + MediaQuery.paddingOf(context).bottom,
                            child: _ThreadReadingControlsBar(
                              mediaOnly: _mediaOnlyFilter,
                              isolatedRootPostId: _isolatedRootPostId,
                              onToggleMediaOnly: () {
                                setState(
                                  () => _mediaOnlyFilter = !_mediaOnlyFilter,
                                );
                              },
                              onClearIsolatedChain: () {
                                setState(() => _isolatedRootPostId = null);
                              },
                            ),
                          ),
                          if (archiveProgress != null)
                            Positioned(
                              right: 14,
                              bottom: 14 + MediaQuery.paddingOf(context).bottom,
                              child: _ArchiveProgressPill(
                                state: archiveProgress,
                                onToggleCollapse: () => ref
                                    .read(archiveProgressProvider.notifier)
                                    .toggleCollapsed(),
                                onDismiss: () => ref
                                    .read(archiveProgressProvider.notifier)
                                    .dismiss(),
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      );
    }

    if (_overrideThread != null) {
      return _withSubscribedBoards(buildThreadBody(_overrideThread!));
    }

    return _withSubscribedBoards(
      viewThreadAsync.when(
        skipLoadingOnReload:
            viewThreadAsync.retrying ||
            (_holdUntilApply && _heldThread != null),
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
          final notice =
              threadNotice ??
              ((!threadAsync.hasValue &&
                      !threadAsync.hasError &&
                      cachedThread != null)
                  ? CacheNotice(
                      cachedAt:
                          cachedThread.lastModified ??
                          cachedThread.opPost.timestamp,
                      liveError: const OrbixaUserError(
                        kind: OrbixaErrorKind.unknown,
                        title: 'Checking for updates',
                        message:
                            'Showing the last saved copy while Orbixa reloads this view.',
                      ),
                      isRevalidating: true,
                    )
                  : null);
          return buildThreadBody(thread, cacheNotice: notice);
        },
      ),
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
    bool isOp = false,
  }) {
    final baseStyle =
        (isOp
                ? Theme.of(context).textTheme.bodyLarge
                : Theme.of(context).textTheme.bodyMedium)
            ?.copyWith(height: 1.35);
    final quoteColor = Theme.of(context).colorScheme.primary;
    final greentextStyle = TextStyle(
      color: OrbixaThemeColors.of(context).greentext,
      height: 1.35,
    );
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
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    final highlightKeywords = ref.read(highlightedKeywordsProvider);

    Widget buildBody(BuildContext ctx) {
      return Column(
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
                  key: ValueKey(
                    'preview-thumb-$_thumbRetryGeneration-${_thumbFailureKey(att)}',
                  ),
                  attachment: att,
                  size: 88,
                  onFailedChanged: (failed) =>
                      _reportThumbFailure(_thumbFailureKey(att), failed),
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
              highlightKeywords: highlightKeywords,
            )
          else
            Text(
              '(No comment text)',
              style: Theme.of(
                ctx,
              ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
        ],
      );
    }

    if (isMobile) {
      final stack = <Post>[post];
      final postById = {for (final p in thread.posts) p.postId: p};
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setSheetState) {
            final active = stack.last;
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(ctx).height * 0.65,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (stack.length > 1)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            children: [
                              IconButton(
                                icon: const Icon(
                                  Icons.arrow_back_rounded,
                                  size: 18,
                                ),
                                tooltip: 'Back to previous quote',
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    setSheetState(() => stack.removeLast()),
                              ),
                              Expanded(
                                child: Text(
                                  stack.map((p) => '#${p.postId}').join(' › '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(ctx).textTheme.labelSmall
                                      ?.copyWith(color: colors.primary),
                                ),
                              ),
                            ],
                          ),
                        ),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${active.author} • No.${active.postId}',
                                  style: Theme.of(ctx).textTheme.titleSmall
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                                Text(
                                  _formatTimestamp(active.timestamp),
                                  style: Theme.of(ctx).textTheme.labelSmall
                                      ?.copyWith(
                                        color: colors.onSurfaceVariant,
                                      ),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _jumpToPost(thread, active.postId);
                            },
                            child: const Text('Jump to post'),
                          ),
                        ],
                      ),
                      const Divider(height: 16),
                      Flexible(
                        child: SingleChildScrollView(
                          child: SelectableText.rich(
                            _buildCommentSpan(
                              ctx,
                              active.commentText,
                              postById,
                              (target) =>
                                  setSheetState(() => stack.add(target)),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      );
      return;
    }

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
          child: SingleChildScrollView(child: buildBody(ctx)),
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

class _QuotePill extends StatefulWidget {
  const _QuotePill({
    required this.label,
    required this.onTap,
    this.targetPost,
    this.highlightKeywords = const <String>[],
  });

  final String label;
  final VoidCallback? onTap;
  final Post? targetPost;
  final List<String> highlightKeywords;

  @override
  State<_QuotePill> createState() => _QuotePillState();
}

class _QuotePillState extends State<_QuotePill> {
  OverlayEntry? _popoverEntry;
  Timer? _hideTimer;

  @override
  void dispose() {
    _hideTimer?.cancel();
    _removePopover();
    super.dispose();
  }

  void _removePopover() {
    _popoverEntry?.remove();
    _popoverEntry = null;
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 120), () {
      if (mounted) _removePopover();
    });
  }

  void _cancelHide() {
    _hideTimer?.cancel();
    _hideTimer = null;
  }

  void _showPopover() {
    final target = widget.targetPost;
    if (target == null || !mounted) return;
    _cancelHide();
    if (_popoverEntry != null) return;

    final overlay = Overlay.maybeOf(context);
    final renderBox = context.findRenderObject() as RenderBox?;
    if (overlay == null || renderBox == null || !renderBox.hasSize) return;

    final origin = renderBox.localToGlobal(Offset.zero);
    final size = renderBox.size;
    final screen = MediaQuery.sizeOf(context);
    const maxWidth = 360.0;
    final left = (origin.dx).clamp(
      12.0,
      (screen.width - maxWidth - 12.0).clamp(12.0, screen.width),
    );
    final showAbove = origin.dy + size.height + 220 > screen.height;
    final top = showAbove
        ? (origin.dy - 12).clamp(12.0, screen.height - 12.0)
        : (origin.dy + size.height + 6).clamp(12.0, screen.height - 12.0);

    _popoverEntry = OverlayEntry(
      builder: (ctx) {
        final colors = Theme.of(ctx).colorScheme;
        return Positioned(
          left: left,
          top: showAbove ? null : top,
          bottom: showAbove ? screen.height - top : null,
          child: MouseRegion(
            onEnter: (_) => _cancelHide(),
            onExit: (_) => _scheduleHide(),
            child: Material(
              elevation: 8,
              color: colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: colors.outline),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: maxWidth,
                  maxHeight: 240,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${target.author} • No.${target.postId}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(ctx).textTheme.labelMedium
                                    ?.copyWith(
                                      color: colors.primary,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ),
                            if (target.isOp)
                              Container(
                                margin: const EdgeInsets.only(left: 6),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.primary.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  'OP',
                                  style: Theme.of(ctx).textTheme.labelSmall
                                      ?.copyWith(
                                        color: colors.primary,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _formatTimestamp(target.timestamp),
                          style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        if (target.commentText.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          LinkifiedText(
                            target.commentText,
                            maxLines: 6,
                            overflow: TextOverflow.ellipsis,
                            highlightKeywords: widget.highlightKeywords,
                            style: Theme.of(
                              ctx,
                            ).textTheme.bodySmall?.copyWith(height: 1.4),
                          ),
                        ] else if (target.attachments.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            target.attachments.first.fullFilename,
                            style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    overlay.insert(_popoverEntry!);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final enabled = widget.onTap != null;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: widget.targetPost != null ? (_) => _showPopover() : null,
      onExit: widget.targetPost != null ? (_) => _scheduleHide() : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () {
          _removePopover();
          widget.onTap?.call();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          child: Text(
            widget.label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: enabled ? colors.primary : colors.onSurfaceVariant,
              fontWeight: FontWeight.w500,
              fontSize: 13.5,
            ),
          ),
        ),
      ),
    );
  }
}

/// X-style 16px-rounded multi-image collage with 2px inner gaps (2, 3, or 4 items).
class _PostMediaCollage extends StatelessWidget {
  const _PostMediaCollage({
    required this.attachments,
    required this.isDuplicateFor,
    required this.keyFor,
    required this.onFailedChanged,
    required this.onTapAttachment,
  });

  final List<Attachment> attachments;
  final bool Function(Attachment att) isDuplicateFor;
  final Key Function(Attachment att) keyFor;
  final void Function(Attachment att, bool failed) onFailedChanged;
  final void Function(Attachment att) onTapAttachment;

  Widget _tile(BuildContext context, Attachment att) {
    final colors = Theme.of(context).colorScheme;
    final isVideo = att.mediaKind == MediaKind.video;
    final isDuplicate = isDuplicateFor(att);
    final image = isVideo
        ? LayoutBuilder(
            builder: (context, constraints) => HoverScrubVideoThumbnail(
              key: keyFor(att),
              attachment: att,
              width: constraints.maxWidth,
              height: constraints.maxHeight,
              fit: BoxFit.cover,
              onFailedChanged: (failed) => onFailedChanged(att, failed),
            ),
          )
        : OrbixaCachedImage(
            key: keyFor(att),
            url: att.thumbnailUrl ?? att.mediaUrl,
            fallbackUrl: att.mediaUrl,
            fit: BoxFit.cover,
            onFailedChanged: (failed) => onFailedChanged(att, failed),
            errorWidget: Container(
              color: colors.surfaceContainer,
              alignment: Alignment.center,
              child: Icon(
                Icons.broken_image_outlined,
                color: colors.onSurfaceVariant,
              ),
            ),
          );

    return Semantics(
      button: true,
      label: 'Open ${isVideo ? 'video' : 'image'} ${att.fullFilename}',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onTapAttachment(att),
          child: Stack(
            fit: StackFit.expand,
            children: [
              isDuplicate ? Opacity(opacity: 0.42, child: image) : image,
              if (isDuplicate)
                Positioned(
                  left: 6,
                  top: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'Duplicate',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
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
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final count = attachments.length;
    final height = count == 2 ? 220.0 : (count == 3 ? 240.0 : 260.0);

    Widget grid;
    if (count == 2) {
      grid = Row(
        children: [
          Expanded(child: _tile(context, attachments[0])),
          const SizedBox(width: 2),
          Expanded(child: _tile(context, attachments[1])),
        ],
      );
    } else if (count == 3) {
      grid = Row(
        children: [
          Expanded(child: _tile(context, attachments[0])),
          const SizedBox(width: 2),
          Expanded(
            child: Column(
              children: [
                Expanded(child: _tile(context, attachments[1])),
                const SizedBox(height: 2),
                Expanded(child: _tile(context, attachments[2])),
              ],
            ),
          ),
        ],
      );
    } else {
      grid = Column(
        children: [
          Expanded(
            child: Row(
              children: [
                Expanded(child: _tile(context, attachments[0])),
                const SizedBox(width: 2),
                Expanded(child: _tile(context, attachments[1])),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Expanded(
            child: Row(
              children: [
                Expanded(child: _tile(context, attachments[2])),
                const SizedBox(width: 2),
                Expanded(child: _tile(context, attachments[3])),
              ],
            ),
          ),
        ],
      );
    }

    return Container(
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: grid,
    );
  }
}

class _PostAttachmentTile extends StatelessWidget {
  const _PostAttachmentTile({
    super.key,
    required this.attachment,
    required this.onTap,
    this.size = 110,
    this.fullWidth = false,
    this.isDuplicate = false,
    this.otherThreadMatches = const <PerceptualMatch>[],
    this.onFailedChanged,
  });

  final Attachment attachment;
  final VoidCallback onTap;
  final double size;
  final bool fullWidth;
  final bool isDuplicate;
  final List<PerceptualMatch> otherThreadMatches;
  final ValueChanged<bool>? onFailedChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isVideo = attachment.mediaKind == MediaKind.video;
    final sizeLabel = _formatBytes(attachment.fileSizeBytes);
    final metaText = sizeLabel.isNotEmpty
        ? '${attachment.fullFilename} ($sizeLabel)'
        : attachment.fullFilename;
    final hasDims =
        attachment.width != null &&
        attachment.height != null &&
        attachment.width! > 0 &&
        attachment.height! > 0;
    final aspectRatio = hasDims
        ? (attachment.width! / attachment.height!).clamp(0.55, 2.4)
        : 16 / 9;

    Widget buildFrame(double width, double height) {
      final thumbWidget = SizedBox(
        width: width,
        height: height,
        child: isVideo
            ? HoverScrubVideoThumbnail(
                attachment: attachment,
                width: width,
                height: height,
                fit: BoxFit.cover,
                onFailedChanged: onFailedChanged,
              )
            : OrbixaCachedImage(
                url: attachment.thumbnailUrl ?? attachment.mediaUrl,
                fallbackUrl: attachment.mediaUrl,
                width: width,
                height: height,
                fit: BoxFit.cover,
                onFailedChanged: onFailedChanged,
                errorWidget: Container(
                  width: width,
                  height: height,
                  color: colors.surfaceContainer,
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.broken_image_outlined,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
      );

      return Semantics(
        button: true,
        label: 'Open ${isVideo ? 'video' : 'image'} ${attachment.fullFilename}',
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Container(
              width: width,
              height: height,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                alignment: Alignment.bottomLeft,
                children: [
                  isDuplicate
                      ? Opacity(opacity: 0.42, child: thumbWidget)
                      : thumbWidget,
                  if (isDuplicate)
                    Positioned(
                      left: 8,
                      top: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'Duplicate',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  if (isVideo)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(6),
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
          ),
        ),
      );
    }

    final mediaBox = fullWidth
        ? LayoutBuilder(
            builder: (context, constraints) {
              final maxWidth =
                  constraints.maxWidth.isFinite && constraints.maxWidth > 0
                  ? constraints.maxWidth
                  : 320.0;
              final height = (maxWidth / aspectRatio).clamp(140.0, 420.0);
              return buildFrame(maxWidth, height);
            },
          )
        : buildFrame(size, (size / aspectRatio).clamp(72.0, size * 1.4));

    return SizedBox(
      width: fullWidth ? double.infinity : size,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          mediaBox,
          if (metaText.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              metaText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontSize: 12,
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
          if (otherThreadMatches.isNotEmpty) ...[
            const SizedBox(height: 3),
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () {
                showModalBottomSheet<void>(
                  context: context,
                  showDragHandle: true,
                  builder: (ctx) => SafeArea(
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                      children: [
                        Text(
                          'Visually Similar Media (${otherThreadMatches.length})',
                          style: Theme.of(ctx).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        ...otherThreadMatches.map(
                          (m) => ListTile(
                            leading: const Icon(Icons.link_rounded),
                            title: Text(m.threadTitle),
                            subtitle: Text(
                              '/${m.boardId}/ #${m.threadId} • Post #${m.postId}',
                            ),
                            onTap: () {
                              Navigator.pop(ctx);
                              final container = ProviderScope.containerOf(
                                context,
                              );
                              final boards =
                                  container
                                      .read(boardsProvider)
                                      .asData
                                      ?.value ??
                                  const <Board>[];
                              final targetBoard = boards.where(
                                (b) =>
                                    b.sourceId == m.sourceId &&
                                    b.boardId == m.boardId,
                              );
                              if (targetBoard.isNotEmpty) {
                                container
                                        .read(selectedBoardProvider.notifier)
                                        .state =
                                    targetBoard.first;
                              }
                              container
                                  .read(selectedThreadSummaryProvider.notifier)
                                  .state = Thread(
                                sourceId: m.sourceId,
                                boardId: m.boardId,
                                threadId: m.threadId,
                                subject: m.threadTitle,
                                replyCount: 0,
                                opPost: Post(
                                  sourceId: m.sourceId,
                                  boardId: m.boardId,
                                  threadId: m.threadId,
                                  postId: m.threadId,
                                  timestamp: DateTime.now(),
                                  isOp: true,
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.primaryContainer.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Seen in ${otherThreadMatches.length} other ${otherThreadMatches.length == 1 ? 'thread' : 'threads'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontSize: 10,
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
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

String _formatAgeShort(DateTime dt) {
  final diff = DateTime.now().difference(dt);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  return '${diff.inDays}d ago';
}

class _ArchiveProgressPill extends StatelessWidget {
  const _ArchiveProgressPill({
    required this.state,
    required this.onToggleCollapse,
    required this.onDismiss,
  });

  final ArchiveProgressState state;
  final VoidCallback onToggleCollapse;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hasError = state.errorMessage != null;
    final statusLabel = state.isRunning
        ? (state.total > 0
              ? 'Archiving ${state.completed}/${state.total}'
              : 'Archiving thread...')
        : (hasError ? 'Archive failed' : 'Thread archived');

    return Material(
      elevation: 4,
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: colors.outline),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (state.isRunning)
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  value: state.fraction,
                ),
              )
            else
              Icon(
                hasError
                    ? Icons.error_outline_rounded
                    : Icons.check_circle_outline_rounded,
                size: 16,
                color: hasError ? colors.error : colors.primary,
              ),
            if (!state.isCollapsed) ...[
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      statusLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      state.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontSize: 10.5,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            IconButton(
              icon: Icon(
                state.isCollapsed
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                size: 18,
              ),
              tooltip: state.isCollapsed
                  ? 'Expand archive status'
                  : 'Collapse archive status',
              onPressed: onToggleCollapse,
            ),
            if (!state.isRunning)
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 18),
                tooltip: 'Dismiss archive status',
                onPressed: onDismiss,
              ),
          ],
        ),
      ),
    );
  }
}

class _ThreadReadingControlsBar extends StatelessWidget {
  const _ThreadReadingControlsBar({
    required this.mediaOnly,
    required this.isolatedRootPostId,
    required this.onToggleMediaOnly,
    required this.onClearIsolatedChain,
  });

  final bool mediaOnly;
  final String? isolatedRootPostId;
  final VoidCallback onToggleMediaOnly;
  final VoidCallback onClearIsolatedChain;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      elevation: 3,
      color: colors.surface.withValues(alpha: 0.94),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: colors.outline.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            FilterChip(
              selected: mediaOnly,
              avatar: Icon(
                Icons.perm_media_outlined,
                size: 16,
                color: mediaOnly ? colors.primary : colors.onSurfaceVariant,
              ),
              label: const Text('Media only'),
              visualDensity: VisualDensity.compact,
              onSelected: (_) => onToggleMediaOnly(),
            ),
            if (isolatedRootPostId != null) ...[
              const SizedBox(width: 6),
              InputChip(
                selected: true,
                avatar: Icon(
                  Icons.account_tree_outlined,
                  size: 16,
                  color: colors.primary,
                ),
                label: Text('Chain #$isolatedRootPostId'),
                visualDensity: VisualDensity.compact,
                onDeleted: onClearIsolatedChain,
                deleteButtonTooltipMessage: 'Exit reply chain',
              ),
            ],
          ],
        ),
      ),
    );
  }
}
