import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Pull-to-refresh control that draws the Orbixa compass outline.
///
/// While the reader pulls, the outline fills with the drag. While [onRefresh]
/// is in flight, the completed outline glows. The glyph hides when refresh
/// ends or the pull is released before the trigger distance.
class OrbixaRefreshIndicator extends StatefulWidget {
  const OrbixaRefreshIndicator({
    super.key,
    required this.onRefresh,
    required this.child,
    this.notificationPredicate = defaultScrollNotificationPredicate,
  });

  /// Called when the reader releases a pull past the trigger distance.
  final RefreshCallback onRefresh;

  /// Scrollable content. Must use always-scrollable physics so a short list
  /// can still overscroll at the top.
  final Widget child;

  /// Which scroll notifications start a pull. Defaults to depth 0.
  final ScrollNotificationPredicate notificationPredicate;

  /// Distance as a fraction of the viewport that arms refresh.
  static const double dragTriggerFraction = 0.25;

  @override
  State<OrbixaRefreshIndicator> createState() => _OrbixaRefreshIndicatorState();
}

enum _OrbixaRefreshMode { drag, armed, refresh }

class _OrbixaRefreshIndicatorState extends State<OrbixaRefreshIndicator>
    with SingleTickerProviderStateMixin {
  static const double _dragSizeFactorLimit = 1.5;

  late final AnimationController _glowController;
  _OrbixaRefreshMode? _mode;
  double? _dragOffset;
  double _viewportDimension = 0.0;
  Future<void>? _pendingRefresh;

  @override
  void initState() {
    super.initState();
    _glowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
  }

  @override
  void dispose() {
    _glowController.dispose();
    super.dispose();
  }

  bool _isVertical(ScrollNotification notification) {
    return axisDirectionToAxis(notification.metrics.axisDirection) ==
        Axis.vertical;
  }

  bool _shouldStart(ScrollNotification notification) {
    if (_mode != null || notification is! ScrollStartNotification) {
      return false;
    }
    if (notification.dragDetails == null) {
      return false;
    }
    return notification.metrics.extentBefore == 0.0;
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (!widget.notificationPredicate(notification) ||
        !_isVertical(notification)) {
      return false;
    }
    if (_mode == _OrbixaRefreshMode.refresh) {
      return false;
    }

    if (_shouldStart(notification)) {
      setState(() {
        _mode = _OrbixaRefreshMode.drag;
        _dragOffset = 0.0;
        _viewportDimension = notification.metrics.viewportDimension;
      });
      return false;
    }

    if (notification is ScrollUpdateNotification) {
      if (_mode == _OrbixaRefreshMode.drag ||
          _mode == _OrbixaRefreshMode.armed) {
        if (notification.metrics.extentBefore > 0.0) {
          _dismiss();
        } else {
          _dragOffset =
              (_dragOffset ?? 0.0) - (notification.scrollDelta ?? 0.0);
          _viewportDimension = notification.metrics.viewportDimension;
          _checkDragOffset(_viewportDimension);
        }
      }
      if (_mode == _OrbixaRefreshMode.armed &&
          notification.dragDetails == null) {
        // iOS bounce-back reports updates without drag details.
        unawaited(_startRefresh());
      }
      return false;
    }

    if (notification is OverscrollNotification) {
      if (_mode == _OrbixaRefreshMode.drag ||
          _mode == _OrbixaRefreshMode.armed) {
        _dragOffset = (_dragOffset ?? 0.0) - notification.overscroll;
        _viewportDimension = notification.metrics.viewportDimension;
        _checkDragOffset(_viewportDimension);
      }
      return false;
    }

    if (notification is ScrollEndNotification) {
      switch (_mode) {
        case _OrbixaRefreshMode.armed:
          unawaited(_startRefresh());
        case _OrbixaRefreshMode.drag:
          _dismiss();
        case _OrbixaRefreshMode.refresh:
        case null:
          break;
      }
    }
    return false;
  }

  void _checkDragOffset(double containerExtent) {
    final limit = containerExtent * _dragSizeFactorLimit;
    final next = (_dragOffset ?? 0.0).clamp(0.0, limit);
    final trigger =
        containerExtent * OrbixaRefreshIndicator.dragTriggerFraction;
    final nextMode = next >= trigger
        ? _OrbixaRefreshMode.armed
        : _OrbixaRefreshMode.drag;
    if (next != _dragOffset || nextMode != _mode) {
      setState(() {
        _dragOffset = next;
        _mode = nextMode;
      });
    }
  }

  void _dismiss() {
    if (_mode == null && _dragOffset == null) return;
    setState(() {
      _mode = null;
      _dragOffset = null;
    });
  }

  Future<void> _startRefresh() async {
    if (_mode == _OrbixaRefreshMode.refresh) return;
    setState(() {
      _mode = _OrbixaRefreshMode.refresh;
    });
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (!reduceMotion) {
      _glowController.repeat(reverse: true);
    } else {
      _glowController.value = 1.0;
    }
    final pending = widget.onRefresh();
    _pendingRefresh = pending;
    try {
      await pending;
    } finally {
      if (identical(_pendingRefresh, pending) && mounted) {
        _pendingRefresh = null;
        _glowController
          ..stop()
          ..value = 0.0;
        setState(() {
          _mode = null;
          _dragOffset = null;
        });
      }
    }
  }

  double _pullProgress() {
    if (_mode == _OrbixaRefreshMode.refresh) return 1.0;
    final viewport = _viewportDimension > 0
        ? _viewportDimension
        : MediaQuery.sizeOf(context).height;
    final trigger = viewport * OrbixaRefreshIndicator.dragTriggerFraction;
    if (trigger <= 0) return 0.0;
    return ((_dragOffset ?? 0.0) / trigger).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final progress = _pullProgress();
    final glowing = _mode == _OrbixaRefreshMode.refresh;
    final visible = _mode != null && (progress > 0.02 || glowing);

    return NotificationListener<ScrollNotification>(
      onNotification: _handleScrollNotification,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (visible)
            Positioned(
              top: 10 + 18 * progress,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: Opacity(
                    opacity: glowing ? 1.0 : progress.clamp(0.35, 1.0),
                    child: AnimatedBuilder(
                      animation: _glowController,
                      builder: (context, _) {
                        return OrbixaRefreshGlyph(
                          progress: progress,
                          glowing: glowing,
                          glowT: glowing ? _glowController.value : 0.0,
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Outline of the Orbixa compass used as the pull-to-refresh glyph.
class OrbixaRefreshGlyph extends StatelessWidget {
  const OrbixaRefreshGlyph({
    super.key,
    required this.progress,
    required this.glowing,
    this.glowT = 0.0,
    this.size = 36,
  });

  /// How much of the outline is drawn, from 0 to 1.
  final double progress;

  /// True while a refresh is in flight.
  final bool glowing;

  /// Glow pulse in 0..1. Ignored when [glowing] is false.
  final double glowT;

  final double size;

  static const Key glyphKey = ValueKey<String>('orbixa_refresh_glyph');

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      key: glyphKey,
      label: glowing ? 'Refreshing' : 'Pull to refresh',
      liveRegion: glowing,
      child: CustomPaint(
        size: Size.square(size),
        painter: OrbixaCompassOutlinePainter(
          progress: progress.clamp(0.0, 1.0),
          glowing: glowing,
          glowT: glowT.clamp(0.0, 1.0),
          color: colors.onSurface,
        ),
      ),
    );
  }
}

/// Builds a simplified outline of `assets/icons/orbixa_compass_icon.png`.
Path orbixaCompassOutlinePath(Size size) {
  final center = Offset(size.width / 2, size.height / 2);
  final radius = size.shortestSide / 2;
  final path = Path()
    ..addOval(Rect.fromCircle(center: center, radius: radius * 0.92))
    ..addOval(Rect.fromCircle(center: center, radius: radius * 0.40));

  path.addPath(
    _fourPointStar(center, radius * 0.78, radius * 0.18),
    Offset.zero,
  );
  path.addOval(
    Rect.fromCenter(
      center: center,
      width: radius * 1.78,
      height: radius * 0.58,
    ),
  );

  final tilted = Path()
    ..addOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: radius * 1.62,
        height: radius * 0.50,
      ),
    );
  final matrix = Matrix4.identity()
    ..translateByDouble(center.dx, center.dy, 0, 1)
    ..rotateZ(0.72);
  path.addPath(tilted.transform(matrix.storage), Offset.zero);

  const ticks = 4;
  for (var i = 0; i < ticks; i++) {
    final angle = -math.pi / 2 + i * math.pi / 2;
    final inner = radius * 0.46;
    final outer = radius * 0.62;
    path
      ..moveTo(
        center.dx + inner * math.cos(angle),
        center.dy + inner * math.sin(angle),
      )
      ..lineTo(
        center.dx + outer * math.cos(angle),
        center.dy + outer * math.sin(angle),
      );
  }
  return path;
}

Path _fourPointStar(Offset center, double outer, double inner) {
  final path = Path();
  for (var i = 0; i < 8; i++) {
    final angle = -math.pi / 2 + i * math.pi / 4;
    final r = i.isEven ? outer : inner;
    final point = Offset(
      center.dx + r * math.cos(angle),
      center.dy + r * math.sin(angle),
    );
    if (i == 0) {
      path.moveTo(point.dx, point.dy);
    } else {
      path.lineTo(point.dx, point.dy);
    }
  }
  path.close();
  return path;
}

/// Strokes the compass outline up to [progress], with an optional glow.
class OrbixaCompassOutlinePainter extends CustomPainter {
  const OrbixaCompassOutlinePainter({
    required this.progress,
    required this.glowing,
    required this.glowT,
    required this.color,
  });

  final double progress;
  final bool glowing;
  final double glowT;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final outline = orbixaCompassOutlinePath(size);
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2;
    final p = glowing ? 1.0 : progress.clamp(0.0, 1.0);

    // X-style split-and-snap: contours separate along alternating vectors while
    // pulling and snap tightly shut as progress reaches 1.0.
    final splitFactor = glowing ? 0.0 : Curves.easeOut.transform(1.0 - p);
    final splitDistance = splitFactor * radius * 0.34;
    final snapScale = glowing
        ? 1.0 + math.sin(glowT * math.pi) * 0.06
        : 0.88 + 0.12 * Curves.easeOutBack.transform(p).clamp(0.0, 1.08);

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(snapScale);
    if (!glowing && splitFactor > 0) {
      canvas.rotate(-splitFactor * 0.24);
    }
    canvas.translate(-center.dx, -center.dy);

    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color.withValues(alpha: 0.18);
    canvas.drawPath(outline, track);

    if (glowing) {
      final glow = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0 + glowT * 1.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color.withValues(alpha: 0.24 + glowT * 0.36)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 4.0 + glowT * 3.5);
      canvas.drawPath(outline, glow);
    }

    final drawn = _splitProgressPath(outline, p, splitDistance);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = glowing ? 1.85 : 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color.withValues(alpha: glowing ? 1.0 : 0.55 + p * 0.45);
    canvas.drawPath(drawn, stroke);
    canvas.restore();
  }

  Path _splitProgressPath(Path source, double amount, double splitDistance) {
    if (amount <= 0.0) return Path();
    if (amount >= 1.0 && splitDistance == 0.0) return source;
    final dest = Path();
    var idx = 0;
    for (final metric in source.computeMetrics()) {
      final segment = amount >= 1.0
          ? metric.extractPath(0, metric.length)
          : metric.extractPath(0, metric.length * amount);
      if (splitDistance > 0.0) {
        final angle = (idx * math.pi / 3) - math.pi / 4;
        final dx = math.cos(angle) * splitDistance;
        final dy = math.sin(angle) * splitDistance;
        dest.addPath(segment, Offset(dx, dy));
      } else {
        dest.addPath(segment, Offset.zero);
      }
      idx += 1;
    }
    return dest;
  }

  @override
  bool shouldRepaint(covariant OrbixaCompassOutlinePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.glowing != glowing ||
        oldDelegate.glowT != glowT ||
        oldDelegate.color != color;
  }
}
