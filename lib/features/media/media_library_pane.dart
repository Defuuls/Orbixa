import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../../app/app_router.dart';
import '../../app/format.dart';
import '../../app/providers.dart';
import '../../app/widgets/orbixa_status_view.dart';
import '../../app/widgets/orbixa_tab_strip.dart';
import '../../platform/platform_bridge.dart';
import 'clear_media_cache.dart';
import 'library_video_poster.dart';
import 'masonry_wall_pane.dart';
import 'media_route.dart';
import 'orbixa_cached_image.dart';
import 'orbixa_local_image.dart';

/// Dedicated Media tab showing local downloaded media, gallery export, and cache stats.
class MediaLibraryPane extends ConsumerStatefulWidget {
  const MediaLibraryPane({super.key});

  @override
  ConsumerState<MediaLibraryPane> createState() => _MediaLibraryPaneState();
}

class _MediaLibraryPaneState extends ConsumerState<MediaLibraryPane> {
  final Set<String> _exportingIds = <String>{};
  int _cacheSizeBytes = 0;
  bool _showWall = false;

  @override
  void initState() {
    super.initState();
    _refreshCacheSize();
  }

  Future<void> _refreshCacheSize() async {
    final size = await ref.read(diskMediaCacheProvider).currentSizeBytes();
    if (mounted) {
      setState(() => _cacheSizeBytes = size);
    }
  }

  Future<void> _clearCache() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear Image Cache?'),
        content: const Text(
          'Cached thumbnails and temporary images will be removed. Your saved downloads stay.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear Cache'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await clearOrbixaMediaCache(ref);
    if (!mounted) return;
    setState(() => _cacheSizeBytes = 0);
    ref.read(mediaFilesProvider.notifier).state = ref
        .read(databaseProvider)
        .getMediaFiles();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Media cache cleared')));
  }

