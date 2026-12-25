import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// The two tubes of the brand mark.
typedef OrbixaMarkColors = ({Color star, Color orbit, bool glows});

/// The launcher icon's pink and violet, cut for [brightness]. Only the dark
/// theme glows, like the selected tab.
OrbixaMarkColors orbixaMarkColors(Brightness brightness) =>
    switch (brightness) {
      Brightness.dark => (
        star: OrbixaTheme.neonPink,
        orbit: OrbixaTheme.neonViolet,
        glows: true,
      ),
      Brightness.light => (
        star: OrbixaTheme.neonPinkDeep,
        orbit: OrbixaTheme.neonVioletDeep,
        glows: false,
      ),
    };

/// The star and orbit used as Orbixa's brand mark.
class OrbixaLogo extends StatelessWidget {
  const OrbixaLogo({super.key, this.size = 26, this.semanticLabel = 'Orbixa'});

  final double size;
  final String semanticLabel;

  static const Key markKey = ValueKey<String>('orbixa_outline_logo');

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: markKey,
      label: semanticLabel,
      image: true,
      child: CustomPaint(
        size: Size.square(size),
        painter: OrbixaLogoPainter(
          colors: orbixaMarkColors(Theme.of(context).brightness),
        ),
      ),
    );
  }
}

/// Strokes the brand mark, scaled from the 256px source mark.
class OrbixaLogoPainter extends CustomPainter {
  const OrbixaLogoPainter({required this.colors});

  final OrbixaMarkColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    paintOrbixaMark(
      canvas,
      size,
      star: orbixaStarPath(size),
      orbit: orbixaOrbitPath(size),
      colors: colors,
      glow: colors.glows ? 0.35 : 0,
    );
  }

  @override
  bool shouldRepaint(covariant OrbixaLogoPainter oldDelegate) =>
      oldDelegate.colors != colors;
}

/// Strokes [star] over [orbit], as in the launcher icon.
///
/// [glow] is how much light the tubes give off, from 0 to 1.
void paintOrbixaMark(
  Canvas canvas,
  Size size, {
  required Path star,
  required Path orbit,
  required OrbixaMarkColors colors,
  double glow = 0,
  double opacity = 1,
}) {
  final width = orbixaTubeWidth(size);
  for (final (path, color) in [(orbit, colors.orbit), (star, colors.star)]) {
    paintNeonTube(
      canvas,
      path,
      color: color,
      width: width,
      glow: glow,
      opacity: opacity,
    );
  }
}

/// How thick the brand mark's tubes are when it is drawn at [size].
double orbixaTubeWidth(Size size) =>
    math.max(1.4, 14 * size.shortestSide / 256);

/// Strokes [path] as one bent tube of light.
///
/// [glow] is how much light it gives off, and [core] how bright the gas in its
/// middle is, both from 0 to 1.
void paintNeonTube(
  Canvas canvas,
  Path path, {
  required Color color,
  required double width,
  double glow = 0,
  double core = 0,
  double opacity = 1,
}) {
  final tube = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  if (glow > 0) {
    paintNeonGlow(
      canvas,
      path,
      color: color,
      width: width,
      strength: glow * opacity,
    );
  }
  canvas.drawPath(path, tube..color = color.withValues(alpha: opacity));
  if (core > 0) {
    canvas.drawPath(
      path,
      tube
        ..color = OrbixaTheme.neonCore.withValues(alpha: core * opacity)
        ..strokeWidth = width * 0.38,
    );
  }
}

/// Paints only the light around a tube. The blur is the slow part of a tube.
void paintNeonGlow(
  Canvas canvas,
  Path path, {
  required Color color,
  required double width,
  required double strength,
}) {
  canvas.drawPath(
    path,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color.withValues(alpha: strength)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * 1.6),
  );
}

/// The first [amount] of [path], from 0 to 1.
Path orbixaPathStart(Path path, double amount) {
  if (amount >= 1) return path;
  final drawn = Path();
  for (final metric in path.computeMetrics()) {
    drawn.addPath(metric.extractPath(0, metric.length * amount), Offset.zero);
  }
  return drawn;
}

/// The four-point star of the brand mark, the same drawing as the launcher
/// icon.
Path orbixaStarPath(Size size) {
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
  return path..close();
}

/// The tilted orbit of the brand mark. Its break sits above the star, and
/// [turn] moves the break along the orbit: 1 is once around.
Path orbixaOrbitPath(Size size, {double turn = 0}) {
  final scale = size.shortestSide / 256;
  final center = size.center(Offset.zero);
  const degrees = math.pi / 180;
  final orbit = Path()
    ..addArc(
      Rect.fromCenter(
        center: Offset.zero,
        width: 236 * scale,
        height: 80 * scale,
      ),
      -68 * degrees + turn * 2 * math.pi,
      300 * degrees,
    );
  final tilt = Matrix4.identity()
    ..translateByDouble(center.dx, center.dy, 0, 1)
    ..rotateZ(-32 * degrees);
  return orbit.transform(tilt.storage);
}
