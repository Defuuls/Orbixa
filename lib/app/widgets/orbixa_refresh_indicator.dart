import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'orbixa_logo.dart';

/// Pull-to-refresh control that draws the Orbixa star and orbit.
///
/// Pulling down opens a clean header gap above the list while the star turns
/// into place and both tubes fill with the drag. While [onRefresh] is in
/// flight, the gap holds open as the orbit runs around the pulsing star (or
/// stays lit and still when reduced motion is enabled). A reload that finishes
/// immediately still keeps that spin for [minSpinDuration], then the gap
/// collapses.
class OrbixaRefreshIndicator extends StatefulWidget {
  const OrbixaRefreshIndicator({
    super.key,
    required this.onRefresh,
    required this.child,
    this.notificationPredicate = defaultScrollNotificationPredicate,
    this.topInset = 0,
  });

  /// Called when the reader releases a pull past the trigger distance.
  final RefreshCallback onRefresh;

  /// Scrollable content. Must use always-scrollable physics so a short list
  /// can still overscroll at the top.
  final Widget child;

  /// Which scroll notifications start a pull. Defaults to depth 0.
  final ScrollNotificationPredicate notificationPredicate;

  /// Space kept above the star, so a floating pill does not cover it.
  final double topInset;

  /// Distance as a fraction of the viewport that arms refresh.
  static const double dragTriggerFraction = 0.16;

  /// Shortest time the orbit keeps turning, even if the reload is already done.
  static const Duration minSpinDuration = Duration(milliseconds: 1400);

  @override
  State<OrbixaRefreshIndicator> createState() => _OrbixaRefreshIndicatorState();
}

enum _OrbixaRefreshMode { drag, armed, refresh, collapsing }

