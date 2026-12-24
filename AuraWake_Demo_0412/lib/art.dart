import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'protocol.dart';

const ink = Color(0xfffaf9f6);
const base = Color(0xff17171f);
const panel = Color(0xff2a2a37);
const sheet = Color(0xff1e1e29);
const secondary = Color(0xffc0becf);
const accent = Color(0xffbeb2ff);
const warm = Color(0xffffb783);
const peach = Color(0xffffc69d);
const nightInk = Color(0xff272233);
const shades = [
  Color(0xff91acff),
  Color(0xff6fdfc0),
  Color(0xffffae60),
  Color(0xffd4e0ef),
];
const shadeNames = ['藍色', '綠色', '橙黃', '冷灰白'];
// 使用韌體校正前的三個配色錨點，手機刻度由淺至深。
const _moodStops = [
  [Color(0xff9bbeff), Color(0xff1c58ff), Color(0xff0c2dff)],
  [Color(0xff9be6af), Color(0xff22be5e), Color(0xff0aaa2d)],
  [Color(0xffffcd91), Color(0xffff911c), Color(0xffff4804)],
  [Color(0xfff5faff), Color(0xffbed2de), Color(0xff7d96af)],
];

Color moodTint(int palette, int shade) {
  final stops = _moodStops[palette];
  final i = shade < 50 ? 0 : 1;
  return Color.lerp(stops[i], stops[i+1], (shade-i*50)/50)!;
}

final moodBands = List.generate(4, (p) => List.generate(20,
  (i) => moodTint(p, C3Contract.minShade + i*4)));

double pulseScale(double halfCycle) => .65 + .35 * math.cos(math.pi * halfCycle);
const kelvins = [
  Color(0xffff985b),
  Color(0xffffac6e),
  Color(0xffffbf84),
  Color(0xffffd09a),
  Color(0xffffdfb6),
  Color(0xffffefd3),
  Color(0xffeee8e3),
  Color(0xffd2dcf0),
  Color(0xffb7d1fa),
  Color(0xff9abfff),
  Color(0xff80a8f7),
];
const easing = Cubic(.34, .8, .34, 1);
Duration motion(BuildContext c) => MediaQuery.disableAnimationsOf(c)
    ? Duration.zero
    : const Duration(milliseconds: 200);

TextStyle type(
  double size, {
  FontWeight weight = FontWeight.w500,
  Color color = ink,
  double? spacing,
}) => TextStyle(
  fontFamily: 'Outfit',
  fontVariations: [FontVariation('wght', weight.value.toDouble())],
  fontWeight: weight,
  fontSize: size,
  color: color,
  height: 1.24,
  letterSpacing: spacing,
);
TextStyle number(
  double size, {
  Color color = ink,
  FontWeight weight = FontWeight.w400,
}) => type(
  size,
  color: color,
  weight: weight,
  spacing: -size * .009,
).copyWith(height: 1.08, fontFeatures: const [FontFeature.tabularFigures()]);

Color tint(MaskState s) => switch (s.mode) {
  Light.off => panel,
  Light.wake => Color.lerp(
    const Color(0xfffe765e),
    const Color(0xffffdd91),
    s.progress,
  )!,
  Light.eye => Color.lerp(
    const Color(0xffff9848),
    const Color(0xff89baff),
    (s.kelvin - 2700) / 2300,
  )!,
  Light.mood => moodTint(s.palette, s.shade),
};

class SunriseMark extends StatelessWidget {
  const SunriseMark({
    super.key,
    this.width = 32,
    this.color = warm,
    this.horizon = accent,
  });
  final double width;
  final Color color, horizon;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(width), painter: _Mark(color, horizon));
}

void _bar(Canvas c, Paint p, double x, double y, double w, double h) {
  c.drawRRect(
    RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(h / 2)),
    p,
  );
}

void _sunrise(Canvas c, Color color, Color horizon) {
  final p = Paint()..color = color;
  c.drawArc(const Rect.fromLTWH(1, 1, 30, 30), math.pi, math.pi, true, p);
  _bar(c, p..color = horizon, 0, 19, 32, 4.6);
  _bar(c, p..color = color, 7.5, 26.5, 17, 3.6);
}

