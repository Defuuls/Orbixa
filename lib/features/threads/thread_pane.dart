import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/library_service.dart';
import '../../app/orbixa_icons.dart';
import '../../app/post_actions.dart';
import '../../app/providers.dart';
import '../../app/widgets/apple_status_bar_scroll.dart';
import '../../app/widgets/cache_status_banner.dart';
import '../../app/widgets/orbixa_refresh_indicator.dart';
import '../../app/widgets/orbixa_status_view.dart';
import '../../app/widgets/refresh_pill.dart';
import '../../core/errors/orbixa_error.dart';
import '../../platform/device_performance.dart';
import '../media/media_route.dart';
import 'post_preview.dart';
import 'post_reveal.dart';
import 'post_row.dart';
import 'pruned_thread_view.dart';
import 'seen_media.dart';
import 'thread_header.dart';
import 'thread_minimap_rail.dart';
import 'thread_pills.dart';
import 'thread_refresh.dart';
import 'thread_shortcuts.dart';
import 'thread_view.dart';

/// Shows the thread that was opened last, or a hint when there is none.
class SelectedThreadPane extends ConsumerWidget {
  const SelectedThreadPane({super.key, this.showTitle = true});

  /// Whether the title shows above the posts. The split-view column header
  /// already names the thread, so that layout leaves the title off.
  final bool showTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final thread = ref.watch(selectedThreadSummaryProvider);
    if (thread != null) {
      return ThreadPane(thread: thread, showTitle: showTitle);
    }
    return const OrbixaStatusView(
      icon: OrbixaIcons.forum,
      message: 'Select a thread from the catalog to read.',
    );
  }
}

/// Read-only thread reader with quote links, backlinks, inline media, archiving, and batch downloads.
///
/// Each thread gets its own state: showing another thread in the same place
/// starts over instead of carrying anything across.
class ThreadPane extends ConsumerStatefulWidget {
  ThreadPane({required this.thread, this.showTitle = true})
    : super(key: ValueKey('thread:${thread.scopedId}'));

  /// What is known about the thread before its posts load, at least its ids.
  final Thread thread;

  /// Whether the title shows above the posts. A phone page has it in its bar.
  final bool showTitle;

  @override
  ConsumerState<ThreadPane> createState() => _ThreadPaneState();
}

class _ThreadPaneState extends ConsumerState<ThreadPane> {
  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _postKeys = {};
  late final ThreadScrollPositionsNotifier _positions;
  bool _positionRestored = false;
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
  Timer? _autoRefreshTimer;
  bool _autoArchived = false;
  final Set<String> _failedThumbKeys = <String>{};
  int _thumbRetryGeneration = 0;
  double? _preJumpOffset;
  double? _resumeOffset;
  String? _resumePostId;

  /// The saved copy to show while the live thread loads. Read once per thread.
  late final Thread? _savedCopy;
  SeenMedia? _seenMedia;
  _ViewInputs? _viewInputs;
  ThreadView? _view;

  /// The posts listed now, which jumps and keyboard steps move through.
  List<Post> _visiblePosts = const [];

  ThreadKey get _key => threadKeyOf(widget.thread);

  @override
  void initState() {
    super.initState();
    final summary = widget.thread;
    _positions = ref.read(threadScrollPositionsProvider.notifier);
    _lastVisitPostId = ref
        .read(libraryServiceProvider)
        .lastReadPostId(summary.scopedId);
    _savedCopy = ref
        .read(boardThreadServiceProvider)
        .peekThread(summary.sourceId, summary.boardId, summary.threadId)
        ?.data;
    _syncAutoRefreshTimer(
      ref.read(threadAutoRefreshProvider) && !ref.read(offlineOnlyProvider),
    );
  }

