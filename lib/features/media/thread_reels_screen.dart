import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../../app/providers.dart';
import '../../app/theme.dart';
import 'media_viewer_screen.dart';
import 'orbixa_cached_image.dart';
import 'orbixa_video_player.dart';

/// Instagram Reels-style vertical immersive feed of threads per board.
///
/// Swipe vertically to move between threads on the selected board;
/// swipe horizontally within a thread to browse its media attachments.
class ThreadReelsScreen extends ConsumerStatefulWidget {
  const ThreadReelsScreen({
    super.key,
    required this.board,
    required this.threads,
    this.initialIndex = 0,
    this.onOpenThread,
    this.embedded = false,
    this.isActive = true,
  });

  final Board board;
  final List<Thread> threads;
  final int initialIndex;
  final void Function(Thread thread)? onOpenThread;
  final bool embedded;
  final bool isActive;

  @override
  ConsumerState<ThreadReelsScreen> createState() => _ThreadReelsScreenState();
}

class _ThreadReelsScreenState extends ConsumerState<ThreadReelsScreen> {
  late final PageController _verticalController;
  late int _currentThreadIndex;

  @override
  void initState() {
    super.initState();
    _currentThreadIndex = widget.threads.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, widget.threads.length - 1);
    _verticalController = PageController(initialPage: _currentThreadIndex);
    _prewarmUpcoming(_currentThreadIndex);
  }

  void _prewarmUpcoming(int index) {
    for (var offset = 1; offset <= 2; offset++) {
      final target = index + offset;
      if (target >= widget.threads.length) break;
      final t = widget.threads[target];
      for (final att in t.opPost.attachments) {
        if (att.mediaKind == MediaKind.video) {
          OrbixaVideoPlayer.prewarm(att.mediaUrl);
        }
      }
    }
  }

  @override
  void dispose() {
    _verticalController.dispose();
    super.dispose();
  }

  void _stepThread(int delta) {
    final next = _currentThreadIndex + delta;
    if (next < 0 || next >= widget.threads.length) return;
    _verticalController.animateToPage(
      next,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.threads.isEmpty) {
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          automaticallyImplyLeading: !widget.embedded,
          title: Text('/${widget.board.boardId}/ Reels'),
        ),
        body: const Center(child: Text('No threads available on this board.')),
      );
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _stepThread(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _stepThread(-1),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          extendBodyBehindAppBar: true,
          appBar: AppBar(
            automaticallyImplyLeading: !widget.embedded,
            backgroundColor: Colors.black.withValues(alpha: 0.45),
            title: Text(
              '/${widget.board.boardId}/ • ${_currentThreadIndex + 1}/${widget.threads.length}',
            ),
          ),
          body: PageView.builder(
            controller: _verticalController,
            scrollDirection: Axis.vertical,
            allowImplicitScrolling: true,
            itemCount: widget.threads.length,
            onPageChanged: (idx) {
              setState(() => _currentThreadIndex = idx);
              _prewarmUpcoming(idx);
            },
            itemBuilder: (context, index) {
              final thread = widget.threads[index];
              return _ReelThreadPage(
                key: ValueKey(thread.scopedId),
                thread: thread,
                isActive: widget.isActive && index == _currentThreadIndex,
                onOpenThread: widget.onOpenThread == null
                    ? null
                    : () {
                        if (!widget.embedded) {
                          Navigator.of(context).pop();
                        }
                        widget.onOpenThread!(thread);
                      },
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ReelThreadPage extends ConsumerStatefulWidget {
  const _ReelThreadPage({
    super.key,
    required this.thread,
    required this.isActive,
    this.onOpenThread,
  });

  final Thread thread;
  final bool isActive;
  final VoidCallback? onOpenThread;

  @override
  ConsumerState<_ReelThreadPage> createState() => _ReelThreadPageState();
}

class _ReelThreadPageState extends ConsumerState<_ReelThreadPage> {
  final PageController _mediaController = PageController();
  int _mediaIndex = 0;
  bool _expandedCaption = false;
  Thread? _hydratedThread;

  @override
  void initState() {
    super.initState();
    _hydrateThread();
  }

  Future<void> _hydrateThread() async {
    if (widget.thread.posts.isNotEmpty) return;
    final source = ref.read(selectedSourceProvider);
    final board = ref.read(selectedBoardProvider);
    if (source == null || board == null) return;
    try {
      final loaded = await ref
          .read(boardThreadServiceProvider)
          .loadThread(source, board, widget.thread.threadId);
      if (mounted) {
        setState(() => _hydratedThread = loaded);
      }
    } catch (_) {
      // Fall back to OP post metadata already present in catalog summary.
    }
  }

  @override
  void dispose() {
    _mediaController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = _hydratedThread ?? widget.thread;
    final List<Attachment> attachments = active.posts.isNotEmpty
        ? active.posts.expand((p) => p.attachments).toList()
        : active.opPost.attachments;

    final clampedMediaIndex = attachments.isEmpty
        ? 0
        : _mediaIndex.clamp(0, attachments.length - 1);
    final currentAttachment = attachments.isNotEmpty
        ? attachments[clampedMediaIndex]
        : null;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Background Media Carousel (Horizontal Swipe)
        if (attachments.isEmpty)
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [OrbixaTheme.plumCard, OrbixaTheme.deepVoid],
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Center(
              child: Text(
                widget.thread.opPost.commentText.isNotEmpty
                    ? widget.thread.opPost.commentText
                    : widget.thread.displayTitle,
                maxLines: 10,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: OrbixaTheme.starlightText,
                  height: 1.45,
                ),
              ),
            ),
          )
        else
          PageView.builder(
            controller: _mediaController,
            allowImplicitScrolling: true,
            itemCount: attachments.length,
            onPageChanged: (idx) => setState(() => _mediaIndex = idx),
            itemBuilder: (context, idx) {
              final att = attachments[idx];
              if (att.mediaKind == MediaKind.video) {
                return OrbixaVideoPlayer(
                  attachment: att,
                  autoPlay: widget.isActive && idx == _mediaIndex,
                );
              }
              return OrbixaCachedImage(
                url: att.mediaUrl,
                fit: BoxFit.contain,
                errorWidget: const Center(
                  child: Icon(
                    Icons.broken_image_outlined,
                    size: 64,
                    color: Colors.white54,
                  ),
                ),
              );
            },
          ),

        // Bottom gradient scrim for readability
        IgnorePointer(
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.35),
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.85),
                ],
                stops: const [0.0, 0.45, 1.0],
              ),
            ),
          ),
        ),

        // Horizontal media counter pill
        if (attachments.length > 1)
          Positioned(
            top: MediaQuery.of(context).padding.top + 56,
            right: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                '${_mediaIndex + 1} / ${attachments.length}',
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
          ),

        // Bottom-left Thread Metadata & Caption
        Positioned(
          left: 16,
          right: 84,
          bottom: 24,
          child: GestureDetector(
            onTap: () => setState(() => _expandedCaption = !_expandedCaption),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: OrbixaTheme.celestialGold.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: OrbixaTheme.celestialGold.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Text(
                    '/${widget.thread.boardId}/ • #${widget.thread.threadId}',
                    style: const TextStyle(
                      color: OrbixaTheme.celestialGold,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  widget.thread.displayTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (widget.thread.opPost.commentText.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    widget.thread.opPost.commentText,
                    maxLines: _expandedCaption ? 8 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ],
              ],
            ),
          ),
        ),

        // Right-side Reels Action Rail
        Positioned(
          right: 12,
          bottom: 28,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _RailAction(
                icon: Icons.forum_rounded,
                label: '${widget.thread.replyCount}',
                onTap: () {
                  ref.read(selectedThreadSummaryProvider.notifier).state =
                      widget.thread;
                  widget.onOpenThread?.call();
                },
              ),
              const SizedBox(height: 16),
              Builder(
                builder: (context) {
                  final isSaved = ref
                      .watch(favoritesListProvider)
                      .any((f) => f.id == widget.thread.scopedId);
                  return _RailAction(
                    icon: isSaved
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_add_outlined,
                    label: isSaved ? 'Saved' : 'Save',
                    onTap: () {
                      final db = ref.read(databaseProvider);
                      if (isSaved) {
                        db.removeFavorite(widget.thread.scopedId);
                      } else {
                        db.upsertFavorite(
                          Favorite(
                            id: widget.thread.scopedId,
                            kind: FavoriteKind.thread,
                            sourceId: widget.thread.sourceId,
                            boardId: widget.thread.boardId,
                            threadId: widget.thread.threadId,
                            title: widget.thread.displayTitle,
                            subtitle: '/${widget.thread.boardId}/',
                            createdAt: DateTime.now(),
                          ),
                        );
                      }
                      ref.read(favoritesListProvider.notifier).state = db
                          .getFavorites();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            isSaved
                                ? 'Removed from Favorites'
                                : 'Saved to Favorites',
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
              const SizedBox(height: 16),
              _RailAction(
                icon: Icons.archive_outlined,
                label: 'Archive',
                onTap: () async {
                  final svc = ref.read(archiveServiceProvider);
                  await svc.preserveThread(widget.thread);
                  ref.read(archiveSnapshotsProvider.notifier).state = svc
                      .getLocalSnapshots();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Thread snapshot saved')),
                    );
                  }
                },
              ),
              if (currentAttachment != null) ...[
                const SizedBox(height: 16),
                _RailAction(
                  icon: Icons.download_rounded,
                  label: 'Get',
                  onTap: () async {
                    final svc = ref.read(downloadServiceProvider);
                    final item = svc.enqueue(currentAttachment);
                    ref.read(downloadsListProvider.notifier).state = svc
                        .getQueue();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Queued ${item.filename}')),
                      );
                    }
                    await svc.processDownload(item);
                    ref.read(downloadsListProvider.notifier).state = svc
                        .getQueue();
                  },
                ),
                const SizedBox(height: 16),
                _RailAction(
                  icon: Icons.fullscreen_rounded,
                  label: 'Zoom',
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => MediaViewerScreen(
                          attachments: attachments,
                          initialIndex: _mediaIndex,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _RailAction extends StatelessWidget {
  const _RailAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.45),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white24),
            ),
            child: Icon(icon, color: Colors.white, size: 22),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(color: Colors.white, fontSize: 11),
          ),
        ],
      ),
    );
  }
}
