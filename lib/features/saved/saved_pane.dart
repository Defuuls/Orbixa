import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/format.dart';
import '../../app/library_service.dart';
import '../../app/orbixa_icons.dart';
import '../../app/post_actions.dart';
import '../../app/providers.dart';
import '../../app/widgets/orbixa_status_view.dart';
import '../../app/widgets/orbixa_tab_strip.dart';
import '../../app/widgets/thread_tile.dart';

enum _SavedPart { bookmarks, history }

/// Bookmarked threads and the threads that were read.
class SavedPane extends ConsumerStatefulWidget {
  const SavedPane({super.key, this.onThreadSelected});

  /// Called after a thread was opened.
  final VoidCallback? onThreadSelected;

  @override
  ConsumerState<SavedPane> createState() => _SavedPaneState();
}

class _SavedPaneState extends ConsumerState<SavedPane> {
  _SavedPart _open = _SavedPart.bookmarks;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      OrbixaTabStrip(
        tabs: const {
          _SavedPart.bookmarks: 'Bookmarks',
          _SavedPart.history: 'History',
        },
        selected: _open,
        onSelected: (part) => setState(() => _open = part),
      ),
      const Divider(height: 1, thickness: 1),
      Expanded(
        child: switch (_open) {
          _SavedPart.bookmarks => _buildBookmarks(),
          _SavedPart.history => _buildHistory(),
        },
      ),
    ],
  );

  Widget _buildBookmarks() {
    final threads = [
      for (final favorite in ref.watch(favoritesListProvider))
        if (favorite.kind == FavoriteKind.thread && favorite.threadId != null)
          favorite,
    ];
    if (threads.isEmpty) {
      return const OrbixaStatusView(
        icon: OrbixaIcons.bookmark,
        title: 'No bookmarks yet',
        message: 'Bookmark a thread to find it here again.',
      );
    }
    return _list(
      key: const PageStorageKey('saved_bookmarks'),
      count: threads.length,
      row: (index) {
        final saved = threads[index];
        final colors = Theme.of(context).colorScheme;
        return Dismissible(
          key: ValueKey('bookmark:${saved.id}'),
          direction: DismissDirection.endToStart,
          background: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            color: colors.errorContainer,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  OrbixaIcons.bookmarkRemove,
                  color: colors.onErrorContainer,
                ),
                const SizedBox(width: 6),
                Text(
                  'Remove',
                  style: TextStyle(
                    color: colors.onErrorContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          onDismissed: (_) => removeBookmark(context, ref, saved),
          child: Builder(
            builder: (context) {
              final unread = _unreadReplyCount(
                sourceId: saved.sourceId,
                boardId: saved.boardId,
                threadId: saved.threadId!,
              );
              final detail = unread > 0
                  ? '/${saved.boardId}/ · Saved ${formatAge(saved.createdAt)} · $unread new'
                  : '/${saved.boardId}/ · Saved ${formatAge(saved.createdAt)}';
              return ThreadTile(
                sourceId: saved.sourceId,
                boardId: saved.boardId,
                title: saved.title,
                detail: detail,
                thumbnailUrl: saved.thumbnailUrl,
                action: IconButton(
                  tooltip: 'Remove bookmark',
                  icon: Icon(
                    OrbixaIcons.bookmarkFilled,
                    size: 20,
                    color: colors.primary,
                  ),
                  onPressed: () => removeBookmark(context, ref, saved),
                ),
                onTap: () => _openThread(
                  sourceId: saved.sourceId,
                  boardId: saved.boardId,
                  threadId: saved.threadId!,
                  title: saved.title,
                  timestamp: saved.createdAt,
                ),
              );
            },
          ),
        );
      },
    );
  }

  int _unreadReplyCount({
    required String sourceId,
    required String boardId,
    required String threadId,
  }) {
    final db = ref.read(databaseProvider);
    final cached = db.getCachedThread(sourceId, boardId, threadId);
    if (cached == null || cached.posts.isEmpty) return 0;
    final scopedId = '$sourceId:$boardId:$threadId';
    final lastRead = ref.read(libraryServiceProvider).lastReadPostId(scopedId);
    if (lastRead == null || lastRead.isEmpty) return 0;
    final idx = cached.posts.indexWhere((p) => p.postId == lastRead);
    if (idx < 0 || idx >= cached.posts.length - 1) return 0;
    return cached.posts.length - 1 - idx;
  }

  Future<void> _confirmClearHistory() async {
    final count = ref.read(historyProvider).length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear History?'),
        content: Text(
          count == 1
              ? 'This removes 1 thread from your reading history. Bookmarks and saved downloads stay.'
              : 'This removes $count threads from your reading history. Bookmarks and saved downloads stay.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear History'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      ref.read(libraryServiceProvider).clearHistoryAndSearch();
    }
  }

  Widget _buildHistory() {
    final threads = ref.watch(historyProvider);
    if (threads.isEmpty) {
      return const OrbixaStatusView(
        icon: OrbixaIcons.history,
        title: 'No history yet',
        message: 'Threads you read show up here.',
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${threads.length} ${threads.length == 1 ? 'thread' : 'threads'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Flexible(
                child: TextButton(
                  onPressed: _confirmClearHistory,
                  child: const Text(
                    'Clear History',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, thickness: 1),
        Expanded(
          child: _list(
            key: const PageStorageKey('saved_history'),
            count: threads.length,
            row: (index) {
              final read = threads[index];
              return ThreadTile(
                sourceId: read.sourceId,
                boardId: read.boardId,
                title: read.title,
                detail: '/${read.boardId}/ · Read ${formatAge(read.visitedAt)}',
                thumbnailUrl: read.thumbnailUrl,
                onTap: () => _openThread(
                  sourceId: read.sourceId,
                  boardId: read.boardId,
                  threadId: read.threadId,
                  title: read.title,
                  timestamp: read.visitedAt,
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _list({
    required Key key,
    required int count,
    required Widget Function(int index) row,
  }) => ListView.separated(
    key: key,
    padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
    itemCount: count,
    separatorBuilder: (_, _) => const Divider(height: 1, thickness: 1),
    itemBuilder: (_, index) => row(index),
  );

  void _openThread({
    required String sourceId,
    required String boardId,
    required String threadId,
    required String title,
    required DateTime timestamp,
  }) {
    ref.read(threadResumedFromSavedOrHistoryProvider.notifier).state = true;
    ref
        .read(libraryServiceProvider)
        .openThread(
          sourceId: sourceId,
          boardId: boardId,
          threadId: threadId,
          title: title,
          timestamp: timestamp,
        );
    widget.onThreadSelected?.call();
  }
}