class _OrbixaRefreshIndicatorState extends State<OrbixaRefreshIndicator>
    with TickerProviderStateMixin {
  static const double _dragSizeFactorLimit = 1.5;
  static const double _refreshHoldHeight = 58.0;
  static const double _maxPullDisplacement = 88.0;

  late final AnimationController _controller;
  late final AnimationController _collapseController;
  _OrbixaRefreshMode? _mode;
  double? _dragOffset;
  double _collapseFrom = 0.0;
  double _collapseProgressFrom = 0.0;
  double _viewportDimension = 0.0;
  Future<void>? _pendingRefresh;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    _collapseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addStatusListener(_handleCollapseStatus);
  }

  @override
  void dispose() {
    _collapseController.removeStatusListener(_handleCollapseStatus);
    _collapseController.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _handleCollapseStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed &&
        _mode == _OrbixaRefreshMode.collapsing &&
        mounted) {
      _controller
        ..stop()
        ..value = 0.0;
      setState(() {
        _mode = null;
        _dragOffset = null;
        _collapseFrom = 0.0;
        _collapseProgressFrom = 0.0;
      });
    }
  }

  bool _isVertical(ScrollNotification notification) {
    return axisDirectionToAxis(notification.metrics.axisDirection) ==
        Axis.vertical;
  }

  bool _shouldStart(ScrollNotification notification) {
    if (_mode != null && _mode != _OrbixaRefreshMode.collapsing) {
      return false;
    }
    if (notification is! ScrollStartNotification) {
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
      _collapseController.stop();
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
        case _OrbixaRefreshMode.collapsing:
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
    if (nextMode == _OrbixaRefreshMode.armed &&
        _mode == _OrbixaRefreshMode.drag) {
      unawaited(HapticFeedback.selectionClick());
    }
    if (next != _dragOffset || nextMode != _mode) {
      setState(() {
        _dragOffset = next;
        _mode = nextMode;
      });
    }
  }

  void _dismiss() {
    if (_mode == null || _mode == _OrbixaRefreshMode.collapsing) return;
    final currentDisplacement = _currentDisplacement();
    final currentProgress = _pullProgress();
    if (currentDisplacement <= 1.0 || MediaQuery.disableAnimationsOf(context)) {
      setState(() {
        _mode = null;
        _dragOffset = null;
      });
      return;
    }
    setState(() {
      _collapseFrom = currentDisplacement;
      _collapseProgressFrom = currentProgress;
      _mode = _OrbixaRefreshMode.collapsing;
      _dragOffset = null;
    });
    _collapseController.forward(from: 0.0);
  }

  Future<void> _startRefresh() async {
    if (_mode == _OrbixaRefreshMode.refresh) return;
    _collapseController.stop();
    setState(() {
      _mode = _OrbixaRefreshMode.refresh;
    });
    final animate = !MediaQuery.disableAnimationsOf(context);
    if (animate) _controller.repeat();
    final pending = widget.onRefresh();
    _pendingRefresh = pending;
    try {
      // A cached reload can finish before the orbit has turned. Hold the spin
      // long enough to see it.
      if (animate) {
        await Future.wait<void>([
          pending,
          Future<void>.delayed(OrbixaRefreshIndicator.minSpinDuration),
        ]);
      } else {
        await pending;
      }
    } finally {
      if (identical(_pendingRefresh, pending) && mounted) {
        _pendingRefresh = null;
        if (!animate || MediaQuery.disableAnimationsOf(context)) {
          _controller
            ..stop()
            ..value = 0.0;
          setState(() {
            _mode = null;
            _dragOffset = null;
          });
        } else {
          setState(() {
            _collapseFrom = _holdHeight();
            _collapseProgressFrom = 1.0;
            _mode = _OrbixaRefreshMode.collapsing;
            _dragOffset = null;
          });
          _collapseController.forward(from: 0.0);
        }
      }
    }
  }

  double _pullProgress() {
    if (_mode == _OrbixaRefreshMode.refresh) return 1.0;
    if (_mode == _OrbixaRefreshMode.collapsing) {
      final t = Curves.easeOutCubic.transform(_collapseController.value);
      return _collapseProgressFrom * (1.0 - t);
    }
    final viewport = _viewportDimension > 0
        ? _viewportDimension
        : MediaQuery.sizeOf(context).height;
    final trigger = viewport * OrbixaRefreshIndicator.dragTriggerFraction;
    if (trigger <= 0) return 0.0;
    return ((_dragOffset ?? 0.0) / trigger).clamp(0.0, 1.0);
  }

  /// How far the list moves down. A pill above the list adds [topInset], so
  /// the star still has a gap of its own under that pill.
  double _holdHeight() => _refreshHoldHeight + widget.topInset;

  double _currentDisplacement() {
    switch (_mode) {
      case _OrbixaRefreshMode.refresh:
        return _holdHeight();
      case _OrbixaRefreshMode.collapsing:
        final t = Curves.easeOutCubic.transform(_collapseController.value);
        return _collapseFrom * (1.0 - t);
      case _OrbixaRefreshMode.drag:
      case _OrbixaRefreshMode.armed:
        final viewport = _viewportDimension > 0
            ? _viewportDimension
            : MediaQuery.sizeOf(context).height;
        final trigger = viewport * OrbixaRefreshIndicator.dragTriggerFraction;
        final offset = _dragOffset ?? 0.0;
        if (trigger <= 0 || offset <= 0) return 0.0;
        final hold = _holdHeight();
        if (offset <= trigger) {
          return (offset / trigger) * hold;
        }
        final extra = (offset - trigger) * 0.25;
        return (hold + extra).clamp(
          hold,
          _maxPullDisplacement + widget.topInset,
        );
      case null:
        return 0.0;
    }
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _handleScrollNotification,
      child: AnimatedBuilder(
        animation: Listenable.merge([_controller, _collapseController]),
        builder: (context, child) {
          final progress = _pullProgress();
          final displacement = _currentDisplacement();
          final glowing =
              _mode == _OrbixaRefreshMode.refresh ||
              (_mode == _OrbixaRefreshMode.collapsing &&
                  _controller.isAnimating);
          final visible =
              _mode != null &&
              _mode != _OrbixaRefreshMode.collapsing &&
              (progress > 0.02 || glowing);
          final collapsingVisible =
              _mode == _OrbixaRefreshMode.collapsing && displacement > 2.0;

          return ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Transform.translate(
                  offset: Offset(0, displacement),
                  child: child,
                ),
                if (visible || collapsingVisible)
                  Positioned(
                    // Stay in the open gap, and below a pill that covers the
                    // top of the list.
                    top:
                        widget.topInset +
                        math.max(
                          4.0,
                          (displacement - widget.topInset - 40) / 2,
                        ),
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: Center(
                        child: Opacity(
                          opacity: glowing
                              ? 1.0
                              : (progress * 1.15).clamp(0.0, 1.0),
                          child: OrbixaRefreshGlyph(
                            progress: progress,
                            glowing: glowing,
                            // One pulse for each time around.
                            glowT: _controller.isAnimating
                                ? (1 -
                                          math.cos(
                                            _controller.value * 2 * math.pi,
                                          )) /
                                      2
                                : 1.0,
                            orbitTurn: _controller.value,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
        child: widget.child,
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
      star: orbixaPathStart(star, progress),
      orbit: orbixaPathStart(orbit, progress),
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

  @override
  bool shouldRepaint(covariant OrbixaRefreshPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.glowT != glowT ||
        oldDelegate.orbitTurn != orbitTurn ||
        oldDelegate.colors != colors;
  }
}
