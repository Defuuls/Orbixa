import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../../app/providers.dart';

/// Persistent download queue and local media library view.
class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = ref.watch(downloadsListProvider);
    final mediaFiles = ref.watch(databaseProvider).getMediaFiles();

    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.downloading_rounded), text: 'Queue'),
              Tab(
                icon: Icon(Icons.photo_library_outlined),
                text: 'Local Media',
              ),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                downloads.isEmpty
                    ? const Center(child: Text('Download queue is empty.'))
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: downloads.length,
                        itemBuilder: (context, index) {
                          final item = downloads[index];
                          return Card(
                            child: ListTile(
                              title: Text(item.filename),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${item.status.name.toUpperCase()} • /${item.boardId}/',
                                  ),
                                  if (item.progress != null)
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
                                      icon: const Icon(
                                        Icons.play_arrow_rounded,
                                      ),
                                      tooltip: 'Start / Resume',
                                      onPressed: () async {
                                        final svc = ref.read(
                                          downloadServiceProvider,
                                        );
                                        await svc.processDownload(item);
                                        ref
                                            .read(
                                              downloadsListProvider.notifier,
                                            )
                                            .state = svc
                                            .getQueue();
                                      },
                                    ),
                                  if (item.status == DownloadStatus.downloading)
                                    IconButton(
                                      icon: const Icon(Icons.pause_rounded),
                                      onPressed: () {
                                        final svc = ref.read(
                                          downloadServiceProvider,
                                        );
                                        svc.pause(item);
                                        ref
                                            .read(
                                              downloadsListProvider.notifier,
                                            )
                                            .state = svc
                                            .getQueue();
                                      },
                                    ),
                                  IconButton(
                                    icon: const Icon(Icons.close_rounded),
                                    onPressed: () {
                                      final svc = ref.read(
                                        downloadServiceProvider,
                                      );
                                      svc.cancel(item);
                                      ref
                                          .read(downloadsListProvider.notifier)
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
                mediaFiles.isEmpty
                    ? const Center(
                        child: Text('No downloaded media files yet.'),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: mediaFiles.length,
                        itemBuilder: (context, index) {
                          final m = mediaFiles[index];
                          return Card(
                            child: ListTile(
                              leading: const Icon(
                                Icons.insert_drive_file_outlined,
                              ),
                              title: Text(m.localPath.split('/').last),
                              subtitle: Text(
                                '${m.mimeType} • ${(m.fileSizeBytes / 1024).toStringAsFixed(1)} KB',
                              ),
                            ),
                          );
                        },
                      ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
