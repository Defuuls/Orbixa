import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:path/path.dart' as p;

import '../../app/providers.dart';
import '../../app/widgets/orbixa_status_view.dart';
import '../../services/contact_sheet_exporter.dart';
import 'hover_scrub_video_thumbnail.dart';
import 'library_video_poster.dart';
import 'media_diff_viewer_screen.dart';
import 'media_route.dart';
import 'orbixa_local_image.dart';

String? _wallThumbnailUrl(WallMediaEntry entry) {
  if (entry.mediaKind != 'video') return null;
  final poster = libraryVideoPosterFile(entry.localPath);
  if (poster != null) return Uri.file(poster.path).toString();
  return entry.thumbnailUrl;
}

/// Dynamic SQLite-backed collections based on aspect ratio, resolution, and media type.
enum SmartMediaCollection {
  all('All Media'),
  ultrawideDesktop('Ultrawide / Desktop'),
  mobileVerticals('Mobile Verticals'),
  loopingClips('Looping Clips'),
  highResOriginals('High-Res Originals');

  const SmartMediaCollection(this.label);
  final String label;
}

bool matchesSmartCollection(
  WallMediaEntry entry,
  SmartMediaCollection collection,
) {
  switch (collection) {
    case SmartMediaCollection.all:
      return true;
    case SmartMediaCollection.ultrawideDesktop:
      return entry.mediaKind != 'video' &&
          (entry.width ?? 0) >= 1920 &&
          entry.aspectRatio >= 1.6;
    case SmartMediaCollection.mobileVerticals:
      return entry.mediaKind != 'video' &&
          entry.aspectRatio <= 0.75 &&
          (entry.height ?? 0) >= 1000;
    case SmartMediaCollection.loopingClips:
      return entry.mediaKind == 'video';
    case SmartMediaCollection.highResOriginals:
      return (entry.width ?? 0) >= 2000 ||
          (entry.height ?? 0) >= 2000 ||
          entry.fileSizeBytes >= 2 * 1024 * 1024;
  }
}

/// Cross-archive media stream stripping away text and displaying all locally
/// archived images/videos in a responsive aspect-ratio masonry wall.
class MasonryWallPane extends ConsumerStatefulWidget {
  const MasonryWallPane({super.key, this.onBrowseBoards});

  final VoidCallback? onBrowseBoards;

  @override
  ConsumerState<MasonryWallPane> createState() => _MasonryWallPaneState();
}

class _MasonryWallPaneState extends ConsumerState<MasonryWallPane> {
  String _boardFilter = '';
  String _kindFilter = ''; // '' | 'image' | 'video'
  String _orientationFilter = ''; // '' | 'portrait' | 'landscape' | 'square'
  SmartMediaCollection _collection = SmartMediaCollection.all;
  bool _selectMode = false;
  final Set<String> _selectedIds = <String>{};

