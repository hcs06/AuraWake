import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'alarm_book.dart';
import 'art.dart';
import 'horizon.dart';
import 'components.dart';
import 'controller.dart';
import 'devices.dart';
import 'protocol.dart';
import 'wake_sheet.dart';

part 'expressive.dart';
part 'clock_editor.dart';
part 'clock_settings.dart';

class ClockHome extends StatefulWidget {
  const ClockHome(this.c, this.mask, {super.key});
  final Control c;
  final Widget mask;
  @override
  State<ClockHome> createState() => _ClockHomeState();
}

class _ClockHomeState extends State<ClockHome> {
  late final b = AlarmBook(widget.c)..start();
  int page = 0;
  bool compact = false;
  @override
  void dispose() {
    b.dispose();
    super.dispose();
  }

  void go(int index) {
    if (index == page) return;
    b.stop();
    HapticFeedback.selectionClick();
    setState(() {
      page = index;
      compact = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: page == 0,
      onPopInvokedWithResult: (done, _) {
        if (!done) go(0);
      },
      child: Scaffold(
        body: Stack(
          children: [
            Positioned.fill(
              child: NotificationListener<ScrollUpdateNotification>(
                onNotification: (e) {
                  if (e.depth == 0 &&
                      e.scrollDelta != null &&
                      e.scrollDelta!.abs() > 1) {
                    final hide = e.scrollDelta! > 0 && e.metrics.pixels > 32;
                    if (compact != hide) setState(() => compact = hide);
                  }
                  return false;
                },
                child: IndexedStack(
                  index: page,
                  children: [
                    ListenableBuilder(
                      listenable: Listenable.merge([b, widget.c]),
                      builder: (_, _) => _Alarms(b, () => go(1)),
                    ),
                    widget.mask,
                    ListenableBuilder(
                      listenable: Listenable.merge([b, widget.c]),
                      builder: (_, _) => _Settings(b),
                    ),
                  ],
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: SafeArea(
                minimum: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                child: ListenableBuilder(
                  listenable: b,
                  builder: (_, _) {
                    final id = b.status['ringing'];
                    if (id == null) return _Dock(page, go, compact);
                    final row = b.alarms
                        .where((row) => row.id == id)
                        .firstOrNull;
                    return Surface(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('起床時間到了', style: type(22, color: warm)),
                            space,
                            Row(
                              children: [
                                if (row != null) ...[
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () => b.call('later'),
                                      child: Text('貪睡 ${row.snooze} 分鐘'),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                ],
                                Expanded(
                                  child: FilledButton(
                                    onPressed: () => b.call('dismiss'),
                                    child: const Text('停止鬧鐘'),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Dock extends StatelessWidget {
  const _Dock(this.index, this.go, this.compact);
  final int index;
  final ValueChanged<int> go;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    const icons = [
      Icons.alarm_rounded,
      Icons.bedtime_outlined,
      Icons.settings_outlined,
    ];
    const names = ['鬧鐘', '眼罩', '設定'];
    return AnimatedContainer(
      duration: motion(context),
      curve: easing,
      height: 66,
      width: compact ? 246 : 344,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(46),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Material(
            color: const Color(0xe9363646),
            child: Padding(
              padding: const EdgeInsets.all(7),
              child: Stack(
                children: [
                  AnimatedAlign(
                    alignment: Alignment(index - 1.0, 0),
                    duration: motion(context),
                    curve: easing,
                    child: FractionallySizedBox(
                      widthFactor: 1 / 3,
                      child: Container(
                        height: 52,
                        decoration: const ShapeDecoration(
                          shape: StadiumBorder(),
                          color: accent,
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (int i = 0; i < 3; i++)
                        Expanded(
                          child: Semantics(
                            selected: index == i,
                            button: true,
                            label: names[i],
                            excludeSemantics: true,
                            onTap: () => go(i),
                            child: InkWell(
                              customBorder: const StadiumBorder(),
                              onTap: () => go(i),
                              child: SizedBox(
                                height: 52,
                                child: Center(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            icons[i],
                                            size: 23,
                                            color: index == i
                                                ? base
                                                : secondary,
                                          ),
                                          if (!compact || i == index) ...[
                                            const SizedBox(width: 6),
                                            Text(
                                              names[i],
                                              style: type(
                                                15,
                                                color: index == i ? base : ink,
                                                weight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Widget _page(List<Widget> children) => SafeArea(
  child: Padding(
    padding: const EdgeInsets.only(bottom: 82),
    child: SingleChildScrollView(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 570),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ),
    ),
  ),
);
Widget _section(String text, [Widget? action]) => Padding(
  padding: const EdgeInsets.fromLTRB(4, 22, 0, 11),
  child: Row(
    children: [
      Expanded(
        child: Text(text, style: type(20, weight: FontWeight.w600)),
      ),
      ?action,
    ],
  ),
);
Widget _hint(String text) => Padding(
  padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
  child: Text(text, style: type(14, color: secondary)),
);

class _Alarms extends StatelessWidget {
  const _Alarms(this.b, this.openMask);
  final AlarmBook b;
  final VoidCallback openMask;
  @override
  Widget build(BuildContext context) {
    final c = b.c;
    final next = b.nextReady;
    final snoozing = next != null && next.snoozeAt == next.upcoming;
    final pending = next == null && b.next != null;
    final now = c.now();
    final target = next?.target;
    final remaining = target == null
        ? 0
        : ((target.difference(now).inSeconds + 59) ~/ 60).clamp(0, 999999);
    final day = target == null
        ? ''
        : DateUtils.isSameDay(target, now)
        ? '今天'
        : DateUtils.isSameDay(
            target,
            DateTime(now.year, now.month, now.day + 1),
          )
        ? '明天'
        : '週${weekdays[target.weekday - 1]}';
    void edit([Alarm? row, int? hour, int? minute]) =>
        showPanel<void>(context, _Editor(b, row, hour: hour, minute: minute));
    final ready = next != null;
    final permission =
        b.alarms.any((a) => a.music && (a.on || a.snoozeAt > 0)) &&
        (b.status['notifications'] != true || b.status['exact'] != true);
    final empty = b.alarms.isEmpty;
    void openHero() {
      if (snoozing) {
        showPanel<void>(
          context,
          Builder(
            builder: (ctx) => Sheet('貪睡至 ${b.format(next.target)}', [
              MainButton('取消貪睡', () async {
                if (await b.change(Alarm.from(next.json)) && ctx.mounted) {
                  Navigator.pop(ctx);
                }
              }),
            ]),
          ),
        );
      } else {
        edit(next ?? b.next);
      }
    }

    final caption = snoozing
        ? '貪睡中 · $day'
        : ready
        ? '下一次喚醒 · $day'
        : pending
        ? '尚未完成設定'
        : empty
        ? '第一個鬧鐘'
        : '尚未啟用鬧鐘';
    return _page([
      Row(
        children: [
          const SunriseMark(width: 31),
          const SizedBox(width: 9),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text('AuraWake', style: type(27, spacing: -1)),
            ),
          ),
          Text(
            '${now.month} 月 ${now.day} 日  週${weekdays[now.weekday - 1]}',
            style: type(14, color: secondary),
          ),
        ],
      ),
      const SizedBox(height: 21),
      Material(
        clipBehavior: Clip.antiAlias,
        color: peach,
        borderRadius: BorderRadius.circular(36),
        child: Stack(
          children: [
            Positioned.fill(child: Horizon(daylight: ready || empty)),
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: openHero,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(23, 23, 20, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            snoozing
                                ? Icons.snooze_rounded
                                : ready || empty
                                ? Icons.wb_twilight_rounded
                                : Icons.nightlight_round,
                            color: nightInk,
                            size: 22,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              caption,
                              style: type(
                                16,
                                color: nightInk,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (!empty)
                            const Icon(
                              Icons.arrow_outward_rounded,
                              size: 21,
                              color: nightInk,
                            ),
                        ],
                      ),
                      SizedBox(height: ready ? 8 : 18),
                      if (ready) ...[
                        FractionallySizedBox(
                          widthFactor: .70,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                b.format(target!),
                                style: number(
                                  78,
                                  color: nightInk,
                                ).copyWith(letterSpacing: -3, height: 1.07),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        FractionallySizedBox(
                          widthFactor: .68,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '${remaining >= 60 ? "還有 ${remaining ~/ 60} 小時 " : "還有 "}${remaining % 60} 分鐘',
                              style: type(16, color: nightInk),
                            ),
                          ),
                        ),
                      ] else ...[
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            pending
                                ? '喚醒待確認'
                                : empty
                                ? '幾點起床？'
                                : '鬧鐘已關閉',
                            style: type(
                              35,
                              color: nightInk,
                              weight: FontWeight.w600,
                              spacing: -1.1,
                            ),
                          ),
                        ),
                        const SizedBox(height: 17),
                        if (empty)
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: nightInk,
                              foregroundColor: ink,
                              minimumSize: const Size(0, 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 19,
                              ),
                            ),
                            onPressed: () => edit(),
                            icon: const Icon(Icons.add_rounded),
                            label: Text('新增鬧鐘', style: type(16)),
                          )
                        else
                          Text(
                            pending ? '點此查看設定' : '點此新增鬧鐘',
                            style: type(16, color: nightInk),
                          ),
                      ],
                      SizedBox(height: empty ? 166 : 149),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      if (permission) ...[
        space,
        Surface(
          child: ActionRow(
            Icons.warning_amber_rounded,
            '手機鬧鐘權限不足',
            detail: '點此開啟權限，返回後自動排程',
            onTap: () => b.call('authorize', {
              'id': b.status['notifications'] == true
                  ? 'exact'
                  : 'notifications',
            }),
          ),
        ),
      ],
      if (b.syncStatus case final String status) ...[
        const SizedBox(height: 10),
        Material(
          color: panel,
          borderRadius: BorderRadius.circular(24),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            leading: Icon(
              c.linked
                  ? Icons.bluetooth_connected_rounded
                  : Icons.bluetooth_rounded,
              color: c.linked ? _mint : accent,
            ),
            title: Text(status, style: type(15)),
            trailing: const Icon(Icons.chevron_right_rounded, color: secondary),
            onTap: () {
              if (!c.linked) {
                devicesPanel(context, c, scan: true);
              } else if (b.desired == c.state.alarm) {
                openMask();
              } else {
                b.sync();
              }
            },
          ),
        ),
      ],
      if (empty) ...[
        _section('快速設定'),
        Row(
          children: [
            for (final (h, m) in [(6, 30), (7, 0), (8, 0)]) ...[
              if (h > 6) const SizedBox(width: 8),
              Expanded(
                child: Material(
                  color: panel,
                  borderRadius: BorderRadius.circular(24),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => edit(null, h, m),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 17, 8, 15),
                      child: Column(
                        children: [
                          Icon(
                            h == 6
                                ? Icons.wb_twilight_rounded
                                : h == 7
                                ? Icons.wb_sunny_outlined
                                : Icons.wb_cloudy_outlined,
                            color: h == 6
                                ? accent
                                : h == 7
                                ? peach
                                : _mint,
                            size: 27,
                          ),
                          const SizedBox(height: 10),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              b.format(DateTime(2000, 1, 1, h, m)),
                              style: number(24),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 20),
        Text(
          '手機可獨立響鈴，也能搭配眼罩漸亮',
          textAlign: TextAlign.center,
          style: type(14, color: secondary),
        ),
      ] else ...[
        _section(
          '我的鬧鐘',
          FilledButton.icon(
            onPressed: () => edit(),
            icon: const Icon(Icons.add_rounded, size: 21),
            label: const Text('新增'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 46),
              padding: const EdgeInsets.symmetric(horizontal: 18),
            ),
          ),
        ),
        for (final a in b.alarms) ...[
          Material(
            color: a.on ? const Color(0xff302d42) : const Color(0xff252531),
            borderRadius: BorderRadius.circular(28),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => edit(a),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 16, 17),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              b.format(a.time),
                              style: number(
                                44,
                                color: a.on ? ink : secondary,
                              ).copyWith(height: 1.1),
                            ),
                          ),
                        ),
                        Semantics(
                          label: '啟用 ${b.format(a.time)}',
                          child: Switch(
                            value: a.on,
                            onChanged: (v) async {
                              final ok = await b.change(
                                Alarm.from(a.json)..on = v,
                              );
                              if (!ok && context.mounted) edit(a);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      a.repeat,
                      style: type(15, color: a.on ? ink : secondary),
                    ),
                    const SizedBox(height: 13),
                    Wrap(
                      spacing: 7,
                      runSpacing: 6,
                      children: [
                        if (a.music)
                          _tag(
                            Icons.music_note_rounded,
                            a.legacy ? '原有鈴聲' : b.title(a.track),
                            a.on ? accent : secondary,
                          ),
                        if (a.mask)
                          _tag(
                            Icons.wb_twilight_rounded,
                            b.maskReady(a)
                                ? '${b.format(a.target.subtract(C3Contract.lead))} 漸亮'
                                : a.on && a.at ~/ 1000 != b.desired
                                ? '等待同步'
                                : a.music
                                ? '眼罩喚醒'
                                : '僅眼罩喚醒',
                            a.on ? peach : secondary,
                          ),
                      ],
                    ),
                    if (a.snoozeAt > 0)
                      TextButton(
                        onPressed: () => b.change(Alarm.from(a.json)),
                        child: Text(
                          '取消貪睡 · ${b.format(DateTime.fromMillisecondsSinceEpoch(a.snoozeAt))}',
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    ]);
  }

  Widget _tag(IconData icon, String name, Color tint) => Container(
    decoration: ShapeDecoration(
      shape: const StadiumBorder(),
      color: tint.withValues(alpha: .105),
    ),
    padding: const EdgeInsets.fromLTRB(9, 6, 12, 6),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: tint),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            name,
            overflow: TextOverflow.ellipsis,
            style: type(13, color: tint),
          ),
        ),
      ],
    ),
  );
}
