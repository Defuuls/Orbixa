import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/providers.dart';
import '../../platform/platform_bridge.dart';

/// Dedicated Media tab showing local downloaded media, gallery export, and cache stats.
class MediaLibraryPane extends ConsumerWidget {
  const MediaLibraryPane({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mediaFiles = ref.watch(databaseProvider).getMediaFiles();

    if (mediaFiles.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'No local media files yet.\nDownload images or videos from any thread to manage them here.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 200,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 0.85,
      ),
      itemCount: mediaFiles.length,
      itemBuilder: (context, index) {
        final item = mediaFiles[index];
        final file = File(item.localPath);
        final isImage = item.mimeType.startsWith('image/');

        return Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: isImage && file.existsSync()
                    ? Image.file(file, fit: BoxFit.cover)
                    : Container(
                        color: Colors.black26,
                        child: Icon(
                          item.mimeType.startsWith('video/')
                              ? Icons.videocam_rounded
                              : Icons.insert_drive_file_outlined,
                          size: 42,
                        ),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.localPath.split('/').last,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        item.exportedToGallery
                            ? Icons.check_circle_outline
                            : Icons.ios_share_rounded,
                        size: 18,
                      ),
                      tooltip: 'Export to Device Gallery',
                      onPressed: () async {
                        final ok = await const PlatformBridge().exportToGallery(
                          item.localPath,
                          item.mimeType,
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                ok
                                    ? 'Exported to device gallery'
                                    : 'Gallery export unavailable on this platform',
                              ),
                            ),
                          );
                        }
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