  Future<void> _exportContactSheet(List<WallMediaEntry> selected) async {
    var includeNames = true;
    var includeDates = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Export Contact Sheet (${selected.length})'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CheckboxListTile(
                title: const Text('Include original filenames'),
                value: includeNames,
                onChanged: (v) =>
                    setDialogState(() => includeNames = v ?? true),
              ),
              CheckboxListTile(
                title: const Text('Include timestamps'),
                value: includeDates,
                onChanged: (v) =>
                    setDialogState(() => includeDates = v ?? false),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Export PNG'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    final root = ref.read(downloadsDirectoryProvider);
    final outPath = p.join(
      root,
      'orbixa_contact_sheet_${DateTime.now().millisecondsSinceEpoch}.png',
    );
    final file = await ContactSheetExporter.exportPng(
      entries: selected,
      outputPath: outPath,
      includeFilenames: includeNames,
      includeTimestamps: includeDates,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Contact sheet saved: ${p.basename(file.path)}')),
    );
    setState(() {
      _selectMode = false;
      _selectedIds.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(databaseProvider);
    final allMedia = db.getWallMedia();
    final boards =
        allMedia
            .map((e) => e.boardId)
            .where((b) => b.isNotEmpty)
            .toSet()
            .toList()
          ..sort();

    final baseFiltered = db.getWallMedia(
      boardId: _boardFilter.isEmpty ? null : _boardFilter,
      mediaKind: _kindFilter.isEmpty ? null : _kindFilter,
      orientation: _orientationFilter.isEmpty ? null : _orientationFilter,
    );
    final filtered = _collection == SmartMediaCollection.all
        ? baseFiltered
        : baseFiltered
              .where((e) => matchesSmartCollection(e, _collection))
              .toList();

    final hasActiveFilters =
        _boardFilter.isNotEmpty ||
        _kindFilter.isNotEmpty ||
        _orientationFilter.isNotEmpty ||
        _collection != SmartMediaCollection.all;

    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: Row(
            children: [
              DropdownButton<String>(
                value: boards.contains(_boardFilter) ? _boardFilter : '',
                underline: const SizedBox.shrink(),
                isDense: true,
                items: [
                  const DropdownMenuItem(value: '', child: Text('All Boards')),
                  ...boards.map(
                    (b) => DropdownMenuItem(value: b, child: Text('/$b/')),
                  ),
                ],
                onChanged: (v) => setState(() => _boardFilter = v ?? ''),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('All'),
                selected: _kindFilter.isEmpty,
                onSelected: (_) => setState(() => _kindFilter = ''),
              ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: const Text('Images'),
                selected: _kindFilter == 'image',
                onSelected: (_) => setState(() => _kindFilter = 'image'),
              ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: const Text('WebM/MP4'),
                selected: _kindFilter == 'video',
                onSelected: (_) => setState(() => _kindFilter = 'video'),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Portrait'),
                selected: _orientationFilter == 'portrait',
                onSelected: (s) =>
                    setState(() => _orientationFilter = s ? 'portrait' : ''),
              ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: const Text('Landscape'),
                selected: _orientationFilter == 'landscape',
                onSelected: (s) =>
                    setState(() => _orientationFilter = s ? 'landscape' : ''),
              ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: const Text('Square'),
                selected: _orientationFilter == 'square',
                onSelected: (s) =>
                    setState(() => _orientationFilter = s ? 'square' : ''),
              ),
              const SizedBox(width: 8),
              FilterChip(
                avatar: const Icon(Icons.checklist_rounded, size: 16),
                label: Text(_selectMode ? 'Done' : 'Select'),
                selected: _selectMode,
                onSelected: (v) => setState(() {
                  _selectMode = v;
                  if (!v) _selectedIds.clear();
                }),
              ),
              if (_boardFilter.isNotEmpty ||
                  _kindFilter.isNotEmpty ||
                  _orientationFilter.isNotEmpty ||
                  _collection != SmartMediaCollection.all) ...[
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Reset Filters',
                  icon: const Icon(Icons.filter_alt_off_outlined, size: 20),
                  onPressed: () => setState(() {
                    _boardFilter = '';
                    _kindFilter = '';
                    _orientationFilter = '';
                    _collection = SmartMediaCollection.all;
                  }),
                ),
              ],
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: Row(
            children: SmartMediaCollection.values.map((c) {
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(c.label),
                  selected: _collection == c,
                  onSelected: (_) => setState(() => _collection = c),
                ),
              );
            }).toList(),
          ),
        ),
        if (_selectMode)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${_selectedIds.length} selected',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                FilledButton.tonalIcon(
                  onPressed: _selectedIds.length == 2
                      ? () {
                          final picked = filtered
                              .where((e) => _selectedIds.contains(e.id))
                              .map(
                                (e) => Attachment(
                                  attachmentId: e.attachmentId,
                                  sourceId: e.sourceId,
                                  boardId: e.boardId,
                                  threadId: e.threadId,
                                  postId: e.postId,
                                  filename: e.filename,
                                  extension: e.extension,
                                  mimeType: e.mimeType,
                                  mediaUrl: Uri.file(e.localPath).toString(),
                                  thumbnailUrl: _wallThumbnailUrl(e),
                                  fileSizeBytes: e.fileSizeBytes,
                                  width: e.width,
                                  height: e.height,
                                  mediaKind: e.mediaKind == 'video'
                                      ? MediaKind.video
                                      : MediaKind.image,
                                ),
                              )
                              .toList();
                          if (picked.length == 2) {
                            Navigator.of(context, rootNavigator: true).push(
                              MaterialPageRoute<void>(
                                builder: (_) => MediaDiffViewerScreen(
                                  left: picked[0],
                                  right: picked[1],
                                ),
                              ),
                            );
                          }
                        }
                      : null,
                  icon: const Icon(Icons.compare_rounded, size: 16),
                  label: const Text('Compare Diff (2)'),
                ),
                FilledButton.tonalIcon(
                  onPressed: _selectedIds.isNotEmpty
                      ? () => _exportContactSheet(
                          filtered
                              .where((e) => _selectedIds.contains(e.id))
                              .toList(),
                        )
                      : null,
                  icon: const Icon(Icons.grid_on_rounded, size: 16),
                  label: const Text('Contact Sheet PNG'),
                ),
              ],
            ),
          ),
        Expanded(
          child: filtered.isEmpty
              ? OrbixaStatusView(
                  icon: Icons.grid_view_rounded,
                  title: hasActiveFilters
                      ? 'No archived media matches these filters'
                      : 'Masonry Wall is empty',
                  message: hasActiveFilters
                      ? 'Try clearing your board, type, or orientation filters.'
                      : 'Archive a thread or save media locally to build your visual wall.',
                  actionLabel: hasActiveFilters
                      ? 'Reset Filters'
                      : (widget.onBrowseBoards != null
                            ? 'Browse Boards'
                            : null),
                  onAction: hasActiveFilters
                      ? () => setState(() {
                          _boardFilter = '';
                          _kindFilter = '';
                          _orientationFilter = '';
                          _collection = SmartMediaCollection.all;
                        })
                      : widget.onBrowseBoards,
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = (constraints.maxWidth / 190).floor().clamp(
                      2,
                      6,
                    );
                    final colBuckets = List.generate(
                      columns,
                      (_) => <({int index, WallMediaEntry item})>[],
                    );
                    final colHeights = List<double>.filled(columns, 0);

                    for (var i = 0; i < filtered.length; i++) {
                      final entry = filtered[i];
                      var minCol = 0;
                      for (var c = 1; c < columns; c++) {
                        if (colHeights[c] < colHeights[minCol]) {
                          minCol = c;
                        }
                      }
                      colBuckets[minCol].add((index: i, item: entry));
                      colHeights[minCol] +=
                          1.0 / entry.aspectRatio.clamp(0.4, 2.5);
                    }

                    final attachments = filtered
                        .map(
                          (e) => Attachment(
                            attachmentId: e.attachmentId,
                            sourceId: e.sourceId,
                            boardId: e.boardId,
                            threadId: e.threadId,
                            postId: e.postId,
                            filename: e.filename,
                            extension: e.extension,
                            mimeType: e.mimeType,
                            mediaUrl: Uri.file(e.localPath).toString(),
                            thumbnailUrl: _wallThumbnailUrl(e),
                            fileSizeBytes: e.fileSizeBytes,
                            width: e.width,
                            height: e.height,
                            mediaKind: e.mediaKind == 'video'
                                ? MediaKind.video
                                : MediaKind.image,
                          ),
                        )
                        .toList();

                    return SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        10,
                        10,
                        10,
                        10 + MediaQuery.paddingOf(context).bottom,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: List.generate(columns, (colIndex) {
                          final items = colBuckets[colIndex];
                          return Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(
                                left: colIndex == 0 ? 0 : 4,
                                right: colIndex == columns - 1 ? 0 : 4,
                              ),
                              child: Column(
                                children: items.map((pair) {
                                  final entry = pair.item;
                                  final aspect = entry.aspectRatio.clamp(
                                    0.45,
                                    2.2,
                                  );
                                  final isVideo = entry.mediaKind == 'video';
                                  final file = File(entry.localPath);
                                  final attachmentObj = attachments[pair.index];
                                  final Widget thumb = isVideo
                                      ? (attachmentObj.thumbnailUrl != null &&
                                                attachmentObj
                                                    .thumbnailUrl!
                                                    .isNotEmpty
                                            ? HoverScrubVideoThumbnail(
                                                attachment: attachmentObj,
                                                width: double.infinity,
                                                height: double.infinity,
                                                fit: BoxFit.cover,
                                              )
                                            : const Center(
                                                child: Icon(
                                                  Icons.videocam_rounded,
                                                ),
                                              ))
                                      : (file.existsSync()
                                            ? OrbixaLocalImage(
                                                file: file,
                                                fit: BoxFit.cover,
                                                errorWidget: const Center(
                                                  child: Icon(
                                                    Icons.broken_image_outlined,
                                                  ),
                                                ),
                                              )
                                            : const Center(
                                                child: Icon(
                                                  Icons.image_outlined,
                                                ),
                                              ));

                                  final isSelected = _selectedIds.contains(
                                    entry.id,
                                  );
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: InkWell(
                                        onLongPress: () => setState(() {
                                          _selectMode = true;
                                          _selectedIds.add(entry.id);
                                        }),
                                        onTap: () {
                                          if (_selectMode) {
                                            setState(() {
                                              if (isSelected) {
                                                _selectedIds.remove(entry.id);
                                              } else {
                                                _selectedIds.add(entry.id);
                                              }
                                            });
                                            return;
                                          }
                                          unawaited(
                                            openOrbixaMedia(
                                              context,
                                              sourceId: entry.sourceId,
                                              boardId: entry.boardId,
                                              threadId: entry.threadId,
                                              attachmentId: entry.attachmentId,
                                              attachments: attachments,
                                              initialIndex: pair.index,
                                            ),
                                          );
                                        },
                                        child: AspectRatio(
                                          aspectRatio: aspect,
                                          child: Stack(
                                            fit: StackFit.expand,
                                            children: [
                                              Container(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .surfaceContainerHighest,
                                                child: thumb,
                                              ),
                                              if (_selectMode)
                                                Positioned(
                                                  right: 6,
                                                  top: 6,
                                                  child: CircleAvatar(
                                                    radius: 12,
                                                    backgroundColor: isSelected
                                                        ? Theme.of(
                                                            context,
                                                          ).colorScheme.primary
                                                        : Colors.black54,
                                                    child: Icon(
                                                      isSelected
                                                          ? Icons.check_rounded
                                                          : Icons
                                                                .circle_outlined,
                                                      size: 14,
                                                      color: Colors.white,
                                                    ),
                                                  ),
                                                ),
                                              if (entry.boardId.isNotEmpty)
                                                Positioned(
                                                  left: 6,
                                                  bottom: 6,
                                                  child: Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 6,
                                                          vertical: 2,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: Colors.black
                                                          .withValues(
                                                            alpha: 0.65,
                                                          ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            6,
                                                          ),
                                                    ),
                                                    child: Text(
                                                      '/${entry.boardId}/',
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ),
                          );
                        }),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