  Future<void> _saveItemToFolder(MediaFile item) async {
    final file = File(item.localPath);
    if (!await file.exists()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('That file is no longer in the app.')),
        );
      }
      return;
    }
    final result = await ref
        .read(downloadLocationProvider.notifier)
        .copyToDeviceFolder(
          localPath: item.localPath,
          filename: item.localPath.split('/').last,
          mimeType: item.mimeType,
        );
    if (!mounted) return;
    final message = switch (result) {
      DeviceFolderCopy.saved => 'Saved a copy to the device folder.',
      DeviceFolderCopy.cancelled => 'No folder selected.',
      DeviceFolderCopy.failed => 'Could not save a copy to that folder.',
    };
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _exportItem(MediaFile item) async {
    if (_exportingIds.contains(item.id)) return;
    setState(() => _exportingIds.add(item.id));
    try {
      final ok = await const PlatformBridge().exportToGallery(
        item.localPath,
        item.mimeType,
      );
      if (ok) {
        ref
            .read(databaseProvider)
            .upsertMediaFile(
              MediaFile(
                id: item.id,
                attachmentId: item.attachmentId,
                sourceId: item.sourceId,
                localPath: item.localPath,
                mimeType: item.mimeType,
                fileSizeBytes: item.fileSizeBytes,
                sha256Hash: item.sha256Hash,
                createdAt: item.createdAt,
                width: item.width,
                height: item.height,
                exportedToGallery: true,
              ),
            );
        ref.read(mediaFilesProvider.notifier).state = ref
            .read(databaseProvider)
            .getMediaFiles();
      }
      if (mounted) {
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
    } finally {
      if (mounted) {
        setState(() => _exportingIds.remove(item.id));
      }
    }
  }

  Future<void> _deleteItem(MediaFile item) async {
    final file = File(item.localPath);
    if (await file.exists()) {
      try {
        await file.delete();
      } catch (_) {}
    }
    if (item.mimeType.startsWith('video/')) {
      await deleteLibraryVideoPoster(item.localPath);
    }
    ref.read(databaseProvider).deleteMediaFile(item.id);
    final current = ref.read(mediaFilesProvider);
    ref.read(mediaFilesProvider.notifier).state = current
        .where((m) => m.id != item.id)
        .toList();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Deleted ${item.localPath.split('/').last}')),
      );
    }
  }

  String? _posterOrRemoteThumb(MediaFile file) {
    final poster = libraryVideoPosterFile(file.localPath);
    if (poster != null) return Uri.file(poster.path).toString();
    return ref
        .read(databaseProvider)
        .getAttachmentThumbnailUrl(
          attachmentId: file.attachmentId,
          sourceId: file.sourceId,
        );
  }

  Attachment _toAttachment(MediaFile file) {
    final base = file.localPath.split('/').last;
    final dot = base.lastIndexOf('.');
    final filename = dot > 0 ? base.substring(0, dot) : base;
    final extension = dot > 0 && dot < base.length - 1
        ? base.substring(dot + 1)
        : '';
    final kind = file.mimeType.startsWith('video/')
        ? MediaKind.video
        : file.mimeType.startsWith('image/')
        ? MediaKind.image
        : MediaKind.unknown;
    final thumb = kind == MediaKind.video ? _posterOrRemoteThumb(file) : null;
    return Attachment(
      attachmentId: file.attachmentId,
      sourceId: file.sourceId,
      boardId: 'local',
      threadId: 'library',
      postId: file.id,
      filename: filename,
      extension: extension,
      mimeType: file.mimeType,
      mediaUrl: Uri.file(file.localPath).toString(),
      thumbnailUrl: thumb,
      fileSizeBytes: file.fileSizeBytes,
      width: file.width,
      height: file.height,
      sha256Hash: file.sha256Hash,
      mediaKind: kind,
    );
  }

  Widget _libraryThumb({
    required MediaFile item,
    required File file,
    required bool isImage,
    required bool isVideo,
    required bool exists,
    required ColorScheme colors,
  }) {
    if (isImage && exists) {
      return OrbixaLocalImage(
        file: file,
        fit: BoxFit.cover,
        errorWidget: Icon(
          Icons.broken_image_outlined,
          color: colors.onSurfaceVariant,
        ),
      );
    }
    if (isVideo && exists) {
      final poster = libraryVideoPosterFile(item.localPath);
      final remoteThumb = poster == null
          ? ref
                .read(databaseProvider)
                .getAttachmentThumbnailUrl(
                  attachmentId: item.attachmentId,
                  sourceId: item.sourceId,
                )
          : null;
      final posterChild = poster != null
          ? OrbixaLocalImage(
              file: poster,
              fit: BoxFit.cover,
              errorWidget: Icon(
                Icons.videocam_rounded,
                size: 42,
                color: colors.onSurfaceVariant,
              ),
            )
          : (remoteThumb != null && remoteThumb.isNotEmpty
                ? OrbixaCachedImage(
                    url: remoteThumb,
                    fit: BoxFit.cover,
                    errorWidget: Icon(
                      Icons.videocam_rounded,
                      size: 42,
                      color: colors.onSurfaceVariant,
                    ),
                  )
                : null);
      return Stack(
        fit: StackFit.expand,
        children: [
          if (posterChild != null)
            posterChild
          else
            ColoredBox(
              color: colors.surfaceContainerHighest,
              child: Icon(
                Icons.videocam_rounded,
                size: 42,
                color: colors.onSurfaceVariant,
              ),
            ),
          Positioned(
            right: 6,
            bottom: 6,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Padding(
                padding: EdgeInsets.all(3),
                child: Icon(
                  Icons.play_arrow_rounded,
                  size: 14,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      );
    }
    return ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Icon(
        isVideo ? Icons.videocam_rounded : Icons.insert_drive_file_outlined,
        size: 42,
        color: colors.onSurfaceVariant,
      ),
    );
  }

  void _openMediaViewer(
    BuildContext context,
    List<MediaFile> mediaFiles,
    int initialIndex,
  ) {
    final attachments = mediaFiles.map(_toAttachment).toList();
    if (attachments.isEmpty) return;
    final index = initialIndex.clamp(0, attachments.length - 1);
    final item = mediaFiles[index];
    final scope = ref
        .read(databaseProvider)
        .findCachedAttachmentScope(
          attachmentId: item.attachmentId,
          sourceId: item.sourceId,
        );
    unawaited(
      openOrbixaMedia(
        context,
        sourceId: item.sourceId,
        boardId: scope?.boardId ?? 'local',
        threadId: scope?.threadId ?? 'library',
        attachmentId: item.attachmentId,
        attachments: attachments,
        initialIndex: index,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mediaFiles = ref.watch(mediaFilesProvider);
    final totalMediaBytes = mediaFiles.fold<int>(
      0,
      (sum, m) => sum + m.fileSizeBytes,
    );
    final colors = Theme.of(context).colorScheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 8, 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${mediaFiles.length} files • ${formatBytes(totalMediaBytes)} (Cache: ${formatBytes(_cacheSizeBytes)})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Media tools',
                icon: Icon(
                  Icons.more_horiz_rounded,
                  size: 20,
                  color: colors.onSurfaceVariant,
                ),
                padding: EdgeInsets.zero,
                style: IconButton.styleFrom(
                  minimumSize: const Size(34, 34),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onSelected: (value) {
                  if (value == 'clear_cache') _clearCache();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'clear_cache',
                    child: Text('Clear Cache'),
                  ),
                ],
              ),
            ],
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: colors.outlineVariant)),
          ),
          child: OrbixaTabStrip<bool>(
            selected: _showWall,
            tabs: const {false: 'Grid', true: 'Wall'},
            onSelected: (v) => setState(() => _showWall = v),
          ),
        ),
        if (_showWall)
          const Expanded(child: MasonryWallPane())
        else
          Expanded(
            child: mediaFiles.isEmpty
                ? OrbixaStatusView(
                    icon: Icons.photo_library_outlined,
                    title: 'No Local Media',
                    message:
                        'Download images or videos from any thread to manage them here.',
                    actionLabel: 'Open Home',
                    onAction: () =>
                        GoRouter.maybeOf(context)?.go(AppTab.home.location),
                  )
                : GridView.builder(
                    padding: EdgeInsets.fromLTRB(
                      12,
                      12,
                      12,
                      12 + MediaQuery.paddingOf(context).bottom,
                    ),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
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
                      final isVideo = item.mimeType.startsWith('video/');
                      final exists = file.existsSync();
                      final canPreview = (isImage || isVideo) && exists;
                      final isExporting = _exportingIds.contains(item.id);

                      return Container(
                        decoration: BoxDecoration(
                          color: colors.surfaceContainer,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: colors.outlineVariant),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: InkWell(
                                onTap: canPreview
                                    ? () => _openMediaViewer(
                                        context,
                                        mediaFiles,
                                        index,
                                      )
                                    : null,
                                child: _libraryThumb(
                                  item: item,
                                  file: file,
                                  isImage: isImage,
                                  isVideo: isVideo,
                                  exists: exists,
                                  colors: colors,
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      item.localPath.split('/').last,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.labelSmall,
                                    ),
                                  ),
                                  if (isExporting)
                                    const SizedBox(
                                      width: 44,
                                      height: 44,
                                      child: Center(
                                        child: SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        ),
                                      ),
                                    )
                                  else ...[
                                    IconButton(
                                      icon: const Icon(
                                        Icons.folder_copy_outlined,
                                        size: 18,
                                      ),
                                      tooltip: 'Save to folder',
                                      constraints: const BoxConstraints(
                                        minWidth: 44,
                                        minHeight: 44,
                                      ),
                                      onPressed: () => _saveItemToFolder(item),
                                    ),
                                    IconButton(
                                      icon: Icon(
                                        item.exportedToGallery
                                            ? Icons.check_circle_outline
                                            : Icons.ios_share_rounded,
                                        size: 18,
                                      ),
                                      tooltip: 'Export to Device Gallery',
                                      constraints: const BoxConstraints(
                                        minWidth: 44,
                                        minHeight: 44,
                                      ),
                                      onPressed: () => _exportItem(item),
                                    ),
                                  ],
                                  IconButton(
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                      size: 18,
                                    ),
                                    tooltip: 'Delete',
                                    constraints: const BoxConstraints(
                                      minWidth: 44,
                                      minHeight: 44,
                                    ),
                                    onPressed: () => _deleteItem(item),
                                  ),
                                ],
                              ),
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