class _Mark extends CustomPainter {
  const _Mark(this.color, this.horizon);
  final Color color, horizon;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 32);
    _sunrise(canvas, color, horizon);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Mark old) => color != old.color || horizon != old.horizon;
}

void _spark(Canvas c, Paint p, double x, double y, double radius) {
  c.save();
  c.translate(x, y);
  c.scale(radius, radius);
  c.drawPath(
    Path()
      ..moveTo(0, -1.17)
      ..cubicTo(.17, -.32, .30, -.21, 1, 0)
      ..cubicTo(.30, .21, .17, .32, 0, 1.17)
      ..cubicTo(-.17, .32, -.30, .21, -1, 0)
      ..cubicTo(-.30, -.21, -.17, -.32, 0, -1.17)
      ..close(),
    p,
  );
  c.restore();
}

// Light and color are represented by solid changes to the fabric, band and
// indicators. The mask itself stays fixed while the user adjusts the sliders.
class MaskStudio extends StatefulWidget {
  const MaskStudio(this.state, {super.key, required this.width});
  final MaskState state;
  final double width;
  @override
  State<MaskStudio> createState() => _MaskStudioState();
}

class _MaskStudioState extends State<MaskStudio>
    with SingleTickerProviderStateMixin {
  late final pulse = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  );
  void animation() {
    final play =
        widget.state.mode == Light.mood &&
        widget.state.breath &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    final half = Duration(milliseconds: widget.state.period * 500);
    if (play && (!pulse.isAnimating || pulse.duration != half)) {
      pulse.duration = half;
      pulse.repeat(reverse: true);
    }
    if (!play && pulse.isAnimating) {
      pulse.stop();
      pulse.value = 0;
    }
  }

  @override
  void didUpdateWidget(MaskStudio old) {
    super.didUpdateWidget(old);
    animation();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    animation();
  }

  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final w = widget.width;

    final duration = motion(context);
    return Semantics(
      image: true,
      label: 'AuraWake 智慧眼罩',
      child: SizedBox(
        width: w,
        height: w * .625,
        child: RepaintBoundary(
          child: TweenAnimationBuilder<Color?>(
            duration: duration,
            curve: easing,
            tween: ColorTween(end: tint(s)),
            builder: (context, hue, _) => TweenAnimationBuilder<double>(
              duration: duration,
              curve: easing,
              tween: Tween(end: s.lit ? .25 + .0075 * s.brightness : 0.0),
              builder: (context, amount, _) => AnimatedBuilder(
                animation: pulse,
                builder: (context, _) => CustomPaint(
                  painter: _MaskPainter(
                    hue ?? base,
                    amount * pulseScale(pulse.value),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MaskPainter extends CustomPainter {
  const _MaskPainter(this.hue, this.power);
  final Color hue;
  final double power;
  @override
  void paint(Canvas c, Size s) {
    c.save();
    c.scale(s.width / 360, s.height / 225);
    final p = Paint();
    void shape(Path path, Color color) => c.drawPath(path, p..color = color);
    Color light(Color off, double influence) =>
        Color.lerp(off, hue, power * influence)!;
    final band = light(const Color(0xff9a99af), .6);
    final signal = light(const Color(0xff806f8d), 1);
    final cotton = light(const Color(0xffe9e6ef), .42);
    final face = Color.lerp(cotton, ink, power * .34)!;
    if (power > .01) {
      _spark(c, p..color = signal, 36, 40, 6 + 10 * power);
      _spark(
        c,
        p..color = light(const Color(0xff857f9c), .9),
        18,
        58,
        3 + 4 * power,
      );
      _spark(c, p..color = signal, 308, 191, 6 + 8 * power);
      c.drawCircle(const Offset(328, 174), 2 + 1.25 * power, p..color = band);
    }
    // Leave clear space between the adjustable strap and the eye cushions.
    final strap = Path()
      ..moveTo(24, 111)
      ..cubicTo(16, 65, 137, 24, 219, 12)
      ..cubicTo(271, 4, 308, 14, 323, 50)
      ..lineTo(299, 62)
      ..cubicTo(275, 23, 248, 35, 212, 40)
      ..cubicTo(139, 50, 55, 80, 38, 119)
      ..lineTo(31, 133)
      ..close();
    shape(strap, light(const Color(0xff817f96), .51));
    c.save();
    c.clipPath(strap);
    c.translate(126, 43);
    c.rotate(-.28);
    c.drawRect(const Rect.fromLTRB(-140, -60, 0, 75), p..color = band);
    c.restore();
    c.save();
    c.translate(126, 43);
    c.rotate(-.28);
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-9, -16, 18, 33),
        const Radius.circular(5),
      ),
      p..color = const Color(0xff58566a),
    );
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-6, -16, 14, 31),
        const Radius.circular(4),
      ),
      p..color = const Color(0xffd1cfda),
    );
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-2, -11, 5, 21),
        const Radius.circular(2),
      ),
      p..color = band,
    );
    c.restore();
    c.translate(0, 9);
    // Inner padding on both sides of the nose cutout.
    shape(
      Path()
        ..moveTo(53, 117)
        ..lineTo(260, 65)
        ..lineTo(319, 96)
        ..cubicTo(326, 144, 300, 166, 266, 164)
        ..cubicTo(240, 163, 234, 145, 218, 145)
        ..cubicTo(200, 145, 202, 183, 168, 196)
        ..cubicTo(132, 211, 61, 189, 53, 150)
        ..close(),
      light(const Color(0xff595767), .3),
    );
    // A band of illuminated material is visible when the light is on.
    shape(
      Path()
        ..moveTo(59, 114)
        ..lineTo(303, 50)
        ..lineTo(341, 89)
        ..cubicTo(348, 138, 313, 161, 287, 162)
        ..cubicTo(252, 164, 244, 139, 226, 139)
        ..cubicTo(211, 139, 209, 166, 188, 186)
        ..cubicTo(159, 215, 101, 201, 77, 171)
        ..quadraticBezierTo(54, 152, 59, 114)
        ..close(),
      Color.lerp(const Color(0xffbcbace), hue, math.sqrt(power))!,
    );
    // Smooth front textile cut as one shape.
    shape(
      Path()
        ..moveTo(59, 102)
        ..cubicTo(64, 77, 121, 65, 169, 57)
        ..cubicTo(219, 49, 263, 27, 290, 25)
        ..cubicTo(320, 22, 330, 37, 339, 68)
        ..cubicTo(351, 115, 335, 142, 306, 151)
        ..cubicTo(275, 161, 257, 145, 244, 135)
        ..cubicTo(226, 123, 213, 128, 201, 152)
        ..cubicTo(184, 188, 169, 197, 139, 193)
        ..cubicTo(103, 188, 76, 166, 63, 142)
        ..quadraticBezierTo(53, 121, 59, 102)
        ..close(),
      face,
    );
    // Left temple clasp and the indicator on its side.
    shape(
      Path()
        ..moveTo(24, 98)
        ..cubicTo(21, 116, 57, 125, 83, 129)
        ..lineTo(83, 158)
        ..cubicTo(55, 155, 27, 148, 24, 132)
        ..quadraticBezierTo(22, 116, 24, 98)
        ..close(),
      light(const Color(0xffb6b3c4), .48),
    );
    c.save();
    c.translate(82, 141);
    c.rotate(.21);
    c.skew(.24, 0);
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-13, -15, 29, 31),
        const Radius.circular(9),
      ),
      p..color = const Color(0xff686578),
    );
    _bar(
      c,
      p..color = power > .01 ? Color.lerp(hue, ink, .12)! : panel,
      -4,
      -3,
      12,
      5,
    );
    c.restore();
    c.save();
    c.translate(204, 87);
    c.rotate(-.18);
    c.scale(.77);
    _sunrise(
      c,
      light(const Color(0xff767183), .39),
      light(const Color(0xff91869b), .4),
    );
    c.restore();
    c.restore();
  }

  @override
  bool shouldRepaint(_MaskPainter old) => hue != old.hue || power != old.power;
}

