import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../../app/providers.dart';
import '../../app/widgets/linkified_text.dart';
import '../../app/widgets/orbixa_status_view.dart';
import '../../core/errors/orbixa_error.dart';
import '../media/media_viewer_screen.dart';
import '../media/orbixa_cached_image.dart';

/// Offline archive snapshots browser, JSON import/export, and external archive lookup.
class ArchivesScreen extends ConsumerStatefulWidget {
  const ArchivesScreen({super.key});

  @override
  ConsumerState<ArchivesScreen> createState() => _ArchivesScreenState();
}

class _ArchivesScreenState extends ConsumerState<ArchivesScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  bool _isLookingUp = false;
  String? _selectedSnapshotId;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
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

  ArchiveSnapshot? _findSelectedSnapshot(List<ArchiveSnapshot> snapshots) {
    final id = _selectedSnapshotId;
    if (id == null) return null;
    for (final s in snapshots) {
      if (s.snapshotId == id) return s;
    }
    return null;
  }

  void _deleteSnapshot(ArchiveSnapshot snap) {
    ref.read(archiveServiceProvider).deleteSnapshot(snap.snapshotId);
    final current = ref.read(archiveSnapshotsProvider);
    ref.read(archiveSnapshotsProvider.notifier).state = current
        .where((s) => s.snapshotId != snap.snapshotId)
        .toList();
    if (_selectedSnapshotId == snap.snapshotId) {
      setState(() => _selectedSnapshotId = null);
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Snapshot removed')));
  }

  @override
  Widget build(BuildContext context) {
    final snapshots = ref.watch(archiveSnapshotsProvider);
    final query = _searchQuery.trim().toLowerCase();
    final filtered = query.isEmpty
        ? snapshots
        : snapshots.where((s) {
            return s.title.toLowerCase().contains(query) ||
                s.boardId.toLowerCase().contains(query) ||
                s.threadId.toLowerCase().contains(query) ||
                s.sourceId.toLowerCase().contains(query);
          }).toList();
    final selectedSnapshot = _findSelectedSnapshot(snapshots);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 480;
        final listPane = _buildSnapshotListPane(
          context,
          snapshots: snapshots,
          filtered: filtered,
          isWide: isWide,
          selectedSnapshotId: selectedSnapshot?.snapshotId,
        );

        if (!isWide) {
          return listPane;
        }

        final listWidth = (constraints.maxWidth * 0.42).clamp(220.0, 340.0);
        return Row(
          children: [
            SizedBox(width: listWidth, child: listPane),
            const VerticalDivider(width: 1),
            Expanded(child: _buildReaderPane(context, selectedSnapshot)),
          ],
        );
      },
    );
  }

  Widget _buildSnapshotListPane(
    BuildContext context, {
    required List<ArchiveSnapshot> snapshots,
    required List<ArchiveSnapshot> filtered,
    required bool isWide,
    required String? selectedSnapshotId,
  }) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  icon: _isLookingUp
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.travel_explore_rounded),
                  label: Text(
                    _isLookingUp ? 'Looking up...' : 'External Archive Lookup',
                  ),
                  onPressed: _isLookingUp
                      ? null
                      : () => _showExternalLookupDialog(context),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.file_upload_outlined),
                  label: const Text('Import JSON'),
                  onPressed: () => _showImportDialog(context),
                ),
              ],
            ),
          ),
        ),
        if (_isLookingUp) const LinearProgressIndicator(minHeight: 2),
        if (snapshots.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
            child: TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search, size: 20),
                hintText: 'Filter snapshots by title, board, or ID...',
                border: const OutlineInputBorder(),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        tooltip: 'Clear filter',
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
              ),
              onChanged: (value) => setState(() => _searchQuery = value),
            ),
          ),
        Expanded(
          child: snapshots.isEmpty
              ? const OrbixaStatusView(
                  icon: Icons.inventory_2_outlined,
                  title: 'No Archive Snapshots',
                  message:
                      'Open any thread and tap the Archive icon to preserve it offline.',
                )
              : filtered.isEmpty
              ? const OrbixaStatusView(
                  icon: Icons.search_off_rounded,
                  title: 'No Matching Snapshots',
                  message: 'Try adjusting your filter query.',
                )
              : ListView.separated(
                  padding: EdgeInsets.fromLTRB(
                    12,
                    12,
                    12,
                    12 + MediaQuery.paddingOf(context).bottom,
                  ),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final snap = filtered[index];
                    final isSelected =
                        isWide && selectedSnapshotId == snap.snapshotId;
                    return Card(
                      color: isSelected
                          ? Theme.of(context).colorScheme.secondaryContainer
                                .withValues(alpha: 0.45)
                          : null,
                      child: ListTile(
                        selected: isSelected,
                        leading: const Icon(Icons.inventory_2_outlined),
                        title: Text(
                          snap.title.isNotEmpty
                              ? snap.title
                              : 'Thread #${snap.threadId}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '/${snap.boardId}/ • ${snap.postCount} posts • ${snap.attachmentCount} media\nCaptured ${_formatTimestamp(snap.capturedAt)}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        isThreeLine: true,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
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
                            IconButton(
                              icon: const Icon(Icons.delete_outline_rounded),
                              tooltip: 'Delete Snapshot',
                              onPressed: () => _deleteSnapshot(snap),
                            ),
                          ],
                        ),
                        onTap: () {
                          if (isWide) {
                            setState(
                              () => _selectedSnapshotId = snap.snapshotId,
                            );
                          } else {
                            _openOfflineSnapshot(context, snap);
                          }
                        },
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildReaderPane(BuildContext context, ArchiveSnapshot? snap) {
    if (snap == null) {
      return const OrbixaStatusView(
        icon: Icons.menu_book_outlined,
        title: 'Offline Snapshot Reader',
        message: 'Select a snapshot to read offline.',
      );
    }

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final title = snap.title.isNotEmpty
        ? snap.title
        : 'Thread #${snap.threadId}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          color: colors.surface,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '/${snap.boardId}/ • ${snap.postCount} posts • ${snap.attachmentCount} media • Captured ${_formatTimestamp(snap.capturedAt)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.copy_all_outlined),
                tooltip: 'Export JSON Snapshot',
                onPressed: () {
                  final json = ref
                      .read(archiveServiceProvider)
                      .exportSnapshotJson(snap);
                  Clipboard.setData(ClipboardData(text: json));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Snapshot JSON copied to clipboard'),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(child: _buildSnapshotPostsList(context, snap)),
      ],
    );
  }

  Widget _buildSnapshotPostsList(BuildContext context, ArchiveSnapshot snap) {
    if (snap.posts.isEmpty) {
      return const OrbixaStatusView(
        icon: Icons.article_outlined,
        title: 'Empty Snapshot',
        message: 'This snapshot contains no captured posts.',
      );
    }

    return ListView.separated(
      padding: EdgeInsets.fromLTRB(
        12,
        12,
        12,
        12 + MediaQuery.paddingOf(context).bottom,
      ),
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
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${post.author} • No.${post.postId}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text(
                      _formatTimestamp(post.timestamp),
                      style: Theme.of(ctx).textTheme.labelSmall,
                    ),
                  ],
                ),
                if (post.subject != null && post.subject!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    post.subject!,
                    style: Theme.of(ctx).textTheme.titleSmall,
                  ),
                ],
                if (post.attachments.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: List.generate(post.attachments.length, (attIdx) {
                      final att = post.attachments[attIdx];
                      return InkWell(
                        onTap: () {
                          Navigator.of(ctx).push(
                            MaterialPageRoute<void>(
                              builder: (_) => MediaViewerScreen(
                                attachments: post.attachments,
                                initialIndex: attIdx,
                              ),
                            ),
                          );
                        },
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: OrbixaCachedImage(
                            url: att.thumbnailUrl ?? att.mediaUrl,
                            fallbackUrl: att.mediaUrl,
                            width: 88,
                            height: 88,
                            fit: BoxFit.cover,
                          ),
                        ),
                      );
                    }),
                  ),
                ],
                if (post.commentText.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  LinkifiedText(post.commentText, selectable: true),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  void _openOfflineSnapshot(BuildContext context, ArchiveSnapshot snap) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => Scaffold(
          appBar: AppBar(
            title: Text(
              'Offline: ${snap.title.isNotEmpty ? snap.title : 'Thread #${snap.threadId}'}',
            ),
          ),
          body: _buildSnapshotPostsList(ctx, snap),
        ),
      ),
    );
  }

  Future<void> _showExternalLookupDialog(BuildContext context) async {
    final urlCtrl = TextEditingController(text: 'https://desuarchive.org');
    final boardCtrl = TextEditingController(text: 'g');
    final threadCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('External Archive Lookup'),
          content: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: urlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Archive Base URL',
                    ),
                    validator: (value) {
                      final parsed = Uri.tryParse((value ?? '').trim());
                      if (parsed == null ||
                          !(parsed.scheme == 'http' ||
                              parsed.scheme == 'https') ||
                          parsed.host.isEmpty) {
                        return 'Enter a valid http/https URL';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: boardCtrl,
                    decoration: const InputDecoration(labelText: 'Board ID'),
                    validator: (value) => (value ?? '').trim().isEmpty
                        ? 'Board ID is required'
                        : null,
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: threadCtrl,
                    decoration: const InputDecoration(labelText: 'Thread ID'),
                    validator: (value) => (value ?? '').trim().isEmpty
                        ? 'Thread ID is required'
                        : null,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState?.validate() ?? false) {
                  Navigator.pop(ctx, true);
                }
              },
              child: const Text('Lookup'),
            ),
          ],
        ),
      );

      if (ok != true || !mounted) return;

      final baseUrl = urlCtrl.text.trim();
      final parsedUri = Uri.parse(baseUrl);
      final boardId = boardCtrl.text.trim();
      final threadId = threadCtrl.text.trim();

      setState(() => _isLookingUp = true);
      try {
        final svc = ref.read(archiveServiceProvider);
        final snap = await svc.lookupExternalThread(
          archive: Archive(
            id: 'ext_${parsedUri.host}',
            name: parsedUri.host,
            baseUrl: baseUrl,
          ),
          pluginId: 'builtin.foolfuuka',
          sourceId: 'fourchan',
          boardId: boardId,
          threadId: threadId,
        );
        ref.read(archiveSnapshotsProvider.notifier).state = svc
            .getLocalSnapshots();
        if (mounted) {
          ScaffoldMessenger.of(this.context).showSnackBar(
            SnackBar(
              content: Text(
                snap != null
                    ? 'Archived snapshot retrieved (${snap.postCount} posts)'
                    : 'Thread not found in external archive',
              ),
            ),
          );
        }
      } catch (e, st) {
        logOrbixaError('ArchivesScreen.lookupExternal', e, st);
        if (mounted) {
          final userError = describeOrbixaError(e, resource: 'archive');
          ScaffoldMessenger.of(this.context).showSnackBar(
            SnackBar(
              content: Text('Archive lookup failed: ${userError.message}'),
            ),
          );
        }
      } finally {
        if (mounted) {
          setState(() => _isLookingUp = false);
        }
      }
    } finally {
      urlCtrl.dispose();
      boardCtrl.dispose();
      threadCtrl.dispose();
    }
  }

  Future<void> _showImportDialog(BuildContext context) async {
    final jsonCtrl = TextEditingController();
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Import Snapshot JSON'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: jsonCtrl,
                  maxLines: 6,
                  decoration: const InputDecoration(
                    hintText: 'Paste exported Orbixa snapshot JSON...',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(Icons.content_paste_rounded, size: 18),
                    label: const Text('Paste from Clipboard'),
                    onPressed: () async {
                      final data = await Clipboard.getData(
                        Clipboard.kTextPlain,
                      );
                      if (data?.text != null) {
                        jsonCtrl.text = data!.text!;
                      }
                    },
                  ),
                ),
              ],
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
      if (ok != true || jsonCtrl.text.trim().isEmpty || !mounted) return;
      try {
        final svc = ref.read(archiveServiceProvider);
        final imported = svc.importSnapshotJson(jsonCtrl.text);
        ref.read(archiveSnapshotsProvider.notifier).state = svc
            .getLocalSnapshots();
        if (mounted) {
          ScaffoldMessenger.of(this.context).showSnackBar(
            SnackBar(content: Text('Imported snapshot "${imported.title}"')),
          );
        }
      } catch (e, st) {
        logOrbixaError('ArchivesScreen.importSnapshot', e, st);
        if (mounted) {
          final userError = describeOrbixaError(e, resource: 'snapshot JSON');
          ScaffoldMessenger.of(this.context).showSnackBar(
            SnackBar(
              content: Text('Invalid snapshot JSON: ${userError.message}'),
            ),
          );
        }
      }
    } finally {
      jsonCtrl.dispose();
    }
  }
}
