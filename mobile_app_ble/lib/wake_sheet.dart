import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';

import 'art.dart';
import 'components.dart';
import 'protocol.dart';

/// Preview only. There is deliberately no device or schedule writer here.
class SunrisePreview extends StatefulWidget {
  const SunrisePreview(this.target, this.format, {super.key});
  final DateTime target;
  final String Function(DateTime) format;
  @override
  State<SunrisePreview> createState() => _SunrisePreviewState();
}

class _SunrisePreviewState extends State<SunrisePreview>
    with SingleTickerProviderStateMixin {
  late final player = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 15),
    animationBehavior: AnimationBehavior.preserve,
  );
  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.target;
    final start = t.subtract(C3Contract.lead);
    final end = t.subtract(C3Contract.hold);
    String label(DateTime moment) =>
        '${DateUtils.isSameDay(t, moment) ? "" : "前一天 "}${widget.format(moment)}';
    return Sheet('日出預覽', [
      ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: SizedBox(
          height: 174,
          child: AnimatedBuilder(
            animation: player,
            builder: (_, _) => Stack(
              fit: StackFit.expand,
              children: [
                Dawn(
                  phase: Curves.easeInOut.transform(
                    (player.value / .75).clamp(0.0, 1.0),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomLeft,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: ink,
                        foregroundColor: base,
                      ),
                      icon: Icon(
                        player.isAnimating
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
                      onPressed: () => setState(() {
                        if (player.isAnimating) {
                          player.stop();
                        } else {
                          player.forward(
                            from: player.isCompleted ? 0 : player.value,
                          );
                        }
                      }),
                      label: Text(
                        player.isCompleted
                            ? '重播'
                            : player.isAnimating
                            ? '暫停'
                            : player.value > 0
                            ? '繼續'
                            : '預覽 15 秒',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      space,
      Surface(
        child: Column(
          children: [
            ActionRow(
              Icons.nights_stay_outlined,
              '開始漸亮',
              trailing: Text(label(start), style: type(16)),
            ),
            ActionRow(
              Icons.wb_twilight_rounded,
              '維持亮度',
              trailing: Text(label(end), style: type(16)),
            ),
            ActionRow(
              Icons.alarm_rounded,
              '起床',
              trailing: Text(label(t), style: type(16, color: warm)),
            ),
          ],
        ),
      ),
      space,
      Text(
        '預覽只在手機顯示。眼罩會在起床前 20 分鐘開始漸亮，15 分鐘後維持亮度，直到手動關燈或摘下眼罩。',
        style: type(14, color: secondary),
      ),
    ]);
  }
}

class TimeDial extends StatefulWidget {
  const TimeDial({super.key, required this.initial, required this.onChanged});
  final DateTime initial;
  final void Function(int, int) onChanged;
  @override
  State<TimeDial> createState() => _TimeDialState();
}

class _TimeDialState extends State<TimeDial> {
  late int h = widget.initial.hour, m = widget.initial.minute;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 184,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: _FlipColumn(
              label: '小時',
              initial: h,
              count: 24,
              onChange: (value) {
                h = value;
                widget.onChanged(h, m);
              },
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _FlipColumn(
              label: '分鐘',
              initial: m,
              count: 60,
              onChange: (value) {
                m = value;
                widget.onChanged(h, m);
              },
            ),
          ),
        ],
      ),
    ),
  );
}

class _FlipColumn extends StatefulWidget {
  const _FlipColumn({
    required this.initial,
    required this.count,
    required this.label,
    required this.onChange,
  });
  final int initial, count;
  final String label;
  final ValueChanged<int> onChange;

  @override
  State<_FlipColumn> createState() => _FlipColumnState();
}

class _FlipColumnState extends State<_FlipColumn>
    with SingleTickerProviderStateMixin {
  // Keep an unwrapped index so 59 -> 00 moves one notch, even on rapid taps.
  late int index = widget.initial;
  late final position = AnimationController.unbounded(
    vsync: this,
    value: index.toDouble(),
  );
  static const stepHeight = 54.0;

  @override
  void dispose() {
    position.dispose();
    super.dispose();
  }

  void select(int next) {
    if (next == index) return;
    index = next;
    HapticFeedback.selectionClick();
    widget.onChange(index % widget.count);
  }

  void settle(int target) {
    // Commit on release so an immediate save always uses the intended time.
    select(target);
    if (MediaQuery.disableAnimationsOf(context)) {
      position.value = target.toDouble();
      return;
    }
    final extra = (position.value - target).abs().floor().clamp(0, 8);
    position.animateTo(
      target.toDouble(),
      duration: Duration(milliseconds: 170 + extra * 28),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: widget.label,
      value: two(index % widget.count),
      increasedValue: two((index + 1) % widget.count),
      decreasedValue: two((index - 1) % widget.count),
      onIncrease: () => settle(index + 1),
      onDecrease: () => settle(index - 1),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) => settle(
          index +
              (details.localPosition.dy < context.size!.height / 2 ? 1 : -1),
        ),
        onVerticalDragStart: (_) => position.stop(),
        onVerticalDragUpdate: (details) {
          position.value -= details.delta.dy / stepHeight;
          select(position.value.round());
        },
        onVerticalDragEnd: (details) {
          final speed = details.primaryVelocity ?? 0;
          final coast = reduce || speed.abs() < 550
              ? 0.0
              : (-speed / 820).clamp(-10.0, 10.0);
          settle((position.value + coast).round());
        },
        onVerticalDragCancel: () => settle(index),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedBuilder(
                animation: position,
                builder: (context, _) => _Flaps(
                  position: reduce
                      ? position.value.roundToDouble()
                      : position.value,
                  count: widget.count,
                ),
              ),
              Center(child: Container(height: 2.6, color: sheet)),
              for (final x in [-.91, .91])
                Align(
                  alignment: Alignment(x, 0),
                  child: Container(
                    width: 6,
                    height: 19,
                    decoration: BoxDecoration(
                      color: const Color(0xff777488),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: sheet, width: 1.4),
                    ),
                  ),
                ),
              Align(
                alignment: const Alignment(0, -.95),
                child: Icon(
                  Icons.keyboard_arrow_up_rounded,
                  color: secondary.withValues(alpha: .44),
                  size: 20,
                ),
              ),
              Align(
                alignment: const Alignment(0, .95),
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: secondary.withValues(alpha: .44),
                  size: 20,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Both sides use one full-size numeral, clipped on the hinge. Only the
/// visible side of the moving leaf is painted as it crosses 90 degrees.
class _Flaps extends StatelessWidget {
  const _Flaps({required this.position, required this.count});
  final double position;
  final int count;

  Widget half(int index, {required bool top}) => ClipRect(
    clipper: _HalfClip(top),
    child: ColoredBox(
      color: top ? const Color(0xff343441) : const Color(0xff2c2c39),
      child: Center(
        child: FractionallySizedBox(
          widthFactor: .84,
          heightFactor: .78,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              two(index % count),
              style: number(
                110,
                color: const Color(0xffdfd8ff),
                weight: FontWeight.w500,
              ).copyWith(height: 1, letterSpacing: -4),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final current = position.floor();
    final t = position - current;
    final before = t < .5;
    return Stack(
      fit: StackFit.expand,
      children: [
        half(current, top: true),
        half(t == 0 ? current : current + 1, top: false),
        if (t > 0 && t != .5)
          Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, -.0016)
              ..rotateX(math.pi * (before ? t : t - 1)),
            child: half(before ? current : current + 1, top: !before),
          ),
      ],
    );
  }
}

class _HalfClip extends CustomClipper<Rect> {
  const _HalfClip(this.top);
  final bool top;
  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, top ? 0 : size.height / 2, size.width, size.height / 2);
  @override
  bool shouldReclip(_HalfClip oldClipper) => top != oldClipper.top;
}