class LightSymbol extends StatelessWidget {
  const LightSymbol(
    this.mood, {
    super.key,
    required this.color,
    required this.size,
    required this.selected,
  });
  final bool mood, selected;
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _LightSymbol(mood, color, selected),
  );
}

class _LightSymbol extends CustomPainter {
  const _LightSymbol(this.mood, this.color, this.selected);
  final bool mood, selected;
  final Color color;
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.scale(size.width / 30);
    final p = Paint()..color = color;
    if (mood) {
      c.translate(15, 15);
      for (var i = 0; i < 6; i++) {
        p.color = selected
            ? color
            : [accent, warm, const Color(0xff89d8c9)][i % 3];
        c.drawOval(const Rect.fromLTWH(-4.9, -14, 9.8, 14), p);
        c.rotate(math.pi / 3);
      }
      c.drawCircle(Offset.zero, 4.1, p..color = selected ? ink : panel);
    } else {
      c.drawPath(
        Path()
          ..moveTo(14, 2)
          ..cubicTo(4, 2, 0, 12, 4, 21)
          ..cubicTo(9, 31, 24, 30, 28, 17)
          ..cubicTo(15, 23, 8, 10, 14, 2)
          ..close(),
        p,
      );
      _spark(c, p, 21.8, 8, 5.3);
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_LightSymbol old) =>
      mood != old.mood || color != old.color || selected != old.selected;
}

