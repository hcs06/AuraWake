import 'dart:async';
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
                      builder: (_, _) => _Alarms(b),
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
      height: 62,
      width: compact ? 232 : 308,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(46),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Material(
            color: const Color(0xf02a2a37),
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
                        height: 48,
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
                                height: 48,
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
Widget _hint(String text) => Padding(
  padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
  child: Text(text, style: type(14, color: secondary)),
);

class _Alarms extends StatelessWidget {
  const _Alarms(this.b);
  final AlarmBook b;
  @override
  Widget build(BuildContext context) {
    final c = b.c;
    final next = b.nextReady;
    final snoozing = next != null && next.snoozeAt == next.upcoming;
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
    void edit([Alarm? row]) => showPanel<void>(context, _Editor(b, row));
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

    Widget toggle(Alarm a) => Semantics(
      label: '啟用 ${b.format(a.time)}',
      child: Switch(
        value: a.on,
        onChanged: (v) async {
          final ok = await b.change(Alarm.from(a.json)..on = v);
          if (!ok && context.mounted) edit(a);
        },
      ),
    );
    final wait = b.syncStatus;
    final timeLeft = remaining >= 60
        ? '${remaining ~/ 60} 小時${remaining % 60 == 0 ? "" : " ${remaining % 60} 分鐘"}'
        : '$remaining 分鐘';
    return _page([
      Row(
        children: [
          const SunriseMark(width: 26),
          const SizedBox(width: 9),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text('AuraWake', style: type(24, spacing: -.9)),
            ),
          ),
          if (!empty)
            CircleAction(Icons.add_rounded, '新增鬧鐘', () => edit(), active: true),
        ],
      ),
      if (empty) ...[
        SizedBox(
          height: (MediaQuery.sizeOf(context).height * .20).clamp(46, 208),
        ),
        const Horizon(daylight: true),
        const SizedBox(height: 32),
        Center(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(160, 54),
              textStyle: type(17),
            ),
            onPressed: () => edit(),
            icon: const Icon(Icons.add_rounded),
            label: const Text('新增鬧鐘'),
          ),
        ),
      ] else if (ready) ...[
        SizedBox(
          height: b.alarms.length == 1
              ? (MediaQuery.sizeOf(context).height * .105).clamp(24.0, 108.0)
              : 24,
        ),
        Semantics(
          label: '下一次喚醒',
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(28),
              onTap: openHero,
              child: Column(
                children: [
                  Text(
                    snoozing ? '貪睡中' : '$day · $timeLeft 後',
                    style: type(16, color: secondary),
                  ),
                  const SizedBox(height: 5),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      b.format(target!),
                      style: number(
                        94,
                        weight: FontWeight.w400,
                      ).copyWith(height: 1.14, letterSpacing: -3.6),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Horizon(daylight: true),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (snoozing)
          Center(
            child: TextButton(
              onPressed: () => b.change(Alarm.from(next.json)),
              child: const Text('取消貪睡'),
            ),
          )
        else
          Row(
            children: [
              Expanded(
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                  onTap: openHero,
                  title: Text(next.repeat, style: type(17)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (next.music)
                        const Icon(
                          Icons.music_note_rounded,
                          size: 20,
                          color: secondary,
                        ),
                      if (next.mask)
                        const Padding(
                          padding: EdgeInsets.only(left: 7),
                          child: Icon(
                            Icons.wb_twilight_rounded,
                            size: 20,
                            color: peach,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              toggle(next),
            ],
          ),
      ] else ...[
        const SizedBox(height: 34),
        const Horizon(daylight: false),
        const SizedBox(height: 16),
        Text(
          b.next == null ? '尚未啟用鬧鐘' : '尚未完成設定',
          textAlign: TextAlign.center,
          style: type(16, color: secondary),
        ),
        const SizedBox(height: 16),
      ],
      if (permission)
        ActionRow(
          Icons.notifications_none_rounded,
          '開啟鬧鐘權限',
          onTap: () => b.call('authorize', {
            'id': b.status['notifications'] == true ? 'exact' : 'notifications',
          }),
        ),
      if (wait != null && (!c.linked || b.desired != c.state.alarm))
        TextButton.icon(
          onPressed: () {
            if (!c.linked) {
              devicesPanel(context, c, scan: true);
            } else {
              b.sync();
            }
          },
          icon: const Icon(Icons.bluetooth_rounded, size: 18),
          label: Text(wait),
        ),
      if (b.alarms.any((a) => a != next)) ...[
        const SizedBox(height: 14),
        for (final a in b.alarms.where((a) => a != next)) ...[
          const Divider(height: 1, color: Color(0xff353540)),
          ListTile(
            contentPadding: const EdgeInsets.fromLTRB(5, 7, 0, 7),
            title: Text(
              b.format(a.time),
              style: number(32, color: a.on ? ink : secondary),
            ),
            subtitle: Text(a.repeat, style: type(14, color: secondary)),
            trailing: toggle(a),
            onTap: () => edit(a),
          ),
        ],
      ],
    ]);
  }
}
