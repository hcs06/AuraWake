import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A wider landscape for the alarm overview. The upper left is kept clear
/// for text, with the sun and the lake aligned along the right third.
class Horizon extends StatelessWidget {
  const Horizon({super.key, required this.daylight});
  final bool daylight;
  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: TweenAnimationBuilder<double>(
      tween: Tween(end: daylight ? 1.0 : 0.0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 480),
      curve: Curves.easeInOutCubic,
      builder: (_, phase, _) =>
          CustomPaint(painter: _HorizonPainter(phase), size: Size.infinite),
    ),
  );
}

class _HorizonPainter extends CustomPainter {
  const _HorizonPainter(this.phase);
  final double phase;
  @override
  void paint(Canvas c, Size size) {
    final w = size.width, h = size.height;
    final paint = Paint();
    Color tone(int night, int dawn) =>
        Color.lerp(Color(night), Color(dawn), phase)!;
    void path(Path p, Color color) => c.drawPath(p, paint..color = color);
    void bar(double x, double y, double len, double height, Color color) {
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(w * x, h * y, w * len, height),
          Radius.circular(height / 2),
        ),
        paint..color = color,
      );
    }

    final sky = tone(0xffc8c0f3, 0xffffc9a5);
    final light = tone(0xfffaf3ff, 0xffffefb3);
    final sun = Offset(.775 * w, (.45 + .137 * phase) * h);
    final radius = math.min(w * .143, h * .19);
    c.drawRect(Offset.zero & size, paint..color = sky);
    c.drawCircle(
      sun,
      radius * 1.33,
      paint..color = light.withValues(alpha: .23),
    );
    c.drawCircle(sun, radius, paint..color = light);
    if (phase < 1) {
      c.drawCircle(
        sun + Offset(radius * .43, -radius * .35),
        radius * .84,
        paint
          ..color = Color.lerp(sky, light, .23)!.withValues(alpha: 1 - phase),
      );
    }
    for (final (x, y, k) in [
      (0.62, 0.26, 5.0),
      (.89, .28, 3.5),
      (.946, .42, 5.0),
      (.715, .16, 3.0),
    ]) {
      c.save();
      c.translate(x * w, y * h);
      path(
        Path()
          ..moveTo(0, -k * 1.4)
          ..quadraticBezierTo(0, 0, k, 0)
          ..quadraticBezierTo(0, 0, 0, k * 1.4)
          ..quadraticBezierTo(0, 0, -k, 0)
          ..quadraticBezierTo(0, 0, 0, -k * 1.4),
        light,
      );
      c.restore();
    }
    final cloud = Color.lerp(sky, light, .7)!;
    bar(.535, .545, .145, 6, cloud);
    bar(.59, .507, .052, 4, cloud);
    bar(.86, .395, .102, 5, cloud);
    bar(.875, .359, .04, 4, cloud);
    // Oblique bands overlap at the horizon.
    final lake = tone(0xff958ed0, 0xffffa068);
    final far = tone(0xffa49cdc, 0xfff79872);
    final near = tone(0xff746fac, 0xffdb7771);
    final front = tone(0xff555384, 0xff946793);
    final bank = tone(0xff373759, 0xff59476e);
    c.drawRect(Rect.fromLTWH(0, h * .776, w, h * .224), paint..color = lake);
    c.save();
    c.scale(w / 360, h / 260);
    path(
      Path()
        ..moveTo(0, 164)
        ..cubicTo(56, 132, 72, 185, 113, 168)
        ..cubicTo(157, 147, 172, 156, 195, 177)
        ..cubicTo(216, 196, 238, 182, 262, 203)
        ..lineTo(0, 203)
        ..close(),
      far,
    );
    path(
      Path()
        ..moveTo(360, 134)
        ..cubicTo(329, 140, 331, 175, 290, 185)
        ..quadraticBezierTo(266, 190, 249, 203)
        ..lineTo(360, 203)
        ..close(),
      far,
    );
    path(
      Path()
        ..moveTo(0, 150)
        ..cubicTo(39, 145, 76, 193, 134, 185)
        ..cubicTo(176, 179, 194, 192, 221, 203)
        ..lineTo(0, 203)
        ..close(),
      near,
    );
    path(
      Path()
        ..moveTo(360, 160)
        ..cubicTo(329, 151, 321, 198, 284, 203)
        ..lineTo(360, 203)
        ..close(),
      near,
    );
    path(
      Path()
        ..moveTo(0, 178)
        ..cubicTo(52, 169, 78, 185, 121, 204)
        ..quadraticBezierTo(132, 209, 165, 213)
        ..lineTo(0, 228)
        ..close(),
      front,
    );
    path(
      Path()
        ..moveTo(360, 183)
        ..quadraticBezierTo(338, 185, 308, 212)
        ..lineTo(360, 215)
        ..close(),
      front,
    );
    c.restore();
    for (int i = 0; i < 5; i++) {
      final length = .18 - i * .027;
      bar(
        .733 - length / 2 + (i.isOdd ? -.022 : .0),
        .796 + .037 * i,
        length,
        h * .014,
        Color.lerp(light, lake, i * .18)!,
      );
    }
    bar(.41, .846, .085, 3, near);
    bar(.53, .884, .045, 3, near);
    bar(.79, .878, .07, 3, near);
    c.save();
    c.scale(w / 360, h / 260);
    path(
      Path()
        ..moveTo(360, 210)
        ..cubicTo(332, 213, 325, 222, 310, 232)
        ..quadraticBezierTo(296, 242, 283, 260)
        ..lineTo(360, 260)
        ..close(),
      bank,
    );
    path(
      Path()
        ..moveTo(0, 201)
        ..cubicTo(49, 194, 68, 227, 119, 224)
        ..cubicTo(146, 221, 174, 246, 210, 242)
        ..quadraticBezierTo(235, 241, 262, 260)
        ..lineTo(0, 260)
        ..close(),
      bank,
    );
    void pine(double x, double y, double height) {
      c.save();
      c.translate(x, y);
      c.scale(height / 50);
      final p = Path()
        ..moveTo(-1, 0)
        ..lineTo(-1, -8);
      for (final d in [-1.0, 1.0]) {
        for (int i = 0; i < 3; i++) {
          final dy = -7.0 - i * 12;
          p.moveTo(0, dy);
          p.relativeLineTo(d * (13 - i * 2), 0);
          p.quadraticBezierTo(d * (6 - i), dy - 9, 0, dy - 19);
          p.close();
        }
      }
      p.addRect(const Rect.fromLTWH(-1.4, -15, 2.8, 16));
      path(p, bank);
      c.restore();
    }

    pine(29, 205, 40);
    pine(45, 211, 58);
    pine(67, 218, 29);
    pine(82, 224, 20);
    pine(331, 227, 25);
    pine(345, 222, 41);
    c.restore();
  }

  @override
  bool shouldRepaint(_HorizonPainter oldDelegate) => oldDelegate.phase != phase;
}