/// A paper-like sun, two distant ridges, and a calm lake. All paths are opaque.
/// The compact composition leaves clear sky on the left for the alarm time.
class Dawn extends StatelessWidget {
  const Dawn({
    super.key,
    this.phase = 1,
    this.compact = false,
    this.enabled = true,
  });
  final double phase;
  final bool compact, enabled;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _Scene(phase, compact, enabled));
}

class _Scene extends CustomPainter {
  const _Scene(this.phase, this.compact, this.enabled);
  final double phase;
  final bool compact, enabled;
  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height;
    final p = Paint();
    final t = enabled ? phase : 0.0;
    Color mix(int night, int day) => Color.lerp(Color(night), Color(day), t)!;
    final sky = enabled ? mix(0xff39375e, 0xffffc69d) : const Color(0xffc2bedd);
    c.drawRect(Offset.zero & s, p..color = sky);
    final sx = w * (compact ? .762 : .714);
    final y = h * (compact ? .742 : .69);
    final r = math.min(w * .143, h * (compact ? .251 : .255));
    final sy = y - r * (.17 + .43 * t);
    final water = mix(0xff595d8c, 0xffff946c);
    final mountain = mix(0xff7879a2, 0xffff9d6b);
    final ridge = mix(0xff494868, 0xffe37767);
    final front = mix(0xff302f50, 0xff8770a9);
    final pale = mix(0xffe2deff, 0xfffff0bd);
    c.save();
    c.clipRect(Offset.zero & s);
    if (t < .55) {
      final sparkle = Color.lerp(sky, pale, 1 - t / .55)!;
      for (final o
          in compact
              ? [
                  const Offset(.57, .36),
                  const Offset(.68, .19),
                  const Offset(.925, .48),
                ]
              : [
                  const Offset(.09, .42),
                  const Offset(.3, .51),
                  const Offset(.4, .33),
                  const Offset(.48, .46),
                  const Offset(.62, .14),
                  const Offset(.87, .4),
                  const Offset(.94, .57),
                ]) {
        _spark(c, p..color = sparkle, o.dx * w, o.dy * h, h * .018);
      }
    }
    if (enabled) {
      c.drawCircle(Offset(sx, sy), r, p..color = pale);
    } else {
      final crescent = Path.combine(
        PathOperation.difference,
        Path()..addOval(
          Rect.fromCircle(center: Offset(sx, sy - r * .32), radius: r * .78),
        ),
        Path()..addOval(
          Rect.fromCircle(
            center: Offset(sx + r * .36, sy - r * .64),
            radius: r * .72,
          ),
        ),
      );
      c.drawPath(crescent, p..color = pale);
    }
    // Wind-swept horizontal islands of cloud.
    final cloud = Color.lerp(sky, pale, .63)!;
    _bar(
      c,
      p..color = cloud,
      w * (compact ? .54 : .37),
      h * (compact ? .365 : .40),
      w * .13,
      h * .033,
    );
    _bar(
      c,
      p,
      w * (compact ? .598 : .418),
      h * (compact ? .292 : .337),
      w * .052,
      h * .028,
    );
    _bar(c, p, w * .85, h * .466, w * .106, h * .033);
    final left = compact ? w * .515 : 0.0;
    final shore = Path()
      ..moveTo(left, h)
      ..cubicTo(w * .62, h * .78, w * .64, h * .68, w * .72, y)
      ..lineTo(w, y)
      ..lineTo(w, h)
      ..close();
    if (compact) {
      c.drawPath(shore, p..color = water);
    } else {
      c.drawRect(Rect.fromLTWH(0, y, w, h - y), p..color = water);
    }
    // Slopes behind the water line.
    c.drawPath(
      Path()
        ..moveTo(w, y)
        ..lineTo(w, h * .49)
        ..cubicTo(w * .89, h * .51, w * .875, h * .695, w * .777, h * .694)
        ..quadraticBezierTo(w * .735, h * .715, w * .70, y)
        ..close(),
      p..color = mountain,
    );
    if (!compact) {
      c.drawPath(
        Path()
          ..moveTo(0, y)
          ..lineTo(0, h * .37)
          ..cubicTo(w * .12, h * .39, w * .17, h * .58, w * .26, h * .55)
          ..cubicTo(w * .43, h * .50, w * .47, h * .65, w * .62, y)
          ..close(),
        p,
      );
    }
    c.drawPath(
      Path()
        ..moveTo(w, h * .59)
        ..cubicTo(w * .915, h * .56, w * .907, h * .708, w * .804, y)
        ..lineTo(w, y)
        ..close(),
      p..color = ridge,
    );
    if (compact) {
      c.drawPath(
        Path()
          ..moveTo(w * .445, h)
          ..cubicTo(w * .535, h * .95, w * .577, h * .77, w * .618, h * .77)
          ..quadraticBezierTo(w * .69, h * .78, w * .71, h * .88)
          ..lineTo(w, h * .9)
          ..lineTo(w, h)
          ..close(),
        p,
      );
    } else {
      c.drawPath(
        Path()
          ..moveTo(0, y)
          ..lineTo(0, h * .49)
          ..cubicTo(w * .25, h * .48, w * .29, h * .83, w * .49, y)
          ..close(),
        p,
      );
    }
    for (var i = 0; i < 4; i++) {
      final len = (.145 - i * .027) * w;
      _bar(
        c,
        p..color = Color.lerp(pale, water, .15 * i)!,
        sx - len / 2 + (i.isEven ? 0 : -.016 * w),
        y + h * (.026 + .042 * i),
        len,
        h * .021,
      );
    }
    c.drawPath(
      Path()
        ..moveTo(w, h * .745)
        ..cubicTo(w * .925, h * .73, w * .904, h * .86, w * .849, h * .88)
        ..quadraticBezierTo(w * .795, h * .915, w * .76, h)
        ..lineTo(w, h)
        ..close(),
      p..color = front,
    );
    if (!compact) {
      c.drawPath(
        Path()
          ..moveTo(0, h * .628)
          ..cubicTo(w * .22, h * .59, w * .265, h * .91, w * .46, h * .865)
          ..quadraticBezierTo(w * .58, h * .86, w * .625, h)
          ..lineTo(0, h)
          ..close(),
        p,
      );
    } else {
      c.drawPath(
        Path()
          ..moveTo(w * .40, h)
          ..quadraticBezierTo(w * .555, h * .879, w * .64, h * .946)
          ..lineTo(w * .704, h)
          ..close(),
        p,
      );
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_Scene old) =>
      phase != old.phase || compact != old.compact || enabled != old.enabled;
}
