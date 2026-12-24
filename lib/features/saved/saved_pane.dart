import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/format.dart';
import '../../app/library_service.dart';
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
        icon: Icons.bookmark_border_rounded,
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
                  Icons.bookmark_remove_outlined,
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
          child: ThreadTile(
            sourceId: saved.sourceId,
            boardId: saved.boardId,
            title: saved.title,
            detail: 'Saved ${formatAge(saved.createdAt)}',
            thumbnailUrl: saved.thumbnailUrl,
            action: IconButton(
              tooltip: 'Remove bookmark',
              icon: Icon(
                Icons.bookmark_rounded,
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
          ),
        );
      },
    );
  }

  Widget _buildHistory() {
    final threads = ref.watch(historyProvider);
    if (threads.isEmpty) {
      return const OrbixaStatusView(
        icon: Icons.history_rounded,
        title: 'No history yet',
        message: 'Threads you read show up here.',
      );
    }
    return _list(
      key: const PageStorageKey('saved_history'),
      count: threads.length,
      row: (index) {
        final read = threads[index];
        return ThreadTile(
          sourceId: read.sourceId,
          boardId: read.boardId,
          title: read.title,
          detail: 'Read ${formatAge(read.visitedAt)}',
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
