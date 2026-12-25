import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../../app/orbixa_icons.dart';
import '../../app/providers.dart';
import '../../app/widgets/orbixa_status_view.dart';
import '../../services/download_service.dart';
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
  Timer? _progressPoll;

  @override
  void dispose() {
    _progressPoll?.cancel();
    super.dispose();
  }

  void _refreshProviders(WidgetRef ref) {
    if (!mounted) return;
    final svc = ref.read(downloadServiceProvider);
    ref.read(downloadsListProvider.notifier).state = svc.getQueue();
    ref.read(mediaFilesProvider.notifier).state = ref
        .read(databaseProvider)
        .getMediaFiles();
  }

  void _ensureProgressPolling(WidgetRef ref) {
    if (_progressPoll?.isActive ?? false) return;
    _progressPoll = Timer.periodic(const Duration(milliseconds: 300), (_) {
      if (!mounted) {
        _progressPoll?.cancel();
        _progressPoll = null;
        return;
      }
      final queue = ref.read(downloadServiceProvider).getQueue();
      ref.read(downloadsListProvider.notifier).state = queue;
      final active = queue.any((d) => d.status == DownloadStatus.downloading);
      if (!active && !_batchRunning) {
        _progressPoll?.cancel();
        _progressPoll = null;
        ref.read(mediaFilesProvider.notifier).state = ref
            .read(databaseProvider)
            .getMediaFiles();
      }
    });
  }

  /// Fans work through [DownloadService] concurrency slots (no serial 350 ms gap).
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
    _ensureProgressPolling(ref);
    try {
      await Future.wait(
        targets.map((item) async {
          if (!mounted || _pauseRequested) return;
          await svc.processDownload(item);
          if (mounted) _refreshProviders(ref);
        }),
      );
      if (mounted) _refreshProviders(ref);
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

  String _statusLine(Download item) {
    final board = '/${item.boardId}/';
    if (item.status == DownloadStatus.downloading &&
        item.errorMessage == kRestartingNoResumeMessage) {
      return 'RESTARTING (NO RESUME) • $board';
    }
    return '${item.status.name.toUpperCase()} • $board';
  }

  @override
  Widget build(BuildContext context) {
    final downloads = ref.watch(downloadsListProvider);
    final unfinished = downloads
        .where(
          (item) =>
              item.status != DownloadStatus.completed &&
              item.status != DownloadStatus.canceled,
        )
        .length;

    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          TabBar(
            tabs: [
              Tab(
                icon: Badge.count(
                  count: unfinished,
                  isLabelVisible: unfinished > 0,
                  child: const Icon(OrbixaIcons.downloading),
                ),
                text: 'Queue',
              ),
              const Tab(icon: Icon(OrbixaIcons.gallery), text: 'Local Media'),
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
  }

  Widget _buildQueuePane(
    BuildContext context,
    WidgetRef ref,
    List<Download> downloads,
  ) {
    final colors = Theme.of(context).colorScheme;
    final downloadLocation = ref.watch(downloadLocationProvider);
    final canResume = downloads.any(
      (item) =>
          item.status == DownloadStatus.queued ||
          item.status == DownloadStatus.paused ||
          item.status == DownloadStatus.failed,
    );
    final canPause = downloads.any(
      (item) =>
          item.status == DownloadStatus.downloading ||
          item.status == DownloadStatus.queued,
    );
    final canClear = downloads.any(
      (item) =>
          item.status == DownloadStatus.completed ||
          item.status == DownloadStatus.canceled,
    );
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
              Icon(OrbixaIcons.folderOpen, size: 18, color: colors.primary),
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
                  icon: const Icon(OrbixaIcons.restart, size: 18),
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
                    onPressed: _batchRunning || !canResume
                        ? null
                        : () => _resumeAll(ref, downloads),
                    icon: _batchRunning
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(OrbixaIcons.play, size: 18),
                    label: Text(
                      _batchRunning ? 'Downloading...' : 'Resume All',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: canPause
                        ? () => _pauseAll(ref, downloads)
                        : null,
                    icon: const Icon(OrbixaIcons.pause, size: 18),
                    label: const Text('Pause All'),
                  ),
                  TextButton.icon(
                    onPressed: canClear
                        ? () => _clearCompleted(ref, downloads)
                        : null,
                    icon: const Icon(OrbixaIcons.clearAll, size: 18),
                    label: const Text('Clear Completed'),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: downloads.isEmpty
              ? const OrbixaStatusView(
                  icon: OrbixaIcons.downloading,
                  title: 'Download Queue Empty',
                  message:
                      'Queued, active, and completed downloads will appear here.',
                )
              : ListView.separated(
                  padding: EdgeInsets.only(
                    bottom: 12 + MediaQuery.paddingOf(context).bottom,
                  ),
                  itemCount: downloads.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final item = downloads[index];
                    final isIndeterminate =
                        item.status == DownloadStatus.downloading &&
                        item.progress == null;
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      title: Text(
                        item.filename,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _statusLine(item),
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
                              icon: const Icon(OrbixaIcons.play),
                              tooltip: 'Start / Resume',
                              onPressed: () async {
                                final svc = ref.read(downloadServiceProvider);
                                _ensureProgressPolling(ref);
                                await svc.processDownload(item);
                                _refreshProviders(ref);
                              },
                            ),
                          if (item.status == DownloadStatus.downloading)
                            IconButton(
                              icon: const Icon(OrbixaIcons.pause),
                              tooltip: 'Pause',
                              onPressed: () {
                                final svc = ref.read(downloadServiceProvider);
                                svc.pause(item);
                                ref.read(downloadsListProvider.notifier).state =
                                    svc.getQueue();
                              },
                            ),
                          if (item.status == DownloadStatus.queued ||
                              item.status == DownloadStatus.downloading ||
                              item.status == DownloadStatus.paused)
                            IconButton(
                              icon: const Icon(OrbixaIcons.close),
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
                    );
                  },
                ),
        ),
      ],
    );
  }
}
