import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../../app/providers.dart';
import '../../app/widgets/orbixa_status_view.dart';
import '../media/media_library_pane.dart';

/// Persistent download queue and local media library view.
class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key});

  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends ConsumerState<DownloadsScreen> {
  bool _batchRunning = false;
  bool _pauseRequested = false;

  void _refreshProviders(WidgetRef ref) {
    if (!mounted) return;
    final svc = ref.read(downloadServiceProvider);
    ref.read(downloadsListProvider.notifier).state = svc.getQueue();
    ref.read(mediaFilesProvider.notifier).state = ref
        .read(databaseProvider)
        .getMediaFiles();
  }

  Future<void> _resumeAll(WidgetRef ref, List<Download> downloads) async {
    if (_batchRunning) return;
    setState(() {
      _batchRunning = true;
      _pauseRequested = false;
    });
    final svc = ref.read(downloadServiceProvider);
    final targets = downloads
        .where(
          (d) =>
              d.status == DownloadStatus.queued ||
              d.status == DownloadStatus.paused ||
              d.status == DownloadStatus.failed,
        )
        .toList();
    try {
      for (var i = 0; i < targets.length; i++) {
        if (!mounted || _pauseRequested) break;
        await svc.processDownload(targets[i]);
        _refreshProviders(ref);
        if (i + 1 < targets.length && mounted && !_pauseRequested) {
          await Future<void>.delayed(const Duration(milliseconds: 350));
        }
      }
    } finally {
      if (mounted) {
        setState(() => _batchRunning = false);
      }
    }
  }

  void _pauseAll(WidgetRef ref, List<Download> downloads) {
    _pauseRequested = true;
    final svc = ref.read(downloadServiceProvider);
    for (final item in downloads) {
      if (item.status == DownloadStatus.downloading ||
          item.status == DownloadStatus.queued) {
        svc.pause(item);
      }
    }
    ref.read(downloadsListProvider.notifier).state = svc.getQueue();
  }

  void _clearCompleted(WidgetRef ref, List<Download> downloads) {
    final db = ref.read(databaseProvider);
    for (final item in downloads) {
      if (item.status == DownloadStatus.completed ||
          item.status == DownloadStatus.canceled) {
        db.deleteDownload(item.id);
      }
    }
    ref.read(downloadsListProvider.notifier).state = ref
        .read(downloadServiceProvider)
        .getQueue();
  }

  @override
  Widget build(BuildContext context) {
    final downloads = ref.watch(downloadsListProvider);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 440) {
          return Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildPaneHeader(
                      context,
                      icon: Icons.downloading_rounded,
                      title: 'Queue (${downloads.length})',
                    ),
                    const Divider(height: 1),
                    Expanded(child: _buildQueuePane(context, ref, downloads)),
                  ],
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildPaneHeader(
                      context,
                      icon: Icons.photo_library_outlined,
                      title: 'Local Media',
                    ),
                    const Divider(height: 1),
                    const Expanded(child: MediaLibraryPane()),
                  ],
                ),
              ),
            ],
          );
        }

        return DefaultTabController(
          length: 2,
          child: Column(
            children: [
              TabBar(
                tabs: [
                  Tab(
                    icon: Badge.count(
                      count: downloads.length,
                      isLabelVisible: downloads.isNotEmpty,
                      child: const Icon(Icons.downloading_rounded),
                    ),
                    text: 'Queue',
                  ),
                  const Tab(
                    icon: Icon(Icons.photo_library_outlined),
                    text: 'Local Media',
                  ),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    _buildQueuePane(context, ref, downloads),
                    const MediaLibraryPane(),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPaneHeader(
    BuildContext context, {
    required IconData icon,
    required String title,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 20, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQueuePane(
    BuildContext context,
    WidgetRef ref,
    List<Download> downloads,
  ) {
    final colors = Theme.of(context).colorScheme;
    final downloadLocation = ref.watch(downloadLocationProvider);
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest.withValues(alpha: 0.4),
            border: Border(bottom: BorderSide(color: colors.outline)),
          ),
          child: Row(
            children: [
              Icon(Icons.folder_open_outlined, size: 18, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  downloadLocation != null
                      ? 'Kept in the app. Folder for copies: ${downloadLocation.label}'
                      : 'Kept in the app',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              if (downloadLocation != null)
                IconButton(
                  tooltip: 'Clear device folder',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.restart_alt_rounded, size: 18),
                  onPressed: () {
                    ref
                        .read(downloadLocationProvider.notifier)
                        .resetToDefault();
                  },
                ),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () {
                  ref.read(downloadLocationProvider.notifier).pickLocation();
                },
                child: const Text('Choose'),
              ),
            ],
          ),
        ),
        if (downloads.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border(bottom: BorderSide(color: colors.outline)),
            ),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _batchRunning
                        ? null
                        : () => _resumeAll(ref, downloads),
                    icon: _batchRunning
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.play_arrow_rounded, size: 18),
                    label: Text(
                      _batchRunning ? 'Downloading...' : 'Resume All',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _pauseAll(ref, downloads),
                    icon: const Icon(Icons.pause_rounded, size: 18),
                    label: const Text('Pause All'),
                  ),
                  TextButton.icon(
                    onPressed: () => _clearCompleted(ref, downloads),
                    icon: const Icon(Icons.clear_all_rounded, size: 18),
                    label: const Text('Clear Completed'),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: downloads.isEmpty
              ? const OrbixaStatusView(
                  icon: Icons.downloading_rounded,
                  title: 'Download Queue Empty',
                  message:
                      'Queued, active, and completed downloads will appear here.',
                )
              : ListView.builder(
                  padding: EdgeInsets.fromLTRB(
                    12,
                    12,
                    12,
                    12 + MediaQuery.paddingOf(context).bottom,
                  ),
                  itemCount: downloads.length,
                  itemBuilder: (context, index) {
                    final item = downloads[index];
                    final isIndeterminate =
                        item.status == DownloadStatus.downloading &&
                        item.progress == null;
                    return Card(
                      child: ListTile(
                        title: Text(
                          item.filename,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${item.status.name.toUpperCase()} • /${item.boardId}/',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (item.status == DownloadStatus.failed &&
                                item.errorMessage != null &&
                                item.errorMessage!.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  item.errorMessage!,
                                  style: TextStyle(
                                    color: colors.error,
                                    fontSize: 12,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            if (isIndeterminate)
                              const Padding(
                                padding: EdgeInsets.only(top: 6),
                                child: LinearProgressIndicator(),
                              )
                            else if (item.progress != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: LinearProgressIndicator(
                                  value: item.progress,
                                ),
                              ),
                          ],
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (item.status == DownloadStatus.queued ||
                                item.status == DownloadStatus.paused ||
                                item.status == DownloadStatus.failed)
                              IconButton(
                                icon: const Icon(Icons.play_arrow_rounded),
                                tooltip: 'Start / Resume',
                                onPressed: () async {
                                  final svc = ref.read(downloadServiceProvider);
                                  await svc.processDownload(item);
                                  _refreshProviders(ref);
                                },
                              ),
                            if (item.status == DownloadStatus.downloading)
                              IconButton(
                                icon: const Icon(Icons.pause_rounded),
                                tooltip: 'Pause',
                                onPressed: () {
                                  final svc = ref.read(downloadServiceProvider);
                                  svc.pause(item);
                                  ref
                                      .read(downloadsListProvider.notifier)
                                      .state = svc
                                      .getQueue();
                                },
                              ),
                            IconButton(
                              icon: const Icon(Icons.close_rounded),
                              tooltip: 'Cancel',
                              onPressed: () {
                                final svc = ref.read(downloadServiceProvider);
                                svc.cancel(item);
                                ref.read(downloadsListProvider.notifier).state =
                                    svc.getQueue();
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