  void _syncAutoRefreshTimer(bool enabled) {
    if (enabled && !ref.read(offlineOnlyProvider)) {
      _autoRefreshTimer ??= Timer.periodic(const Duration(seconds: 45), (_) {
        // Not while another tab, offline mode, or the media viewer covers the thread.
        if (mounted &&
            !ref.read(offlineOnlyProvider) &&
            TickerMode.valuesOf(context).enabled) {
          unawaited(_refreshActiveThread());
        }
      });
    } else {
      _autoRefreshTimer?.cancel();
      _autoRefreshTimer = null;
    }
  }

  void _reportThumbFailure(Attachment attachment, bool failed) {
    final key = attachmentKey(attachment);
    final changed = failed
        ? _failedThumbKeys.add(key)
        : _failedThumbKeys.remove(key);
    if (!changed || !mounted) return;
    // A picture with a blank address fails while the list is being built.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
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
      final pending = ref.refresh(threadProvider(_key).future);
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

  void _saveScrollOffset() {
    if (!_scrollController.hasClients) return;
    _positions.saveOffset(widget.thread.scopedId, _scrollController.offset);
  }

  /// Layout can end a scroll while the tree is building. Save after that frame.
  void _saveScrollOffsetAfterFrame() {
    if (!_scrollController.hasClients) return;
    final offset = _scrollController.offset;
    final scopedId = widget.thread.scopedId;
    scheduleMicrotask(() {
      if (!mounted) return;
      _positions.saveOffset(scopedId, offset);
      if (_continueTargetIsVisible()) {
        setState(() {
          _resumeOffset = null;
          _resumePostId = null;
        });
      }
    });
  }

  /// Leaving in the middle of a scroll still remembers the position. It is
  /// saved a moment later, because a provider can't change during a build.
  @override
  void deactivate() {
    if (_scrollController.hasClients) {
      final offset = _scrollController.offset;
      scheduleMicrotask(
        () => _positions.saveOffset(widget.thread.scopedId, offset),
      );
    }
    super.deactivate();
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = null;
    _scrollController.dispose();
    _freeze.dispose();
    super.dispose();
  }

  GlobalKey _keyForPost(Post post) {
    return _postKeys.putIfAbsent(post.scopedId, GlobalKey.new);
  }

  int _jumpEpoch = 0;

  /// Keeps the posts on screen as they were while a jump looks for its post.
  final SnapshotController _freeze = SnapshotController();

  /// Scrolls to a listed post. Does nothing when the post isn't listed.
  Future<void> _jumpToPost(String postId) async {
    final epoch = ++_jumpEpoch;
    _freeze.allowSnapshotting = false;
    final posts = _visiblePosts;
    final targetIndex = posts.indexWhere((p) => p.postId == postId);
    if (targetIndex < 0) return;

    final targetPost = posts[targetIndex];
    final key = _keyForPost(targetPost);
    final jumpContext = key.currentContext;
    if (jumpContext != null && jumpContext.mounted) {
      try {
        await Scrollable.ensureVisible(
          jumpContext,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          alignment: 0.12,
        );
      } catch (_) {
        return;
      }
      if (mounted && epoch == _jumpEpoch) {
        _saveScrollOffset();
      }
      return;
    }

    if (!_scrollController.hasClients) return;
    final found = await revealRow(
      controller: _scrollController,
      freeze: _freeze,
      rowCount: posts.length,
      target: targetIndex,
      contextOf: (index) => _postKeys[posts[index].scopedId]?.currentContext,
      isCancelled: () => !mounted || epoch != _jumpEpoch,
    );
    if (found) _saveScrollOffset();
  }

  /// Opens the viewer on [attachment], or on the first one without it.
  Future<void> _openMediaViewer(Thread thread, Attachment? attachment) async {
    final attachments = _visiblePosts.expand((p) => p.attachments).toList();
    if (attachments.isEmpty) return;
    final wanted = attachment == null ? null : attachmentKey(attachment);
    final found = attachments.indexWhere((a) => attachmentKey(a) == wanted);
    final index = found < 0 ? 0 : found;
    Attachment? lastViewed;
    await openOrbixaMedia(
      context,
      sourceId: thread.sourceId,
      boardId: thread.boardId,
      threadId: thread.threadId,
      attachmentId: attachments[index].attachmentId,
      attachments: attachments,
      initialIndex: index,
      onAttachmentChanged: (attachment) {
        lastViewed = attachment;
        if (mounted) unawaited(_jumpToPost(attachment.postId));
      },
    );
    final last = lastViewed;
    if (!mounted || last == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_jumpToPost(last.postId));
    });
  }

  void _previewPost(Thread thread, Post post) {
    showPostPreview(
      context,
      post: post,
      postById: _view?.postById ?? const {},
      highlightKeywords: ref.read(highlightedKeywordsProvider),
      thumbnailGeneration: _thumbRetryGeneration,
      onJump: (post) => _jumpToPost(post.postId),
      onOpenMedia: (attachment) =>
          unawaited(_openMediaViewer(thread, attachment)),
      onThumbnailFailed: _reportThumbFailure,
    );
  }

  void _stepFocus(int delta) {
    if (isTyping() || _visiblePosts.isEmpty) return;
    final last = _visiblePosts.length - 1;
    final next = _focusedPostIndex < 0
        ? (delta > 0 ? 0 : last)
        : (_focusedPostIndex + delta).clamp(0, last);
    setState(() => _focusedPostIndex = next);
    unawaited(_jumpToPost(_visiblePosts[next].postId));
  }

  /// Opens the first attachment of the focused post, or of the thread.
  void _openFocusedMedia(Thread thread) {
    if (isTyping()) return;
    final focused = _visiblePosts.elementAtOrNull(
      _focusedPostIndex < 0 ? _visiblePosts.length : _focusedPostIndex,
    );
    unawaited(_openMediaViewer(thread, focused?.attachments.firstOrNull));
  }

  /// True when the post Continue would open is already on screen.
  bool _continueTargetIsVisible() {
    final postId = _resumePostId;
    if (postId != null) {
      final post = _visiblePosts.where((p) => p.postId == postId).firstOrNull;
      final box = post == null
          ? null
          : _postKeys[post.scopedId]?.currentContext?.findRenderObject();
      if (box is RenderBox && box.hasSize && box.attached) {
        final top = box.localToGlobal(Offset.zero).dy;
        final bottom = top + box.size.height;
        final screen = MediaQuery.sizeOf(context).height;
        if (bottom > 80 && top < screen - 80) return true;
      }
    }
    final resumeOffset = _resumeOffset;
    return resumeOffset != null &&
        _scrollController.hasClients &&
        _scrollController.offset >= resumeOffset - 80;
  }

  void _scrollTo(double offset) {
    if (!_scrollController.hasClients) return;
    final target = offset.clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      _scrollController.jumpTo(target);
      return;
    }
    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  void _openSavedCopy(Thread thread, String label) {
    setState(() {
      _overrideThread = thread;
      _overrideBannerLabel = label;
    });
  }

  void _checkLive() {
    setState(() {
      _overrideThread = null;
      _overrideBannerLabel = null;
    });
    unawaited(_refreshActiveThread());
  }

  void _showNewReplies() {
    final firstNewPostId = _firstNewPostId;
    if (firstNewPostId == null) return;
    _preJumpOffset = _scrollController.hasClients
        ? _scrollController.offset
        : 0.0;
    _applyPendingReplies();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_jumpToPost(firstNewPostId));
    });
  }

  /// Works out the thread again only when something it depends on changed, so
  /// redrawing the page stays cheap.
  ThreadView _viewOf(Thread thread) {
    final seenMedia = _seenMedia = SeenMedia.reuse(
      _seenMedia,
      ref.watch(databaseProvider),
      thread,
    );
    final inputs = (
      thread: thread,
      seenMedia: seenMedia,
      mutedKeywords: ref.watch(mutedKeywordsProvider),
      filterRules: ref.watch(filterRulesProvider),
      dimDuplicates: ref.watch(dimDuplicatesInThreadProvider),
    );
    final current = _view;
    if (current != null && inputs == _viewInputs) return current;
    _viewInputs = inputs;
    return _view = ThreadView(
      thread: thread,
      mutedKeywords: inputs.mutedKeywords,
      filterRules: inputs.filterRules,
      dimDuplicates: inputs.dimDuplicates,
      hashOf: seenMedia.hashOf,
    );
  }

  @override
  Widget build(BuildContext context) {
    final threadAsync = ref.watch(threadProvider(_key));
    final summary = widget.thread;
    ref.listen<bool>(threadAutoRefreshProvider, (_, next) {
      _syncAutoRefreshTimer(next && !ref.read(offlineOnlyProvider));
    });
    ref.listen<bool>(offlineOnlyProvider, (_, offline) {
      _syncAutoRefreshTimer(!offline && ref.read(threadAutoRefreshProvider));
    });
    ref.listen<int>(threadCommandTickProvider, (_, _) {
      switch (ref.read(threadCommandProvider)) {
        case 'mediaOnly':
          setState(() => _mediaOnlyFilter = !_mediaOnlyFilter);
        case 'jumpTop':
          _scrollTo(0);
        case 'jumpBottom':
          _scrollTo(double.infinity);
        case 'nextMedia':
          _openFocusedMedia(widget.thread);
      }
    });
    ref.listen<int>(threadHeaderTapProvider, (_, _) {
      final back = _preJumpOffset;
      if (back != null) {
        _preJumpOffset = null;
        _scrollTo(back);
      } else {
        _scrollTo(0);
      }
    });

    final cachedThread = _savedCopy;
    final paintedThreadAsync = paintCachedWhileLoading(
      threadAsync,
      cachedThread,
    );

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
        if (_newRepliesCount == 0) {
          _firstNewPostId = diff.newPosts.first.postId;
        }
        _pendingLiveThread = liveThread;
        _newRepliesCount = diff.newReplyCount;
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

    if (_overrideThread != null) {
      return _buildThread(_overrideThread!);
    }

    return viewThreadAsync.when(
      skipLoadingOnReload:
          viewThreadAsync.retrying || (_holdUntilApply && _heldThread != null),
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) {
        final userError = describeOrbixaError(err, resource: 'thread');
        if (userError.kind == OrbixaErrorKind.notFound) {
          return PrunedThreadView(
            summary: summary,
            error: userError,
            onOpen: _openSavedCopy,
          );
        }
        return OrbixaStatusView(
          icon: userError.kind == OrbixaErrorKind.rateLimited
              ? OrbixaIcons.hourglass
              : OrbixaIcons.cloudOff,
          title: userError.title,
          message: userError.message,
          actionLabel: userError.canRetry ? 'Retry' : null,
          onAction: userError.canRetry
              ? () => ref.invalidate(threadProvider(_key))
              : null,
        );
      },
      data: (thread) {
        if (thread == null) {
          return OrbixaStatusView(
            icon: OrbixaIcons.searchOff,
            message: 'Thread not found.',
            actionLabel: 'Retry',
            onAction: () => ref.invalidate(threadProvider(_key)),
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
        return _buildThread(thread, cacheNotice: notice);
      },
    );
  }

  /// Restores the reading position and counts posts added since the last
  /// build.
  void _trackThread(Thread thread) {
    if (!_positionRestored) {
      _positionRestored = true;
      final savedOffset = _positions.getOffset(thread.scopedId);
      final fromSavedOrHistory = ref.read(
        threadResumedFromSavedOrHistoryProvider,
      );
      if (fromSavedOrHistory) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            ref.read(threadResumedFromSavedOrHistoryProvider.notifier).state =
                false;
          }
        });
      }
      if (fromSavedOrHistory && savedOffset > 120) {
        _resumeOffset = savedOffset;
        _resumePostId = _lastVisitPostId;
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_scrollController.hasClients) return;
          final position = _scrollController.position;
          final target = savedOffset.clamp(0.0, position.maxScrollExtent);
          if (target != position.pixels) _scrollController.jumpTo(target);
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
  }

  /// Archives a long favorite once, when the reader turned that on.
  void _autoArchive(Thread thread) {
    if (!ref.watch(autoArchiveWatchedProvider) ||
        thread.posts.length < 150 ||
        _autoArchived) {
      return;
    }
    final isFavorited = ref
        .watch(favoritesListProvider)
        .any((f) => f.id == thread.scopedId);
    final isArchived = ref
        .watch(archiveSnapshotsProvider)
        .any(
          (s) =>
              s.sourceId == thread.sourceId &&
              s.boardId == thread.boardId &&
              s.threadId == thread.threadId,
        );
    if (!isFavorited || isArchived) return;
    _autoArchived = true;
    Future.microtask(() {
      if (mounted) _archive(thread);
    });
  }

  void _archive(Thread thread) => unawaited(
    ref.read(archiveProgressProvider.notifier).archiveThread(thread),
  );

  Widget _buildThread(Thread thread, {CacheNotice? cacheNotice}) {
    _trackThread(thread);
    _autoArchive(thread);
    final view = _viewOf(thread);
    final posts = _visiblePosts = view.visiblePosts(
      showHidden: _showMutedPosts,
      chainRootPostId: _isolatedRootPostId,
      mediaOnly: _mediaOnlyFilter,
    );
    final attachments = posts.expand((p) => p.attachments).toList();
    final hiddenCount = view.hiddenPostIds.length;
    final keys = ref.watch(customKeybindingsProvider);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        shortcutFor(keys, 'nextPost', LogicalKeyboardKey.keyJ): () =>
            _stepFocus(1),
        shortcutFor(keys, 'prevPost', LogicalKeyboardKey.keyK): () =>
            _stepFocus(-1),
        shortcutFor(keys, 'previewMedia', LogicalKeyboardKey.space): () =>
            _openFocusedMedia(thread),
        shortcutFor(keys, 'pinMedia', LogicalKeyboardKey.keyP): () {
          if (attachments.isEmpty) return;
          ref.read(pinnedMediaProvider.notifier).state = attachments.first;
        },
        shortcutFor(keys, 'archiveThread', LogicalKeyboardKey.keyA): () =>
            _archive(thread),
        shortcutFor(keys, 'bookmarkThread', LogicalKeyboardKey.keyB): () =>
            toggleBookmark(context, ref, thread),
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_isolatedRootPostId != null || _mediaOnlyFilter) {
            final exitRoot = _isolatedRootPostId;
            setState(() {
              _isolatedRootPostId = null;
              _mediaOnlyFilter = false;
            });
            if (exitRoot != null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _jumpToPost(exitRoot);
              });
            }
            return;
          }
          if (Navigator.canPop(context)) {
            Navigator.pop(context);
          } else {
            ref.read(selectedThreadSummaryProvider.notifier).state = null;
          }
        },
      },
      child: Focus(
        autofocus: true,
        child: Column(
          children: [
            if (_overrideBannerLabel != null)
              CacheStatusBanner(
                icon: OrbixaIcons.historyOff,
                message: _overrideBannerLabel!,
                actionLabel: 'Check Live',
                onAction: _checkLive,
              )
            else if (cacheNotice != null)
              CacheStatusBanner.fromNotice(
                notice: cacheNotice,
                resourceLabel: 'thread',
                onRetry: () => unawaited(_refreshActiveThread()),
              ),
            ThreadHeader(
              thread: thread,
              attachments: attachments,
              cacheNotice: cacheNotice,
              isSavedCopy: _overrideThread != null,
              onRefresh: () => unawaited(_refreshActiveThread()),
              onScrollTo: _scrollTo,
              mediaOnly: _mediaOnlyFilter,
              onToggleMediaOnly: () =>
                  setState(() => _mediaOnlyFilter = !_mediaOnlyFilter),
              newReplyCount: _firstNewPostId == null ? 0 : _newRepliesCount,
              onShowNewReplies: _showNewReplies,
              onRetryPictures: _retryAllFailedThumbs,
              showTitle: widget.showTitle,
            ),
            if (_isolatedRootPostId case final rootPostId?)
              ReplyChainBar(
                rootPostId: rootPostId,
                onExit: () {
                  setState(() => _isolatedRootPostId = null);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _jumpToPost(rootPostId);
                  });
                },
              ),
            if (hiddenCount > 0)
              HiddenPostsBar(
                count: hiddenCount,
                hiddenByRule: view.hiddenByRule,
                isShowing: _showMutedPosts,
                onToggle: () =>
                    setState(() => _showMutedPosts = !_showMutedPosts),
              ),
            if (_failedThumbKeys.isNotEmpty)
              CacheStatusBanner(
                icon: OrbixaIcons.brokenImage,
                message:
                    '${_failedThumbKeys.length} ${_failedThumbKeys.length == 1 ? 'thumb' : 'thumbs'} failed',
                actionLabel: 'Retry all',
                onAction: _retryAllFailedThumbs,
              ),
            if (_resumeOffset != null || _resumePostId != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Center(
                  child: RefreshPill(
                    icon: OrbixaIcons.arrowDown,
                    label: _resumePostId == null
                        ? 'Continue'
                        : 'Continue at No.$_resumePostId',
                    onPressed: () {
                      final postId = _resumePostId;
                      final resumeOffset = _resumeOffset;
                      setState(() {
                        _resumeOffset = null;
                        _resumePostId = null;
                      });
                      if (postId != null) {
                        unawaited(_jumpToPost(postId));
                      } else if (resumeOffset != null) {
                        _scrollTo(resumeOffset);
                      }
                    },
                  ),
                ),
              ),
            Expanded(
              child: posts.isEmpty && hiddenCount > 0
                  ? OrbixaStatusView(
                      icon: OrbixaIcons.visibilityOff,
                      message:
                          'All posts in this thread are hidden by your active filters.',
                      actionLabel: 'Show Hidden Posts',
                      onAction: () => setState(() => _showMutedPosts = true),
                    )
                  : _buildPosts(view, posts, attachments.length),
            ),
          ],
        ),
      ),
    );
  }

  /// The list of posts with the media rail and the floating controls.
  Widget _buildPosts(ThreadView view, List<Post> posts, int mediaCount) {
    final showRail = posts.length >= 2 && mediaCount > 0;
    final seenTips = ref.watch(seenCoachMarksProvider);
    final showRailTip =
        MediaQuery.sizeOf(context).width >= 700 &&
        mediaCount > 0 &&
        !seenTips.contains('thread_minimap');
    final archiveProgress = ref.watch(archiveProgressProvider);

    return Stack(
      children: [
        Row(
          children: [
            Expanded(
              child: NotificationListener<ScrollEndNotification>(
                onNotification: (_) {
                  _saveScrollOffsetAfterFrame();
                  return false;
                },
                child: AppleStatusBarScroll(
                  controller: _scrollController,
                  child: SnapshotWidget(
                    controller: _freeze,
                    mode: SnapshotMode.permissive,
                    child: OrbixaRefreshIndicator(
                      onRefresh: _refreshActiveThread,
                      child: _buildList(
                        view,
                        posts,
                        mediaCount,
                        showRail,
                        bottomGap: archiveProgress == null ? 12 : 76,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (showRail)
              ThreadMinimapRail(
                posts: posts,
                onJumpToPostIndex: (index) {
                  if (index < 0 || index >= posts.length) return;
                  _jumpToPost(posts[index].postId);
                },
              ),
          ],
        ),
        if (showRailTip)
          Positioned(
            top: 8,
            right: 32,
            child: MediaRailTip(
              onDismiss: () => ref.read(seenCoachMarksProvider.notifier).state =
                  [...seenTips, 'thread_minimap'],
            ),
          ),
        if (archiveProgress != null)
          Positioned(
            right: showRail ? 32 : 14,
            bottom: 14 + MediaQuery.paddingOf(context).bottom,
            child: ArchiveProgressPill(
              state: archiveProgress,
              onToggleCollapse: () =>
                  ref.read(archiveProgressProvider.notifier).toggleCollapsed(),
              onDismiss: () =>
                  ref.read(archiveProgressProvider.notifier).dismiss(),
            ),
          ),
      ],
    );
  }

  Widget _buildList(
    ThreadView view,
    List<Post> posts,
    int mediaCount,
    bool showRail, {
    required double bottomGap,
  }) {
    final highlightedKeywords = ref.watch(highlightedKeywordsProvider);
    final thread = view.thread;
    final links = ref.watch(threadLinksProvider);
    final isBookmarked = ref
        .watch(favoritesListProvider)
        .any((f) => f.id == thread.scopedId);
    final newPostId =
        firstPostIdAfter(thread.posts, _lastVisitPostId) ?? _firstNewPostId;
    final actions = PostRowActions(
      onPreview: (post) => _previewPost(thread, post),
      onJump: (post) => unawaited(_jumpToPost(post.postId)),
      onOpenMedia: (attachment) =>
          unawaited(_openMediaViewer(thread, attachment)),
      onThumbnailFailed: _reportThumbFailure,
      onToggleChain: (post) => setState(() {
        _isolatedRootPostId = _isolatedRootPostId == post.postId
            ? null
            : post.postId;
      }),
      onToggleBookmark: () => toggleBookmark(context, ref, thread),
      onShare: links.of(thread) == null
          ? null
          : (post) =>
                sharePostLink(context, ref, links.of(thread, post: post)!),
      onDownload: (post) {
        final svc = ref.read(downloadServiceProvider);
        var queued = 0;
        for (final attachment in post.attachments) {
          svc.enqueue(attachment);
          queued += 1;
        }
        ref.read(downloadsListProvider.notifier).state = svc.getQueue();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text(
              queued == 1
                  ? 'Queued ${post.attachments.single.fullFilename}'
                  : 'Queued $queued attachments',
            ),
          ),
        );
      },
    );

    return ListView.separated(
      controller: _scrollController,
      cacheExtent: DevicePerformance.current.scrollCacheExtent,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        0,
        0,
        showRail ? 4 : 0,
        bottomGap + MediaQuery.paddingOf(context).bottom,
      ),
      itemCount: posts.length,
      separatorBuilder: (_, _) => const Divider(height: 1, thickness: 1),
      itemBuilder: (context, index) {
        final post = posts[index];
        final row = PostRow(
          key: _keyForPost(post),
          post: post,
          view: view,
          seenMedia: _seenMedia!,
          mediaCount: mediaCount,
          highlightedKeywords: highlightedKeywords,
          thumbnailGeneration: _thumbRetryGeneration,
          isFocused: index == _focusedPostIndex,
          isChainRoot: post.postId == _isolatedRootPostId,
          showChainLine: index < posts.length - 1,
          isBookmarked: isBookmarked,
          showOpSubject: widget.showTitle,
          actions: actions,
        );
        if (post.postId != newPostId) return row;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [const NewSinceLastVisit(), row],
        );
      },
    );
  }
}

/// What a [ThreadView] was worked out from.
typedef _ViewInputs = ({
  Thread thread,
  SeenMedia seenMedia,
  List<String> mutedKeywords,
  List<FilterRuleRecord> filterRules,
  bool dimDuplicates,
});
