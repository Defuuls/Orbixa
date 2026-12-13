import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../../app/providers.dart';

/// Offline archive snapshots browser, JSON import/export, and external archive lookup.
class ArchivesScreen extends ConsumerWidget {
  const ArchivesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshots = ref.watch(archiveSnapshotsProvider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  icon: const Icon(Icons.travel_explore_rounded),
                  label: const Text('External Archive Lookup'),
                  onPressed: () => _showExternalLookupDialog(context, ref),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.file_upload_outlined),
                label: const Text('Import JSON'),
                onPressed: () => _showImportDialog(context, ref),
              ),
            ],
          ),
        ),
        Expanded(
          child: snapshots.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No preserved thread snapshots yet.\nOpen any thread and tap the Archive icon to preserve it offline.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: snapshots.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final snap = snapshots[index];
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.inventory_2_outlined),
                        title: Text(
                          snap.title.isNotEmpty
                              ? snap.title
                              : 'Thread #${snap.threadId}',
                        ),
                        subtitle: Text(
                          '/${snap.boardId}/ • ${snap.postCount} posts • ${snap.attachmentCount} media\nCaptured ${snap.capturedAt.toLocal()}',
                        ),
                        isThreeLine: true,
                        trailing: IconButton(
                          icon: const Icon(Icons.copy_all_outlined),
                          tooltip: 'Export JSON Snapshot',
                          onPressed: () {
                            final json = ref
                                .read(archiveServiceProvider)
                                .exportSnapshotJson(snap);
                            Clipboard.setData(ClipboardData(text: json));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Snapshot JSON copied to clipboard',
                                ),
                              ),
                            );
                          },
                        ),
                        onTap: () => _openOfflineSnapshot(context, snap),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  void _openOfflineSnapshot(BuildContext context, ArchiveSnapshot snap) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text('Offline: ${snap.title}')),
          body: ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: snap.posts.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (ctx, i) {
              final post = snap.posts[i];
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${post.author} • No.${post.postId}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      Text(post.commentText),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _showExternalLookupDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final urlCtrl = TextEditingController(text: 'https://desuarchive.org');
    final boardCtrl = TextEditingController(text: 'g');
    final threadCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('External Archive Lookup'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: urlCtrl,
              decoration: const InputDecoration(labelText: 'Archive Base URL'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: boardCtrl,
              decoration: const InputDecoration(labelText: 'Board ID'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: threadCtrl,
              decoration: const InputDecoration(labelText: 'Thread ID'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Lookup'),
          ),
        ],
      ),
    );

    if (ok != true || threadCtrl.text.trim().isEmpty) return;

    try {
      final svc = ref.read(archiveServiceProvider);
      final snap = await svc.lookupExternalThread(
        archive: Archive(
          id: 'ext_${Uri.parse(urlCtrl.text).host}',
          name: Uri.parse(urlCtrl.text).host,
          baseUrl: urlCtrl.text.trim(),
        ),
        pluginId: 'builtin.foolfuuka',
        sourceId: 'fourchan',
        boardId: boardCtrl.text.trim(),
        threadId: threadCtrl.text.trim(),
      );
      ref.read(archiveSnapshotsProvider.notifier).state = svc
          .getLocalSnapshots();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              snap != null
                  ? 'Archived snapshot retrieved (${snap.postCount} posts)'
                  : 'Thread not found in external archive',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Archive lookup failed: $e')));
      }
    }
  }

  Future<void> _showImportDialog(BuildContext context, WidgetRef ref) async {
    final jsonCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import Snapshot JSON'),
        content: TextField(
          controller: jsonCtrl,
          maxLines: 6,
          decoration: const InputDecoration(
            hintText: 'Paste exported Orbixa snapshot JSON...',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (ok != true || jsonCtrl.text.trim().isEmpty) return;
    try {
      final svc = ref.read(archiveServiceProvider);
      svc.importSnapshotJson(jsonCtrl.text);
      ref.read(archiveSnapshotsProvider.notifier).state = svc
          .getLocalSnapshots();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Invalid snapshot JSON: $e')));
      }
    }
  }
}
