import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/orbixa_icons.dart';
import '../../app/providers.dart';
import '../../platform/pencil_bridge.dart';

/// Listens for Apple Pencil Pro gestures and draws the hover card and palette.
class PencilHost extends ConsumerStatefulWidget {
  const PencilHost({
    super.key,
    required this.child,
    required this.onBookmark,
    required this.onRefresh,
    required this.onOpenSearch,
  });

  final Widget child;
  final VoidCallback onBookmark;
  final VoidCallback onRefresh;
  final VoidCallback onOpenSearch;

  @override
  ConsumerState<PencilHost> createState() => _PencilHostState();
}

class _PencilHostState extends ConsumerState<PencilHost> {
  StreamSubscription<PencilEvent>? _subscription;
  Offset? _paletteAt;
  double? _rollAnchor;
  double _rollBase = 0;

  @override
  void initState() {
    super.initState();
    _subscription = const PencilBridge().events().listen(_onEvent);
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  void _onEvent(PencilEvent event) {
    if (!mounted) return;
    switch (event.type) {
      case 'hover':
        ref.read(pencilHoverProvider.notifier).state = event;
        _applyBarrelRoll(event);
      case 'hoverEnd':
        ref.read(pencilHoverProvider.notifier).state = null;
        ref.read(pencilHoverThreadProvider.notifier).state = null;
        _rollAnchor = null;
      case 'tap':
        if (event.preferred == 'ignore') return;
        _runTap(ref.read(pencilDoubleTapActionProvider));
        _feedback(event.position);
      case 'squeeze':
        if (event.preferred == 'ignore') return;
        if (event.phase != 'ended') return;
        _runSqueeze(ref.read(pencilSqueezeActionProvider), event.position);
        _feedback(event.position);
    }
  }

  void _applyBarrelRoll(PencilEvent event) {
    if (!ref.read(pencilBarrelRollProvider)) return;
    final anchor = _rollAnchor;
    if (anchor == null) {
      _rollAnchor = event.roll;
      _rollBase = ref.read(pencilMediaRollProvider);
      return;
    }
    ref.read(pencilMediaRollProvider.notifier).state =
        _rollBase + (event.roll - anchor);
  }

  void _runTap(String action) {
    switch (action) {
      case 'bookmark':
        widget.onBookmark();
      case 'nextMedia':
        _command('nextMedia');
      case 'jumpTop':
        _command('jumpTop');
      default:
        _command('mediaOnly');
    }
  }

  void _runSqueeze(String action, Offset position) {
    switch (action) {
      case 'bookmark':
        widget.onBookmark();
      case 'mediaOnly':
        _command('mediaOnly');
      case 'refresh':
        widget.onRefresh();
      default:
        setState(() => _paletteAt = position);
    }
  }

  void _command(String command) {
    ref.read(threadCommandProvider.notifier).state = command;
    ref.read(threadCommandTickProvider.notifier).state++;
  }

  void _feedback(Offset position) {
    if (!ref.read(pencilHapticsProvider)) return;
    unawaited(const PencilBridge().haptic(position));
  }

  @override
  Widget build(BuildContext context) {
    final hover = ref.watch(pencilHoverProvider);
    final hoveredThread = ref.watch(pencilHoverThreadProvider);
    final showPreview =
        ref.watch(pencilHoverPreviewProvider) &&
        hover != null &&
        hoveredThread != null;
    final paletteAt = _paletteAt;
    final size = MediaQuery.sizeOf(context);
    return Stack(
      children: [
        widget.child,
        if (showPreview)
          Positioned(
            left: (hover.position.dx + 18).clamp(8, size.width - 280),
            top: (hover.position.dy + 18).clamp(8, size.height - 120),
            child: IgnorePointer(
              child: _HoverCard(
                title: hoveredThread,
                roll: hover.roll,
                altitude: hover.altitude,
              ),
            ),
          ),
        if (paletteAt != null)
          Positioned(
            left: (paletteAt.dx - 24).clamp(8, size.width - 340),
            top: (paletteAt.dy - 24).clamp(8, size.height - 80),
            child: _PencilPalette(
              onDismiss: () => setState(() => _paletteAt = null),
              onBookmark: () {
                widget.onBookmark();
                setState(() => _paletteAt = null);
              },
              onMediaOnly: () {
                _command('mediaOnly');
                setState(() => _paletteAt = null);
              },
              onRefresh: () {
                widget.onRefresh();
                setState(() => _paletteAt = null);
              },
              onJumpBottom: () {
                _command('jumpBottom');
                setState(() => _paletteAt = null);
              },
              onSearch: () {
                widget.onOpenSearch();
                setState(() => _paletteAt = null);
              },
            ),
          ),
      ],
    );
  }
}

class _HoverCard extends StatelessWidget {
  const _HoverCard({
    required this.title,
    required this.roll,
    required this.altitude,
  });

  final String title;
  final double roll;
  final double altitude;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final rollDegrees = (roll * 180 / 3.1415926535).round();
    final tiltDegrees = (altitude * 180 / 3.1415926535).round();
    return Material(
      elevation: 6,
      color: colors.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              Text(
                'Roll $rollDegrees° · Tilt $tiltDegrees°',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PencilPalette extends StatelessWidget {
  const _PencilPalette({
    required this.onDismiss,
    required this.onBookmark,
    required this.onMediaOnly,
    required this.onRefresh,
    required this.onJumpBottom,
    required this.onSearch,
  });

  final VoidCallback onDismiss;
  final VoidCallback onBookmark;
  final VoidCallback onMediaOnly;
  final VoidCallback onRefresh;
  final VoidCallback onJumpBottom;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget action(IconData icon, String label, VoidCallback onTap) {
      return IconButton(
        tooltip: label,
        iconSize: 26,
        constraints: const BoxConstraints.tightFor(width: 52, height: 52),
        onPressed: onTap,
        icon: Icon(icon),
      );
    }

    return Material(
      elevation: 8,
      color: colors.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            action(OrbixaIcons.bookmark, 'Bookmark', onBookmark),
            action(OrbixaIcons.gallery, 'Media only', onMediaOnly),
            action(OrbixaIcons.refresh, 'Refresh', onRefresh),
            action(OrbixaIcons.arrowDown, 'Jump to bottom', onJumpBottom),
            action(OrbixaIcons.search, 'Search', onSearch),
            action(OrbixaIcons.close, 'Close Pencil palette', onDismiss),
          ],
        ),
      ),
    );
  }
}
