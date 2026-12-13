import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../../app/providers.dart';
import '../../app/widgets/orbixa_status_view.dart';
import '../media/media_library_pane.dart';

/// Persistent download queue and local media library view.
class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  void _refreshProviders(WidgetRef ref) {
    final svc = ref.read(downloadServiceProvider);
    ref.read(downloadsListProvider.notifier).state = svc.getQueue();
    ref.read(mediaFilesProvider.notifier).state = ref
        .read(databaseProvider)
        .getMediaFiles();
  }

  Future<void> _resumeAll(WidgetRef ref, List<Download> downloads) async {
    final svc = ref.read(downloadServiceProvider);
    final targets = downloads.where(
      (d) =>
          d.status == DownloadStatus.queued ||
          d.status == DownloadStatus.paused ||
          d.status == DownloadStatus.failed,
    );
    for (final item in targets) {
      await svc.processDownload(item);
      _refreshProviders(ref);
    }
  }

  void _pauseAll(WidgetRef ref, List<Download> downloads) {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = ref.watch(downloadsListProvider);
    final colors = Theme.of(context).colorScheme;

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
                Column(
                  children: [
                    if (downloads.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          border: Border(
                            bottom: BorderSide(color: colors.outline),
                          ),
                        ),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              FilledButton.tonalIcon(
                                onPressed: () => _resumeAll(ref, downloads),
                                icon: const Icon(
                                  Icons.play_arrow_rounded,
                                  size: 18,
                                ),
                                label: const Text('Resume All'),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                onPressed: () => _pauseAll(ref, downloads),
                                icon: const Icon(Icons.pause_rounded, size: 18),
                                label: const Text('Pause All'),
                              ),
                              const SizedBox(width: 8),
                              TextButton.icon(
                                onPressed: () =>
                                    _clearCompleted(ref, downloads),
                                icon: const Icon(
                                  Icons.clear_all_rounded,
                                  size: 18,
                                ),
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
                              padding: const EdgeInsets.all(12),
                              itemCount: downloads.length,
                              itemBuilder: (context, index) {
                                final item = downloads[index];
                                final isIndeterminate =
                                    item.status == DownloadStatus.downloading &&
                                    item.progress == null;
                                return Card(
                                  child: ListTile(
                                    title: Text(item.filename),
                                    subtitle: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${item.status.name.toUpperCase()} • /${item.boardId}/',
                                        ),
                                        if (item.status ==
                                                DownloadStatus.failed &&
                                            item.errorMessage != null &&
                                            item.errorMessage!.isNotEmpty)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              top: 4,
                                            ),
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
                                            padding: const EdgeInsets.only(
                                              top: 6,
                                            ),
                                            child: LinearProgressIndicator(
                                              value: item.progress,
                                            ),
                                          ),
                                      ],
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (item.status ==
                                                DownloadStatus.queued ||
                                            item.status ==
                                                DownloadStatus.paused ||
                                            item.status ==
                                                DownloadStatus.failed)
                                          IconButton(
                                            icon: const Icon(
                                              Icons.play_arrow_rounded,
                                            ),
                                            tooltip: 'Start / Resume',
                                            onPressed: () async {
                                              final svc = ref.read(
                                                downloadServiceProvider,
                                              );
                                              await svc.processDownload(item);
                                              _refreshProviders(ref);
                                            },
                                          ),
                                        if (item.status ==
                                            DownloadStatus.downloading)
                                          IconButton(
                                            icon: const Icon(
                                              Icons.pause_rounded,
                                            ),
                                            tooltip: 'Pause',
                                            onPressed: () {
                                              final svc = ref.read(
                                                downloadServiceProvider,
                                              );
                                              svc.pause(item);
                                              ref
                                                  .read(
                                                    downloadsListProvider
                                                        .notifier,
                                                  )
                                                  .state = svc
                                                  .getQueue();
                                            },
                                          ),
                                        IconButton(
                                          icon: const Icon(Icons.close_rounded),
                                          tooltip: 'Cancel',
                                          onPressed: () {
                                            final svc = ref.read(
                                              downloadServiceProvider,
                                            );
                                            svc.cancel(item);
                                            ref
                                                .read(
                                                  downloadsListProvider
                                                      .notifier,
                                                )
                                                .state = svc
                                                .getQueue();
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
                ),
                const MediaLibraryPane(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
