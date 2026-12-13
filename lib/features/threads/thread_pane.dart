import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../../app/providers.dart';
import '../media/media_viewer_screen.dart';
import '../media/orbixa_cached_image.dart';

/// Read-only thread reader with quote links, backlinks, inline media, archiving, and batch downloads.
class ThreadPane extends ConsumerWidget {
  const ThreadPane({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final threadAsync = ref.watch(activeThreadProvider);
    final summary = ref.watch(selectedThreadSummaryProvider);
    final favorites = ref.watch(favoritesListProvider);

    if (summary == null) {
      return const Center(
        child: Text('Select a thread from the catalog to read.'),
      );
    }

    return threadAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(child: Text('Failed to load thread: $err')),
      data: (thread) {
        if (thread == null) {
          return const Center(child: Text('Thread not found.'));
        }
        final allAttachments = thread.posts
            .expand((p) => p.attachments)
            .toList();
        final postById = {for (final p in thread.posts) p.postId: p};
        final backlinks = <String, List<String>>{};
        for (final p in thread.posts) {
          for (final target in p.replyToIds) {
            backlinks.putIfAbsent(target, () => <String>[]).add(p.postId);
          }
        }

        final isFavorited = favorites.any((f) => f.id == thread.scopedId);
        return Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: Theme.of(context).dividerColor),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      thread.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      isFavorited
                          ? Icons.bookmark_rounded
                          : Icons.bookmark_add_outlined,
                      color: isFavorited
                          ? Theme.of(context).colorScheme.primary
                          : null,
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
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.all(12),
                itemCount: thread.posts.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final post = thread.posts[index];
                  final replies = backlinks[post.postId] ?? const <String>[];

                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            children: [
                              Text(
                                post.author,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              ),
                              Text(
                                'No.${post.postId}',
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                              if (post.isOp)
                                const Chip(
                                  label: Text('OP'),
                                  visualDensity: VisualDensity.compact,
                                ),
                            ],
                          ),
                          if (post.replyToIds.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              children: post.replyToIds.map((targetId) {
                                final target = postById[targetId];
                                return ActionChip(
                                  label: Text('>>$targetId'),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: target == null
                                      ? null
                                      : () => _showPostPreview(context, target),
                                );
                              }).toList(),
                            ),
                          ],
                          if (post.attachments.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: post.attachments.map((att) {
                                final globalIdx = allAttachments.indexOf(att);
                                final mask =
                                    ref.watch(maskSpoilersAndNsfwProvider) &&
                                    (att.isSpoiler ||
                                        (ref
                                                .watch(selectedBoardProvider)
                                                ?.isNsfw ??
                                            false));
                                return GestureDetector(
                                  onTap: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => MediaViewerScreen(
                                          attachments: allAttachments,
                                          initialIndex: globalIdx < 0
                                              ? 0
                                              : globalIdx,
                                        ),
                                      ),
                                    );
                                  },
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: mask
                                        ? Container(
                                            width: 110,
                                            height: 110,
                                            color: Colors.black54,
                                            child: const Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                Icon(
                                                  Icons.visibility_off_outlined,
                                                  size: 28,
                                                ),
                                                SizedBox(height: 4),
                                                Text(
                                                  'SPOILER / 18+',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          )
                                        : OrbixaCachedImage(
                                            url:
                                                att.thumbnailUrl ??
                                                att.mediaUrl,
                                            width: 110,
                                            height: 110,
                                            fit: BoxFit.cover,
                                            errorWidget: Container(
                                              width: 110,
                                              height: 110,
                                              color: Colors.black26,
                                              child: const Icon(
                                                Icons.broken_image,
                                              ),
                                            ),
                                          ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                          if (post.commentText.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            SelectableText(post.commentText),
                          ],
                          if (replies.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              children: [
                                Text(
                                  'Replies:',
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                                ...replies.map((rid) {
                                  final target = postById[rid];
                                  return ActionChip(
                                    label: Text('>>$rid'),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: target == null
                                        ? null
                                        : () =>
                                              _showPostPreview(context, target),
                                  );
                                }),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  void _showPostPreview(BuildContext context, Post post) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${post.author} • No.${post.postId}'),
        content: SingleChildScrollView(child: Text(post.commentText)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
