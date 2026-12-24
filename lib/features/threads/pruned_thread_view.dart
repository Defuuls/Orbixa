import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/format.dart';
import '../../app/orbixa_icons.dart';
import '../../app/providers.dart';
import '../../app/widgets/orbixa_status_view.dart';
import '../../core/errors/orbixa_error.dart';

/// Shown for a thread its board has deleted. Offers a saved copy or an archive.
class PrunedThreadView extends ConsumerStatefulWidget {
  const PrunedThreadView({
    super.key,
    required this.summary,
    required this.error,
    required this.onOpen,
  });

  final Thread summary;
  final OrbixaUserError error;

  /// Called with the copy to read, and a line that says where it came from.
  final void Function(Thread thread, String label) onOpen;

  @override
  ConsumerState<PrunedThreadView> createState() => _PrunedThreadViewState();
}

class _PrunedThreadViewState extends ConsumerState<PrunedThreadView> {
  bool _searching = false;

  // Read once: the board no longer has the thread, so the copy can't change.
  late final Thread? _cachedThread = ref
      .read(databaseProvider)
      .getCachedThread(
        widget.summary.sourceId,
        widget.summary.boardId,
        widget.summary.threadId,
      );

  @override
  Widget build(BuildContext context) {
    final summary = widget.summary;
    final userError = widget.error;
    final cachedThread = _cachedThread;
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
    final sources = ref.watch(sourcesProvider);
    final matchingSource = sources.where((s) => s.id == summary.sourceId);
    final supportsArchiveLookup =
        summary.sourceId == 'fourchan' ||
        (matchingSource.isNotEmpty && matchingSource.first.supportsArchives);

    final actions = <Widget>[
      if (savedSnapshot != null)
        FilledButton.tonalIcon(
          icon: const Icon(OrbixaIcons.archive, size: 18),
          label: const Text('Open Saved Snapshot'),
          onPressed: () {
            widget.onOpen(
              threadFromSnapshot(savedSnapshot),
              'Viewing saved snapshot (${formatPostTime(savedSnapshot.capturedAt)}).',
            );
          },
        ),
      if (cachedThread != null)
        FilledButton.tonalIcon(
          icon: const Icon(OrbixaIcons.offlinePin, size: 18),
          label: const Text('Open Cached Copy'),
          onPressed: () {
            widget.onOpen(
              cachedThread,
              'Viewing cached copy — thread is no longer live on the board.',
            );
          },
        ),
      if (supportsArchiveLookup)
        OutlinedButton.icon(
          icon: _searching
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(OrbixaIcons.searchList, size: 18),
          label: Text(_searching ? 'Searching Archive...' : 'Search Archive'),
          onPressed: _searching ? null : _searchArchive,
        ),
    ];

    return OrbixaStatusView(
      icon: OrbixaIcons.historyOff,
      title: userError.title,
      message: actions.isEmpty
          ? '${userError.message} No local cache or saved snapshot is available.'
          : userError.message,
      extraActions: actions,
    );
  }

  Future<void> _searchArchive() async {
    final summary = widget.summary;
    setState(() => _searching = true);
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
        widget.onOpen(
          threadFromSnapshot(snap),
          'Recovered from external archive (${snap.postCount} posts).',
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Thread was not found in the external archive.'),
          ),
        );
      }
    } catch (e, st) {
      logOrbixaError('PrunedThreadView.searchArchive', e, st);
      if (mounted) {
        final err = describeOrbixaError(e, resource: 'archive');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Archive lookup failed: ${err.message}')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _searching = false);
      }
    }
  }
}

/// The archived copy as a thread, so the page can show it like any other.
Thread threadFromSnapshot(ArchiveSnapshot snap) {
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
