import 'package:flutter/cupertino.dart' show CupertinoPicker, CupertinoIcons;
import 'package:flutter/material.dart';

import 'art.dart';
import 'components.dart';
import 'controller.dart';
import 'protocol.dart';

class WakeSheet extends StatefulWidget {
  const WakeSheet(this.c, {super.key});
  final Control c;
  @override
  State<WakeSheet> createState() => _WakeSheetState();
}

class _WakeSheetState extends State<WakeSheet>
    with SingleTickerProviderStateMixin {
  late final initial = widget.c.state.target ?? widget.c.selection;
  late DateTime time = initial;
  late final player = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 15),
  );
  bool saving = false;
  bool preview = false;
  bool failed = false;
  late final bool wasDemo;
  @override
  void initState() {
    super.initState();
    // Capture which endpoint was active when the editor was opened.
    wasDemo = widget.c.demo;
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  void play() {
    setState(() => preview = !preview);
    if (preview) {
      player.forward(from: 0);
    } else {
      player.stop();
    }
  }

  Future<void> commit(bool cancel) async {
    if (saving || widget.c.demo != wasDemo) return;
    setState(() {
      saving = true;
      failed = false;
    });
    final ok = cancel
        ? await widget.c.cancel()
        : await widget.c.schedule(time.hour, time.minute);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
      widget.c.message?.call(
        wasDemo
            ? (cancel ? '已取消展示排程' : '已更新展示時間')
            : (cancel ? '已取消眼罩排程' : '已儲存至眼罩'),
      );
    } else {
      setState(() {
        saving = false;
        failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final target = nextWake(c.now(), time.hour, time.minute);
        final start = target.subtract(C3Contract.lead);
        final end = target.subtract(C3Contract.hold);
        final enabled = c.online && !saving && !c.busy && c.demo == wasDemo;

        final height = MediaQuery.sizeOf(context).height;
        final compact = height < 745;
        final acrossMidnight = start.day != target.day;
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: compact ? 177 : 210,
                  child: RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: player,
                      builder: (context, _) {
                        final phase = preview
                            ? Curves.easeInOut.transform(
                                (player.value / .75).clamp(0.0, 1.0),
                              )
                            : 1.0;
                        final done = player.isCompleted && preview;
                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            Dawn(phase: phase),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                22,
                                17,
                                18,
                                20,
                              ),
                              child: Column(
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerLeft,
                                          child: Text(
                                            c.demo ? '日出喚醒 · 展示' : '日出喚醒',
                                            style: type(
                                              24,
                                              weight: FontWeight.w600,
                                              color: phase < .4
                                                  ? ink
                                                  : nightInk,
                                            ),
                                          ),
                                        ),
                                      ),
                                      CircleAction(
                                        CupertinoIcons.xmark,
                                        '關閉',
                                        saving
                                            ? null
                                            : () => Navigator.pop(context),
                                      ),
                                    ],
                                  ),
                                  const Spacer(),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Material(
                                      color: ink,
                                      shape: const StadiumBorder(),
                                      clipBehavior: Clip.antiAlias,
                                      child: InkWell(
                                        onTap: done
                                            ? () => player.forward(from: 0)
                                            : play,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 17,
                                            vertical: 14,
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                done
                                                    ? CupertinoIcons
                                                          .arrow_counterclockwise
                                                    : preview
                                                    ? CupertinoIcons.stop_fill
                                                    : CupertinoIcons.play_fill,
                                                size: 16,
                                                color: nightInk,
                                              ),
                                              const SizedBox(width: 9),
                                              Flexible(
                                                child: Text(
                                                  done
                                                      ? '重播'
                                                      : preview
                                                      ? '停止預覽'
                                                      : '預覽 15 秒',
                                                  style: type(
                                                    15,
                                                    color: nightInk,
                                                    weight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(21, 21, 21, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '15 秒預覽只在手機畫面播放，不會控制眼罩。實際日出漸亮需 15 分鐘，光球每圈約 15 秒；起床前保留 5 分鐘白天光，之後仍亮至手動停止或摘下眼罩。',
                        style: type(12, color: secondary),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        target.day == c.now().day ? '今天起床' : '明天起床',
                        style: type(16, color: secondary),
                        textAlign: TextAlign.center,
                      ),
                      SizedBox(height: compact ? 6 : 12),
                      IgnorePointer(
                        ignoring: saving,
                        child: TimeDial(
                          initial: initial,
                          onChanged: (h, m) {
                            setState(() {
                              time = DateTime(2000, 1, 1, h, m);
                              failed = false;
                            });
                          },
                        ),
                      ),
                      SizedBox(height: compact ? 10 : 22),
                      LayoutBuilder(
                        builder: (context, b) {
                          final wrap =
                              MediaQuery.textScalerOf(context).scale(16) > 20 ||
                              b.maxWidth < 308;
                          final steps = [
                            (start, '開始漸亮', accent),
                            (end, '完成漸亮', warm),
                            (target, '起床', const Color(0xffffdfa3)),
                          ];
                          return Column(
                            children: [
                              SizedBox(
                                height: 16,
                                child: AnimatedBuilder(
                                  animation: player,
                                  builder: (context, _) {
                                    final x = player.value;
                                    final progress = x < .75
                                        ? x / 1.5
                                        : .5 + (x - .75) * 2;
                                    final running =
                                        preview && !player.isCompleted;
                                    final offset = running ? progress : 1.0;
                                    return Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: b.maxWidth / 6 - 7,
                                      ),
                                      child: Stack(
                                        alignment: Alignment.centerLeft,
                                        children: [
                                          Positioned(
                                            left: 6,
                                            right: 6,
                                            child: Container(
                                              height: 4,
                                              color: const Color(0xff444351),
                                            ),
                                          ),
                                          Positioned(
                                            left: 6,
                                            width: offset * b.maxWidth * 2 / 3,
                                            child: Container(
                                              height: 4,
                                              color: accent,
                                            ),
                                          ),
                                          for (int i = 0; i < 3; i++)
                                            Positioned(
                                              left: i * b.maxWidth / 3,
                                              child: Container(
                                                width: 14,
                                                height: 14,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: offset >= i / 2
                                                      ? steps[i].$3
                                                      : const Color(0xff605e71),
                                                ),
                                              ),
                                            ),
                                          if (running)
                                            Positioned(
                                              left: offset * b.maxWidth * 2 / 3,
                                              child: Container(
                                                width: 14,
                                                height: 14,
                                                decoration: const BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: ink,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(height: 9),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (final item in steps)
                                    Expanded(
                                      child: Column(
                                        children: [
                                          Text(
                                            item.$2,
                                            style: type(15, color: secondary),
                                            textAlign: TextAlign.center,
                                          ),
                                          const SizedBox(height: 6),
                                          FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text(
                                              (acrossMidnight
                                                      ? dayTime(
                                                          item.$1,
                                                          c.now(),
                                                        )
                                                      : hhmm(item.$1))
                                                  .replaceFirst(
                                                    ' ',
                                                    wrap ? '\n' : ' ',
                                                  ),
                                              textAlign: TextAlign.center,
                                              style: type(
                                                18,
                                                color: item.$1 == target
                                                    ? warm
                                                    : ink,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                      SizedBox(height: compact ? 20 : 30),
                      if (failed ||
                          !c.online ||
                          start.isBefore(c.now()) ||
                          c.state.running)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            !c.online
                                ? '已離線，請重新連接。'
                                : failed
                                ? '眼罩未確認，請重試。'
                                : c.state.running
                                ? '儲存將停止本次喚醒。'
                                : '已進入漸亮時段，配戴後會從目前進度開始。',
                            textAlign: TextAlign.center,
                            style: type(
                              15,
                              color: secondary,
                              weight: FontWeight.w500,
                            ),
                          ),
                        ),
                      TextButton.icon(onPressed:saving ? null : c.soundSettings,
                        icon:const Icon(Icons.alarm),label:const Text('聲音喚醒 · 鈴聲與音量')),
                      MainButton(
                        saving
                            ? '處理中'
                            : c.demo
                            ? '儲存展示時間'
                            : '儲存至眼罩',
                        enabled ? () => commit(false) : null,
                        pending: saving,
                      ),
                      if (!c.demo &&
                          c.linked &&
                          c.state.canLight &&
                          !c.state.running)
                        TextButton.icon(
                          onPressed: !enabled
                              ? null
                              : () async {
                                  final next = c.state.mode == Light.wake
                                      ? Light.off
                                      : Light.wake;
                                  if (await c.mode(next) && context.mounted) {
                                    Navigator.pop(context);
                                  }
                                },
                          icon: const Icon(CupertinoIcons.sunrise),
                          label: Text(
                            c.state.mode == Light.wake ? '停止眼罩燈光' : '立即在眼罩播放日出',
                          ),
                        ),
                      if (c.scheduled)
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: secondary,
                            textStyle: type(16),
                          ),
                          onPressed: enabled ? () => commit(true) : null,
                          child: Text(c.state.running ? '停止這次喚醒' : '取消這次喚醒'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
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
                alignment: hour ? Alignment.centerRight : Alignment.centerLeft,
                child: Padding(
                  padding: EdgeInsets.only(
                    left: hour ? 0 : 8,
                    right: hour ? 8 : 0,
                  ),
                  child: SizedBox(
                    width: 70,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        two(i),
                        style: number(
                          47,
                          color: i == (hour ? h : m) ? ink : secondary,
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
        Container(
          height: 61,
          decoration: BoxDecoration(
            color: panel,
            borderRadius: BorderRadius.circular(19),
          ),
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
