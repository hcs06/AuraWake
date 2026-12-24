import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'art.dart';
import 'protocol.dart';

/// Controls the shared sunrise level. Only the final detent is sent to C3.
class SunriseDial extends StatefulWidget {
  const SunriseDial({
    super.key,
    required this.value,
    required this.enabled,
    required this.commit,
  });

  final int value;
  final bool enabled;
  final Future<bool> Function(int) commit;

  @override
  State<SunriseDial> createState() => _SunriseDialState();
}

const _min = C3Contract.minBrightness;
const _max = C3Contract.wakeMaxBrightness;
const _steps = _max - _min;
const _size = Size(272, 137);
const _origin = Offset(136, 106);
const _radius = 86.0;
const _start = math.pi / 18;
const _sweep = math.pi - 2 * _start;

class _SunriseDialState extends State<SunriseDial> {
  int? pointer;
  double? draft;
  bool sending = false;
  bool get enabled => widget.enabled && !sending;
  double get level => draft ?? widget.value.toDouble();

  @override
  void didUpdateWidget(SunriseDial oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && !sending) {
      pointer = null;
      draft = null;
    }
  }

  double? _read(Offset point) {
    final delta = point - _origin;
    // A small dead zone keeps the pointer stable at its pivot.
    if (delta.distance < 18) return null;
    final angle = math.atan2(delta.dx, math.max(0.0, -delta.dy));
    return _min + _steps * (.5 + angle / _sweep).clamp(0.0, 1.0);
  }

  void _move(Offset point) {
    if (!enabled) return;
    final value = _read(point);
    if (value == null) return;
    if (value.round() != level.round()) HapticFeedback.selectionClick();
    setState(() => draft = value);
  }

  void _cancel() {
    if (!sending && draft != null) setState(() => draft = null);
  }

  Future<void> _set(int value) async {
    if (!enabled || value == widget.value) {
      _cancel();
      return;
    }
    setState(() {
      sending = true;
      draft = value.toDouble();
    });
    try {
      // The controller reports failures and publishes the confirmed value.
      await widget.commit(value);
    } finally {
      if (mounted) {
        setState(() {
          sending = false;
          draft = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = level.round();
    final active = draft != null && !sending;
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      container: true,
      slider: true,
      enabled: enabled,
      label: '日出亮度，所有眼罩鬧鐘共用',
      value: '$n%',
      increasedValue: n < _max ? '${n + 1}%' : null,
      decreasedValue: n > _min ? '${n - 1}%' : null,
      onIncrease: enabled && n < _max ? () => _set(n + 1) : null,
      onDecrease: enabled && n > _min ? () => _set(n - 1) : null,
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox.fromSize(
              size: _size,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  for (final left in [true, false])
                    Positioned(
                      left: left ? 0 : null,
                      right: left ? null : 0,
                      top: 82,
                      child: Text(
                        '${left ? _min : _max}%',
                        textScaler: TextScaler.noScaling,
                        style: number(14, color: secondary),
                      ),
                    ),
                  // Claim only contacts on the dial. Raw up and cancel are
                  // distinct even when a drag has already been recognized.
                  Listener(
                    key: const ValueKey('sunrise-dial'),
                    onPointerDown: (e) {
                      if (!enabled || pointer != null) return;
                      pointer = e.pointer;
                      _move(e.localPosition);
                    },
                    onPointerMove: (e) {
                      if (e.pointer == pointer) _move(e.localPosition);
                    },
                    onPointerCancel: (e) {
                      if (e.pointer != pointer) return;
                      pointer = null;
                      _cancel();
                    },
                    onPointerUp: (e) {
                      if (e.pointer != pointer) return;
                      pointer = null;
                      if (draft != null) _set(level.round());
                    },
                    child: RawGestureDetector(
                      gestures: {
                        if (enabled)
                          EagerGestureRecognizer:
                              GestureRecognizerFactoryWithHandlers<
                                EagerGestureRecognizer
                              >(EagerGestureRecognizer.new, (_) {}),
                      },
                      child: RepaintBoundary(
                        child: TweenAnimationBuilder<double>(
                          duration: active || reduce
                              ? Duration.zero
                              : motion(context),
                          curve: easing,
                          tween: Tween(end: (level - _min) / _steps),
                          builder: (context, t, _) => CustomPaint(
                            size: _size,
                            painter: _DialPainter(t, active: active && !reduce),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('日出亮度', style: type(15, color: secondary)),
              const SizedBox(width: 9),
              Text(
                '$n%',
                style: number(19, color: peach, weight: FontWeight.w600),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DialPainter extends CustomPainter {
  const _DialPainter(this.fraction, {required this.active});
  final double fraction;
  final bool active;

  @override
  bool hitTest(Offset position) {
    final delta = position - _origin;
    return delta.dy <= 10 &&
        delta.distance >= 18 &&
        delta.distance <= _radius + 25;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()..strokeCap = StrokeCap.round;
    final sun = Color.lerp(
      const Color(0xffffa37e),
      const Color(0xffffdf99),
      fraction,
    )!;
    final start = math.pi + _start;
    final angle = start + fraction * _sweep;
    final orbit = Rect.fromCircle(center: _origin, radius: _radius);
    Offset point(double radians, double distance) =>
        _origin + Offset.fromDirection(radians, distance);

    pen
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = const Color(0xff464357);
    canvas.drawArc(orbit, start, _sweep, false, pen);
    if (fraction > 0) {
      canvas.drawArc(
        orbit,
        start,
        _sweep * fraction,
        false,
        pen..color = peach,
      );
    }
    pen.style = PaintingStyle.fill;
    for (int i = 0; i <= _steps; i++) {
      final rad = start + _sweep * i / _steps;
      canvas.drawCircle(
        point(rad, _radius),
        i.isEven ? 3.1 : 2.4,
        pen..color = i <= fraction * _steps ? peach : const Color(0xff938cae),
      );
    }

    // The half sun and the two reflections stay fixed as the arm turns.
    const r = 52.0;
    canvas.drawArc(
      Rect.fromCircle(center: _origin, radius: r),
      math.pi,
      math.pi,
      true,
      pen..color = sun,
    );
    void bar(double y, double half, double stroke, Color color) {
      canvas.drawLine(
        _origin + Offset(-half, y),
        _origin + Offset(half, y),
        pen
          ..strokeWidth = stroke
          ..color = color,
      );
    }

    bar(0, 124, 1.4, sun.withValues(alpha: .5));
    bar(10, 28, 5, accent);
    bar(20, 12, 5, sun);

    // Keep the arm legible on either side of the sun's edge.
    final tip = point(angle, _radius);
    final hub = _origin + const Offset(0, -4);
    canvas.drawLine(
      hub,
      tip,
      pen
        ..color = base
        ..strokeWidth = 8,
    );
    canvas.drawLine(
      hub,
      tip,
      pen
        ..color = peach
        ..strokeWidth = 4,
    );
    canvas.drawCircle(hub, 7, pen..color = nightInk);
    canvas.drawCircle(hub, 3, pen..color = peach);
    if (active) {
      canvas.drawCircle(tip, 20, pen..color = peach.withValues(alpha: .18));
    }
    canvas.drawCircle(tip, 14, pen..color = base);
    canvas.drawCircle(tip, 11, pen..color = peach);
    canvas.drawCircle(tip, 4, pen..color = nightInk);
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.fraction != fraction || old.active != active;
}
