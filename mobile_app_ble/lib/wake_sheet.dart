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

  Widget wheel({required bool hour}) {
    final count = hour ? 24 : 60;
    return Expanded(
      child: Semantics(
        label: hour ? '小時' : '分鐘',
        child: CupertinoPicker(
          scrollController: hour ? hours : minutes,
          looping: true,
          itemExtent: 59,
          diameterRatio: 4,
          squeeze: 1.02,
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
              Align(
                alignment: Alignment.center,
                child: Padding(
                  padding: EdgeInsets.zero,
                  child: SizedBox(
                    width: 88,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        two(i),
                        style: number(
                          56,
                          color: i == (hour ? h : m)
                              ? const Color(0xffe2d9ff)
                              : secondary,
                        ).copyWith(letterSpacing: 0),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 170,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Row(
          children: [
            for (final left in [true, false]) ...[
              if (!left) const SizedBox(width: 25),
              Expanded(
                child: Container(
                  height: 70,
                  decoration: BoxDecoration(
                    color: const Color(0xff514475),
                    borderRadius: BorderRadius.horizontal(
                      left: Radius.circular(left ? 32 : 12),
                      right: Radius.circular(left ? 12 : 32),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        Row(
          children: [
            wheel(hour: true),
            const SizedBox(
              width: 25,
              child: Center(child: TimeSeparator(47, color: accent)),
            ),
            wheel(hour: false),
          ],
        ),
      ],
    ),
  );
}
