import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The monochrome outline compass used as Orbixa's brand mark.
class OrbixaLogo extends StatelessWidget {
  const OrbixaLogo({
    super.key,
    this.size = 26,
    this.compact = false,
    this.color,
    this.semanticLabel = 'Orbixa',
  });

  /// Compact cut: same rose, ring, and orbit, heavier stroke, no planets.
  final bool compact;
  final double size;
  final Color? color;
  final String semanticLabel;

  static const Key markKey = ValueKey<String>('orbixa_outline_logo');

  @override
  Widget build(BuildContext context) {
    final paint = color ?? Theme.of(context).colorScheme.onSurface;
    return Semantics(
      key: markKey,
      label: semanticLabel,
      image: true,
      child: CustomPaint(
        size: Size.square(size),
        painter: OrbixaLogoPainter(compact: compact, color: paint),
      ),
    );
  }
}

/// Strokes the outline compass, scaled from the 256px source mark.
class OrbixaLogoPainter extends CustomPainter {
  const OrbixaLogoPainter({required this.compact, required this.color});

  final bool compact;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = compact
        ? orbixaCompactOutlinePath(size)
        : orbixaOutlinePath(size);
    final stroke = compact ? 7.0 : 4.4;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, stroke * size.shortestSide / 256)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.miter
      ..strokeMiterLimit = 8
      ..color = color;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant OrbixaLogoPainter oldDelegate) {
    return oldDelegate.compact != compact || oldDelegate.color != color;
  }
}

/// Full outline: eight-point rose, ring, tilted orbit, and two planets.
Path orbixaOutlinePath(Size size) {
  final path = _roseRingOrbit(size);
  _addPlanets(path, size);
  return path;
}

/// Compact outline for the 36px pull-to-refresh glyph and small chrome.
Path orbixaCompactOutlinePath(Size size) => _roseRingOrbit(size);

Path _roseRingOrbit(Size size) {
  Offset p(double x, double y) =>
      Offset(x / 256 * size.width, y / 256 * size.height);
  final path = Path()
    ..moveTo(p(128, 16).dx, p(128, 16).dy)
    ..cubicTo(
      p(133.50, 47.36).dx,
      p(133.50, 47.36).dy,
      p(137.80, 99.65).dx,
      p(137.80, 99.65).dy,
      p(135.65, 109.52).dx,
      p(135.65, 109.52).dy,
    )
    ..cubicTo(
      p(141.12, 101.02).dx,
      p(141.12, 101.02).dy,
      p(148.55, 99.67).dx,
      p(148.55, 99.67).dy,
      p(161.94, 94.06).dx,
      p(161.94, 94.06).dy,
    )
    ..cubicTo(
      p(155.27, 106.39).dx,
      p(155.27, 106.39).dy,
      p(154.98, 114.88).dx,
      p(154.98, 114.88).dy,
      p(146.48, 120.35).dx,
      p(146.48, 120.35).dy,
    )
    ..cubicTo(
      p(156.35, 118.20).dx,
      p(156.35, 118.20).dy,
      p(208.64, 124.00).dx,
      p(208.64, 124.00).dy,
      p(240.00, 128.00).dx,
      p(240.00, 128.00).dy,
    )
    ..cubicTo(
      p(208.64, 133.50).dx,
      p(208.64, 133.50).dy,
      p(156.35, 137.80).dx,
      p(156.35, 137.80).dy,
      p(146.48, 135.65).dx,
      p(146.48, 135.65).dy,
    )
    ..cubicTo(
      p(154.98, 141.12).dx,
      p(154.98, 141.12).dy,
      p(156.33, 148.55).dx,
      p(156.33, 148.55).dy,
      p(161.94, 161.94).dx,
      p(161.94, 161.94).dy,
    )
    ..cubicTo(
      p(149.61, 155.27).dx,
      p(149.61, 155.27).dy,
      p(141.12, 154.98).dx,
      p(141.12, 154.98).dy,
      p(135.65, 146.48).dx,
      p(135.65, 146.48).dy,
    )
    ..cubicTo(
      p(137.80, 156.35).dx,
      p(137.80, 156.35).dy,
      p(132.00, 208.64).dx,
      p(132.00, 208.64).dy,
      p(128.00, 240.00).dx,
      p(128.00, 240.00).dy,
    )
    ..cubicTo(
      p(122.50, 208.64).dx,
      p(122.50, 208.64).dy,
      p(118.20, 156.35).dx,
      p(118.20, 156.35).dy,
      p(120.35, 146.48).dx,
      p(120.35, 146.48).dy,
    )
    ..cubicTo(
      p(114.88, 154.98).dx,
      p(114.88, 154.98).dy,
      p(107.45, 156.33).dx,
      p(107.45, 156.33).dy,
      p(94.06, 161.94).dx,
      p(94.06, 161.94).dy,
    )
    ..cubicTo(
      p(100.73, 149.61).dx,
      p(100.73, 149.61).dy,
      p(101.02, 141.12).dx,
      p(101.02, 141.12).dy,
      p(109.52, 135.65).dx,
      p(109.52, 135.65).dy,
    )
    ..cubicTo(
      p(99.65, 137.80).dx,
      p(99.65, 137.80).dy,
      p(47.36, 132.00).dx,
      p(47.36, 132.00).dy,
      p(16.00, 128.00).dx,
      p(16.00, 128.00).dy,
    )
    ..cubicTo(
      p(47.36, 122.50).dx,
      p(47.36, 122.50).dy,
      p(99.65, 118.20).dx,
      p(99.65, 118.20).dy,
      p(109.52, 120.35).dx,
      p(109.52, 120.35).dy,
    )
    ..cubicTo(
      p(101.02, 114.88).dx,
      p(101.02, 114.88).dy,
      p(99.67, 107.45).dx,
      p(99.67, 107.45).dy,
      p(94.06, 94.06).dx,
      p(94.06, 94.06).dy,
    )
    ..cubicTo(
      p(106.39, 100.73).dx,
      p(106.39, 100.73).dy,
      p(114.88, 101.02).dx,
      p(114.88, 101.02).dy,
      p(120.35, 109.52).dx,
      p(120.35, 109.52).dy,
    )
    ..cubicTo(
      p(118.20, 99.65).dx,
      p(118.20, 99.65).dy,
      p(124.00, 47.36).dx,
      p(124.00, 47.36).dy,
      p(128.00, 16.00).dx,
      p(128.00, 16.00).dy,
    )
    ..close();

  final scale = size.shortestSide / 256;
  path.addOval(Rect.fromCircle(center: p(128, 128), radius: 62 * scale));

  final orbit = Path()
    ..addOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: 212 * scale,
        height: 74 * scale,
      ),
    );
  final matrix = Matrix4.identity()
    ..translateByDouble(p(128, 128).dx, p(128, 128).dy, 0, 1)
    ..rotateZ(-32 * math.pi / 180);
  path.addPath(orbit.transform(matrix.storage), Offset.zero);
  return path;
}

void _addPlanets(Path path, Size size) {
  Offset p(double x, double y) =>
      Offset(x / 256 * size.width, y / 256 * size.height);
  final scale = size.shortestSide / 256;
  path
    ..addOval(Rect.fromCircle(center: p(198.17, 63.67), radius: 8 * scale))
    ..addOval(Rect.fromCircle(center: p(57.83, 192.33), radius: 7 * scale));
}
