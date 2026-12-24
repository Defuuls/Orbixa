import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'orbixa_logo.dart';

/// Pull-to-refresh control that draws the Orbixa star and orbit.
///
/// While the reader pulls, the star turns into place and both tubes fill with
/// the drag. While [onRefresh] is in flight, the orbit runs around the pulsing
/// star, or the mark stays lit and still when the device asks for less motion.
/// The glyph hides when refresh ends or the pull is released before the trigger
/// distance.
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

  late final AnimationController _controller;
  _OrbixaRefreshMode? _mode;
  double? _dragOffset;
  double _viewportDimension = 0.0;
  Future<void>? _pendingRefresh;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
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
    if (!MediaQuery.disableAnimationsOf(context)) _controller.repeat();
    final pending = widget.onRefresh();
    _pendingRefresh = pending;
    try {
      await pending;
    } finally {
      if (identical(_pendingRefresh, pending) && mounted) {
        _pendingRefresh = null;
        _controller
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
                      animation: _controller,
                      builder: (context, _) {
                        final turn = _controller.value;
                        return OrbixaRefreshGlyph(
                          progress: progress,
                          glowing: glowing,
                          // One pulse for each time around.
                          glowT: _controller.isAnimating
                              ? (1 - math.cos(turn * 2 * math.pi)) / 2
                              : 1.0,
                          orbitTurn: turn,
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

/// The Orbixa star and orbit used as the pull-to-refresh glyph.
class OrbixaRefreshGlyph extends StatelessWidget {
  const OrbixaRefreshGlyph({
    super.key,
    required this.progress,
    required this.glowing,
    this.glowT = 0.0,
    this.orbitTurn = 0.0,
    this.size = 40,
  });

  /// How much of the mark is drawn, from 0 to 1.
  final double progress;

  /// True while a refresh is in flight.
  final bool glowing;

  /// Glow pulse in 0..1. Ignored when [glowing] is false.
  final double glowT;

  /// How far the orbit has run around the star. Ignored when [glowing] is
  /// false.
  final double orbitTurn;

  final double size;

  static const Key glyphKey = ValueKey<String>('orbixa_refresh_glyph');

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: glyphKey,
      label: glowing ? 'Refreshing' : 'Pull to refresh',
      liveRegion: glowing,
      child: CustomPaint(
        size: Size.square(size),
        painter: OrbixaRefreshPainter(
          progress: glowing ? 1.0 : progress.clamp(0.0, 1.0),
          glowT: glowing ? glowT.clamp(0.0, 1.0) : 0.0,
          orbitTurn: glowing ? orbitTurn : 0.0,
          colors: orbixaMarkColors(Theme.of(context).brightness),
        ),
      ),
    );
  }
}

/// Draws the brand mark up to [progress] while the reader pulls: the star turns
/// into place as both tubes fill. During a refresh the orbit runs around the
/// star, and the star swells and brightens with [glowT].
class OrbixaRefreshPainter extends CustomPainter {
  const OrbixaRefreshPainter({
    required this.progress,
    required this.glowT,
    required this.orbitTurn,
    required this.colors,
  });

  final double progress;
  final double glowT;
  final double orbitTurn;
  final OrbixaMarkColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final left = 1 - Curves.easeOut.transform(progress);
    // A quarter turn ends on the same star, so it always lands upright.
    final star = _about(
      center,
      orbixaStarPath(size),
      turn: -left * math.pi / 2,
      scale: 1 - 0.35 * left + 0.08 * glowT,
    );
    final orbit = orbixaOrbitPath(size, turn: orbitTurn);

    if (progress < 1) {
      paintOrbixaMark(
        canvas,
        size,
        star: star,
        orbit: orbit,
        colors: colors,
        opacity: 0.2,
      );
    }
    paintOrbixaMark(
      canvas,
      size,
      star: _start(star, progress),
      orbit: _start(orbit, progress),
      colors: colors,
      // White has no room for a glow, so there the swell carries the pulse.
      glow: colors.glows ? 0.35 * progress + 0.55 * glowT : 0,
    );
  }

  Path _about(
    Offset center,
    Path path, {
    required double turn,
    required double scale,
  }) {
    final matrix = Matrix4.identity()
      ..translateByDouble(center.dx, center.dy, 0, 1)
      ..rotateZ(turn)
      ..scaleByDouble(scale, scale, 1, 1)
      ..translateByDouble(-center.dx, -center.dy, 0, 1);
    return path.transform(matrix.storage);
  }

  /// The first [amount] of [path], from 0 to 1.
  Path _start(Path path, double amount) {
    if (amount >= 1) return path;
    final drawn = Path();
    for (final metric in path.computeMetrics()) {
      drawn.addPath(metric.extractPath(0, metric.length * amount), Offset.zero);
    }
    return drawn;
  }

  @override
  bool shouldRepaint(covariant OrbixaRefreshPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.glowT != glowT ||
        oldDelegate.orbitTurn != orbitTurn ||
        oldDelegate.colors != colors;
  }
}
