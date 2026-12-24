import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'art.dart';

/// The same half sun and two reflections as the app mark, drawn as a
/// horizon so the clock stays the only large element on the screen.
class Horizon extends StatelessWidget {
  const Horizon({super.key, required this.daylight});
  final bool daylight;
  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: TweenAnimationBuilder<double>(
      tween: Tween(end: daylight ? 1.0 : 0.0),
      duration: motion(context),
      curve: easing,
      builder: (_, phase, _) => CustomPaint(
        size: const Size(double.infinity, 100),
        painter: _HorizonPainter(phase),
      ),
    ),
  );
}

class _HorizonPainter extends CustomPainter {
  const _HorizonPainter(this.phase);
  final double phase;
  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    const y = 70.0;
    final radius = math.min(60.0, x * .42);
    final color = Color.lerp(accent, peach, phase)!;
    final p = Paint();
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(0, 0, x * 2, y));
    canvas.drawCircle(
      Offset(x, y + radius * (.25 - .17 * phase)),
      radius,
      p..color = color,
    );
    p
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = color.withValues(alpha: .26);
    canvas.drawCircle(
      Offset(x, y + radius * (.25 - .17 * phase)),
      radius + 13,
      p,
    );
    canvas.restore();
    p
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.4
      ..color = color.withValues(alpha: .36);
    canvas.drawLine(Offset(x * .21, y), Offset(x * 1.79, y), p);
    p
      ..strokeWidth = 5
      ..color = accent;
    canvas.drawLine(Offset(x - 32, y + 10), Offset(x + 32, y + 10), p);
    canvas.drawLine(
      Offset(x - 13, y + 21),
      Offset(x + 13, y + 21),
      p..color = color,
    );
  }

  @override
  bool shouldRepaint(_HorizonPainter old) => old.phase != phase;
}
