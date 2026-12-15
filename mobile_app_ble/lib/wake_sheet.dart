import 'package:flutter/cupertino.dart' show CupertinoPicker;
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
  late final hours = FixedExtentScrollController(
    initialItem: widget.initial.hour,
  );
  late final minutes = FixedExtentScrollController(
    initialItem: widget.initial.minute,
  );
  late int h = widget.initial.hour, m = widget.initial.minute;
  @override
  void dispose() {
    hours.dispose();
    minutes.dispose();
    super.dispose();
  }

  static const _step = 66.0;

  Widget wheel({required bool hour}) {
    final count = hour ? 24 : 60;
    final controller = hour ? hours : minutes;
    return Expanded(
      child: Semantics(
        label: hour ? '小時' : '分鐘',
        child: CupertinoPicker(
          scrollController: controller,
          looping: true,
          itemExtent: _step,
          diameterRatio: 5,
          squeeze: 1,
          selectionOverlay: null,
          backgroundColor: Colors.transparent,
          onSelectedItemChanged: (index) {
            if (hour) {
              h = index;
            } else {
              m = index;
            }
            widget.onChanged(h, m);
          },
          children: [
            for (int i = 0; i < count; i++)
              AnimatedBuilder(
                animation: controller,
                child: FractionalTranslation(
                  translation: Offset(hour ? .09 : -.09, .06),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        two(i),
                        style: number(
                          68,
                          color: const Color(0xffe8e1ff),
                          weight: FontWeight.w500,
                        ).copyWith(height: .96, letterSpacing: -1.5),
                      ),
                    ),
                  ),
                ),
                builder: (context, child) {
                  // Follow the drag, including the step across midnight.
                  final position =
                      controller.hasClients && controller.position.hasPixels
                      ? controller.offset / _step
                      : controller.initialItem.toDouble();
                  final delta = ((position - i + count / 2) % count - count / 2)
                      .abs();
                  final distance = MediaQuery.disableAnimationsOf(context)
                      ? delta.round().clamp(0, 1).toDouble()
                      : delta.clamp(0.0, 1.0);
                  return Transform.scale(
                    alignment: Alignment(hour ? .18 : -.18, 0),
                    scale: 1 - .47 * distance,
                    child: child,
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 182,
    child: Stack(
      alignment: Alignment.center,
      children: [
        const Positioned.fill(
          top: 51,
          bottom: 51,
          child: CustomPaint(painter: _TimeBand()),
        ),
        Row(children: [wheel(hour: true), wheel(hour: false)]),
        const IgnorePointer(child: TimeSeparator(64, color: peach)),
      ],
    ),
  );
}

/// One continuous selection band, narrowed at the separator like the mask.
class _TimeBand extends CustomPainter {
  const _TimeBand();

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.height / 2;
    final w = size.width;
    final mid = w / 2;
    final curve = (w * .15).clamp(0.0, 56.0);
    final path = Path()
      ..moveTo(r, 0)
      ..lineTo(mid - curve, 0)
      ..cubicTo(mid - curve / 2, 0, mid - curve / 3, 12, mid, 12)
      ..cubicTo(mid + curve / 3, 12, mid + curve / 2, 0, mid + curve, 0)
      ..lineTo(w - r, 0)
      ..arcToPoint(Offset(w - r, size.height), radius: Radius.circular(r))
      ..lineTo(mid + curve, size.height)
      ..cubicTo(
        mid + curve / 2,
        size.height,
        mid + curve / 3,
        size.height - 12,
        mid,
        size.height - 12,
      )
      ..cubicTo(
        mid - curve / 3,
        size.height - 12,
        mid - curve / 2,
        size.height,
        mid - curve,
        size.height,
      )
      ..lineTo(r, size.height)
      ..arcToPoint(Offset(r, 0), radius: Radius.circular(r))
      ..close();
    canvas.drawPath(path, Paint()..color = const Color(0xff453a64));
  }

  @override
  bool shouldRepaint(_TimeBand oldDelegate) => false;
}
