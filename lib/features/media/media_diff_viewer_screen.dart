import 'dart:io';
import 'package:flutter/material.dart';
import 'package:imageboard_models/imageboard_models.dart';

import 'orbixa_cached_image.dart';
import 'orbixa_local_image.dart';

/// Side-by-side comparison mode supporting a draggable split-screen
/// before/after slider and synchronized zoom-and-pan.
class MediaDiffViewerScreen extends StatefulWidget {
  const MediaDiffViewerScreen({
    super.key,
    required this.left,
    required this.right,
  });

  final Attachment left;
  final Attachment right;

  @override
  State<MediaDiffViewerScreen> createState() => _MediaDiffViewerScreenState();
}

class _MediaDiffViewerScreenState extends State<MediaDiffViewerScreen> {
  bool _splitMode = true;
  double _splitFraction = 0.5;
  final TransformationController _syncTransform = TransformationController();

  @override
  void dispose() {
    _syncTransform.dispose();
    super.dispose();
  }

  Widget _buildImage(Attachment att) {
    final isLocal =
        !att.mediaUrl.startsWith('http://') &&
        !att.mediaUrl.startsWith('https://');
    if (isLocal) {
      final path = att.mediaUrl.startsWith('file://')
          ? Uri.parse(att.mediaUrl).toFilePath()
          : att.mediaUrl;
      final file = File(path);
      if (file.existsSync()) {
        return OrbixaLocalImage(
          blurInStealth: false,
          file: file,
          fit: BoxFit.contain,
          errorWidget: const Center(
            child: Icon(Icons.broken_image_outlined, size: 40),
          ),
        );
      }
    }
    return OrbixaCachedImage(
      blurInStealth: false,
      url: att.mediaUrl,
      fallbackUrl: att.thumbnailUrl,
      fit: BoxFit.contain,
      errorWidget: const Center(
        child: Icon(Icons.broken_image_outlined, size: 40),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black.withValues(alpha: 0.78),
        foregroundColor: Colors.white,
        title: const Text('Side-by-Side Diff'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.compare_rounded, size: 16),
                  label: Text('Slider'),
                ),
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.view_column_rounded, size: 16),
                  label: Text('Sync Pan'),
                ),
              ],
              selected: {_splitMode},
              onSelectionChanged: (s) => setState(() => _splitMode = s.first),
            ),
          ),
          IconButton(
            tooltip: 'Reset Zoom',
            icon: const Icon(Icons.zoom_out_map_rounded),
            onPressed: () => _syncTransform.value = Matrix4.identity(),
          ),
        ],
      ),
      body: _splitMode
          ? LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final dividerX = (_splitFraction * width).clamp(
                  24.0,
                  width - 24.0,
                );
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragUpdate: (details) {
                    if (width <= 0) return;
                    setState(() {
                      _splitFraction =
                          (_splitFraction + details.delta.dx / width).clamp(
                            0.05,
                            0.95,
                          );
                    });
                  },
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      InteractiveViewer(
                        transformationController: _syncTransform,
                        minScale: 0.5,
                        maxScale: 6.0,
                        child: Center(child: _buildImage(widget.right)),
                      ),
                      ClipRect(
                        clipper: _HorizontalSplitClipper(dividerX),
                        child: InteractiveViewer(
                          transformationController: _syncTransform,
                          minScale: 0.5,
                          maxScale: 6.0,
                          child: Center(child: _buildImage(widget.left)),
                        ),
                      ),
                      Positioned(
                        left: dividerX - 1.5,
                        top: 0,
                        bottom: 0,
                        child: Container(width: 3, color: colors.primary),
                      ),
                      Positioned(
                        left: dividerX - 18,
                        top: constraints.maxHeight / 2 - 18,
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: colors.primary,
                            shape: BoxShape.circle,
                            boxShadow: const [
                              BoxShadow(blurRadius: 6, color: Colors.black54),
                            ],
                          ),
                          child: Icon(
                            Icons.drag_indicator_rounded,
                            color: colors.onPrimary,
                            size: 20,
                          ),
                        ),
                      ),
                      Positioned(
                        left: 12,
                        bottom: 12,
                        child: _DiffBadge(
                          label: 'A: ${widget.left.fullFilename}',
                        ),
                      ),
                      Positioned(
                        right: 12,
                        bottom: 12,
                        child: _DiffBadge(
                          label: 'B: ${widget.right.fullFilename}',
                        ),
                      ),
                    ],
                  ),
                );
              },
            )
          : Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      Expanded(
                        child: InteractiveViewer(
                          transformationController: _syncTransform,
                          minScale: 0.5,
                          maxScale: 6.0,
                          child: Center(child: _buildImage(widget.left)),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(6),
                        child: _DiffBadge(
                          label: 'A: ${widget.left.fullFilename}',
                        ),
                      ),
                    ],
                  ),
                ),
                Container(width: 1, color: Colors.white24),
                Expanded(
                  child: Column(
                    children: [
                      Expanded(
                        child: InteractiveViewer(
                          transformationController: _syncTransform,
                          minScale: 0.5,
                          maxScale: 6.0,
                          child: Center(child: _buildImage(widget.right)),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(6),
                        child: _DiffBadge(
                          label: 'B: ${widget.right.fullFilename}',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _HorizontalSplitClipper extends CustomClipper<Rect> {
  const _HorizontalSplitClipper(this.width);

  final double width;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, width, size.height);

  @override
  bool shouldReclip(_HorizontalSplitClipper oldClipper) =>
      oldClipper.width != width;
}

class _DiffBadge extends StatelessWidget {
  const _DiffBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white, fontSize: 11),
      ),
    );
  }
}
