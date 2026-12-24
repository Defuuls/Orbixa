import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The monochrome star and orbit used as Orbixa's brand mark.
class OrbixaLogo extends StatelessWidget {
  const OrbixaLogo({
    super.key,
    this.size = 26,
    this.compact = false,
    this.color,
    this.semanticLabel = 'Orbixa',
  });

  /// Compact cut: the same mark with a heavier stroke, for small sizes.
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

/// Strokes the brand mark, scaled from the 256px source mark.
class OrbixaLogoPainter extends CustomPainter {
  const OrbixaLogoPainter({required this.compact, required this.color});

  final bool compact;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = orbixaMarkPath(size);
    final stroke = compact ? 18.0 : 14.0;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, stroke * size.shortestSide / 256)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant OrbixaLogoPainter oldDelegate) {
    return oldDelegate.compact != compact || oldDelegate.color != color;
  }
}

/// The brand mark: a four-point star with an orbit that breaks above it, the
/// same drawing as the neon launcher icon. Two contours, the star first.
Path orbixaMarkPath(Size size) {
  final scale = size.shortestSide / 256;
  final center = size.center(Offset.zero);
  const reach = 112.0;
  // How far each side bends in: 0 would meet at the center.
  const waist = 0.13 / 2 * reach;

  final path = Path()..moveTo(center.dx, center.dy - reach * scale);
  void side(double cx, double cy, double x, double y) => path.quadraticBezierTo(
    center.dx + cx * scale,
    center.dy + cy * scale,
    center.dx + x * scale,
    center.dy + y * scale,
  );
  side(waist, -waist, reach, 0);
  side(waist, waist, 0, reach);
  side(-waist, waist, -reach, 0);
  side(-waist, -waist, 0, -reach);
  path.close();

  const degrees = math.pi / 180;
  final orbit = Path()
    ..addArc(
      Rect.fromCenter(
        center: Offset.zero,
        width: 236 * scale,
        height: 80 * scale,
      ),
      -68 * degrees,
      300 * degrees,
    );
  final tilt = Matrix4.identity()
    ..translateByDouble(center.dx, center.dy, 0, 1)
    ..rotateZ(-32 * degrees);
  return path..addPath(orbit.transform(tilt.storage), Offset.zero);
}
