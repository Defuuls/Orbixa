import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import 'orbixa_logo.dart';

/// How the splash draws the light around its tubes.
enum SplashGlow {
  /// Blurs it again for every frame, so it always fits the tube.
  full('Full'),

  /// Blurs it once, then moves and stretches that picture. For slower devices.
  lighter('Lighter');

  const SplashGlow(this.label);

  final String label;
}

/// Plays the opening splash once over [child], then gets out of the way.
///
/// Light streaks past, the neon star draws itself, and then it grows into a
/// window onto the app. The app runs underneath from the first frame, so its
/// first feed loads in the meantime. A tap skips the rest. With reduced motion,
/// the finished mark shows for a moment and fades.
class OrbixaSplash extends StatefulWidget {
  const OrbixaSplash({
    super.key,
    this.glow = SplashGlow.full,
    required this.child,
  });

  /// Read once, when the splash starts.
  final SplashGlow glow;
  final Widget child;

  static const Duration duration = Duration(milliseconds: 3600);
  static const Duration stillDuration = Duration(milliseconds: 1400);
  static const Key overlayKey = ValueKey<String>('orbixa_splash');

  @override
  State<OrbixaSplash> createState() => _OrbixaSplashState();
}

class _OrbixaSplashState extends State<OrbixaSplash>
    with SingleTickerProviderStateMixin {
  /// A cold start can stall for seconds. Count only a short step of that stall,
  /// so the star still draws itself once frames start coming again.
  static const Duration _maxStep = Duration(milliseconds: 64);

  late final Ticker _ticker = createTicker(_onTick);
  late final SplashGlowPictures? _pictures = switch (widget.glow) {
    SplashGlow.full => null,
    SplashGlow.lighter => SplashGlowPictures(),
  };
  Duration _elapsed = Duration.zero;
  Duration? _lastTick;
  Duration _duration = OrbixaSplash.duration;
  double _progress = 0;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    // The app's first frame is the slowest. Starting after it keeps the
    // beginning of the animation from being skipped.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _done) return;
      // Flutter speeds animations up when the device asks for less motion. The
      // still mark keeps its time, or it would only flash.
      _duration = _still(context)
          ? OrbixaSplash.stillDuration
          : OrbixaSplash.duration;
      _ticker.start();
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _pictures?.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    if (_done || !mounted) return;
    final last = _lastTick;
    _lastTick = elapsed;
    if (last != null) {
      var step = elapsed - last;
      if (step > _maxStep) step = _maxStep;
      _elapsed += step;
    }
    final total = _duration.inMicroseconds;
    final next = total <= 0
        ? 1.0
        : (_elapsed.inMicroseconds / total).clamp(0.0, 1.0);
    setState(() => _progress = next);
    if (next >= 1) _finish();
  }

  /// iPhones report reduced motion apart from the other platforms.
  bool _still(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context) ||
      MediaQuery.reduceMotionOf(context);

  void _finish() {
    if (_done) return;
    setState(() => _done = true);
    _ticker.stop();
  }

  @override
  Widget build(BuildContext context) {
    // The app stays the first child throughout, so it keeps its state when the
    // splash goes.
    return Stack(
      alignment: Alignment.topLeft,
      fit: StackFit.expand,
      children: [
        widget.child,
        if (!_done)
          Listener(
            key: OrbixaSplash.overlayKey,
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) => _finish(),
            child: AnnotatedRegion<SystemUiOverlayStyle>(
              value: SystemUiOverlayStyle.light,
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: OrbixaSplashPainter(
                    progress: _progress,
                    still: _still(context),
                    pictures: _pictures,
                  ),
                  size: Size.infinite,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The light around the star and the orbit, blurred once for
/// [SplashGlow.lighter].
class SplashGlowPictures {
  SplashGlowPictures()
    : star = _draw(orbixaStarPath(_mark), OrbixaTheme.neonPink),
      orbit = _draw(orbixaOrbitPath(_mark), OrbixaTheme.neonViolet);

  final ui.Image star;
  final ui.Image orbit;

  static const Size _mark = Size.square(256);

  /// Room for the light to fade out in, on each side of the mark.
  static const double _margin = 72;

  static ui.Image _draw(Path path, Color color) {
    final recorder = ui.PictureRecorder();
    paintNeonGlow(
      Canvas(recorder)..translate(_margin, _margin),
      path,
      color: color,
      width: orbixaTubeWidth(_mark),
      strength: OrbixaSplashPainter._glow,
    );
    final picture = recorder.endRecording();
    final side = (_mark.width + 2 * _margin).round();
    final image = picture.toImageSync(side, side);
    picture.dispose();
    return image;
  }

  /// Paints [picture] around a mark of [size] across, centered on [center].
  static void paint(
    Canvas canvas,
    ui.Image picture,
    Offset center,
    double size,
    double opacity,
  ) {
    final side = picture.width.toDouble();
    canvas.drawImageRect(
      picture,
      Offset.zero & Size.square(side),
      Rect.fromCircle(center: center, radius: side * size / _mark.width / 2),
      Paint()
        ..color = Color.fromRGBO(0, 0, 0, opacity)
        ..filterQuality = FilterQuality.medium,
    );
  }

  void dispose() {
    star.dispose();
    orbit.dispose();
  }
}

/// Paints the splash at [progress], from 0 to 1. Whatever is behind shows
/// through the star once it opens.
class OrbixaSplashPainter extends CustomPainter {
  OrbixaSplashPainter({
    required this.progress,
    this.still = false,
    this.pictures,
  });

  /// How far the opening has played, from 0 to 1.
  final double progress;

  /// Shows the finished mark and fades it, with nothing moving.
  final bool still;

  /// The light around the tubes, or null to blur it for each frame.
  final SplashGlowPictures? pictures;

  static const double _glow = 0.8;

  /// The star has drawn itself by the first, and begins to open at the second.
  static const double _drawn = 0.467;
  static const double _opens = 0.6;

  static const int _streakCount = 110;
  static final List<({double angle, double start, double speed, bool pink})>
  _streaks = () {
    final random = math.Random(23);
    return [
      for (var i = 0; i < _streakCount; i++)
        (
          angle: random.nextDouble() * 2 * math.pi,
          start: random.nextDouble(),
          speed: 0.7 + 0.6 * random.nextDouble(),
          pink: i % 3 == 0,
        ),
    ];
  }();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = progress;
    if (still) {
      final fade = 1 - _span(t, 0.75, 1);
      canvas.saveLayer(
        Offset.zero & size,
        Paint()..color = Color.fromRGBO(0, 0, 0, fade),
      );
      _paintScene(canvas, size, drawn: 1, swell: 0, open: 0);
      canvas.restore();
      return;
    }

    final open = _span(t, _opens, 1);
    // Only a layer can be cut open, and it is only needed from then on.
    if (open > 0) canvas.saveLayer(Offset.zero & size, Paint());
    _paintScene(
      canvas,
      size,
      drawn: Curves.easeInOutCubic.transform(_span(t, 0.12, _drawn)),
      swell: math.sin(math.pi * _span(t, _drawn, _opens)),
      open: open,
      streaks: t,
    );
    if (open > 0) canvas.restore();
  }

  void _paintScene(
    Canvas canvas,
    Size size, {
    required double drawn,
    required double swell,
    required double open,
    double? streaks,
  }) {
    final center = _center(size);
    final mark = _markSize(size);
    final markSize = Size.square(mark);
    final corner = size.center(Offset.zero).distance;
    final width = orbixaTubeWidth(markSize);

    canvas.drawColor(OrbixaTheme.splashGround, BlendMode.src);
    _haze(
      canvas,
      center,
      corner * 0.95,
      OrbixaTheme.neonViolet,
      0.12 + 0.18 * drawn,
    );
    _haze(canvas, center, mark, OrbixaTheme.neonPink, 0.4 * drawn);
    if (streaks != null) {
      _paintStreaks(canvas, center, corner, t: streaks, open: open);
    }

    final star = openingStar(size, open: open, swell: swell);
    if (open > 0) {
      // Cuts the star out of everything painted so far.
      canvas.drawPath(
        star,
        Paint()
          ..blendMode = BlendMode.dstOut
          ..color = Color.fromRGBO(0, 0, 0, math.min(1, open * 3)),
      );
    }

    final orbitLight = math.min(1.0, drawn * 2) * (1 - _span(open, 0, 0.55));
    final orbitScale = 1 + 1.6 * open;
    final pictures = this.pictures;
    final liveGlow = pictures == null ? _glow : 0.0;
    if (orbitLight > 0) {
      if (pictures != null) {
        SplashGlowPictures.paint(
          canvas,
          pictures.orbit,
          center,
          mark * orbitScale,
          orbitLight * drawn,
        );
      }
      paintNeonTube(
        canvas,
        orbixaPathStart(
          _around(center, markSize, orbixaOrbitPath, orbitScale),
          drawn,
        ),
        color: OrbixaTheme.neonViolet,
        width: width,
        glow: liveGlow,
        core: 0.85,
        opacity: orbitLight,
      );
    }
    final starLight = math.min(1.0, drawn * 2) * (1 - _span(open, 0.85, 1));
    if (starLight > 0) {
      if (pictures != null) {
        // The picture spreads as it grows, so it fades to keep the app clear.
        SplashGlowPictures.paint(
          canvas,
          pictures.star,
          center,
          mark * _starScale(size, open: open, swell: swell),
          starLight * drawn * (1 - open),
        );
      }
      paintNeonTube(
        canvas,
        orbixaPathStart(star, drawn),
        color: OrbixaTheme.neonPink,
        width: width * (1 + 1.2 * open),
        glow: liveGlow,
        core: 0.85,
        opacity: starLight,
      );
    }
  }

  void _paintStreaks(
    Canvas canvas,
    Offset center,
    double corner, {
    required double t,
    required double open,
  }) {
    final travel = t + 0.9 * open * open;
    final appear = _span(t, 0, 0.11);
    final paint = Paint()..strokeCap = StrokeCap.round;
    for (final streak in _streaks) {
      final near = (streak.start + travel * streak.speed) % 1;
      final from = corner * near * near * 1.1 + 6;
      final length = (8 + corner * 0.16 * near) * (0.7 + 2.2 * open);
      final color = streak.pink ? OrbixaTheme.neonPink : OrbixaTheme.neonViolet;
      canvas.drawLine(
        center + Offset.fromDirection(streak.angle, from),
        center + Offset.fromDirection(streak.angle, from + length),
        paint
          ..color = color.withValues(alpha: 0.85 * near * appear)
          ..strokeWidth = 0.6 + 1.9 * near,
      );
    }
  }

  void _haze(
    Canvas canvas,
    Offset center,
    double radius,
    Color color,
    double strength,
  ) {
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = ui.Gradient.radial(
          center,
          radius,
          [
            color.withValues(alpha: strength),
            color.withValues(alpha: strength * 0.32),
            color.withValues(alpha: 0),
          ],
          const [0, 0.45, 1],
        ),
    );
  }

  static Offset _center(Size size) =>
      Offset(size.width / 2, size.height * 0.47);

  static double _markSize(Size size) =>
      math.min(size.width * 0.6, size.height * 0.42);

  static Path _around(
    Offset center,
    Size mark,
    Path Function(Size size) draw,
    double scale,
  ) {
    final size = mark * scale;
    return draw(size).shift(center - size.center(Offset.zero));
  }

  /// The star's outline. At [open] 1 the whole of [size] fits inside it.
  @visibleForTesting
  static Path openingStar(
    Size size, {
    required double open,
    double swell = 0,
  }) => _around(
    _center(size),
    Size.square(_markSize(size)),
    orbixaStarPath,
    _starScale(size, open: open, swell: swell),
  );

  static double _starScale(
    Size size, {
    required double open,
    required double swell,
  }) {
    final center = _center(size);
    final mark = _markSize(size);
    // A star whose sides met at its center would reach a point x across and y
    // down once its tips were (√x + √y)² away. These sides bend in a little
    // less, so that is always enough.
    final x = size.width / 2;
    final y = math.max(center.dy, size.height - center.dy);
    final reach = math.pow(math.sqrt(x) + math.sqrt(y), 2) * 1.1;
    final full = reach / (mark * 112 / 256);
    return math.pow(full, math.pow(open, 1.7)) + 0.07 * swell;
  }

  /// How far [t] is from [from] to [to], from 0 to 1.
  static double _span(double t, double from, double to) =>
      ((t - from) / (to - from)).clamp(0.0, 1.0);

  @override
  bool shouldRepaint(covariant OrbixaSplashPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.still != still ||
      oldDelegate.pictures != pictures;
}
