import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'alarm_book.dart';
import 'art.dart';
import 'horizon.dart';
import 'sunrise_dial.dart';
import 'components.dart';
import 'controller.dart';
import 'devices.dart';
import 'protocol.dart';
import 'wake_sheet.dart';

part 'expressive.dart';
part 'clock_editor.dart';
part 'alarm_list.dart';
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
  static const _homePage = 1; // 眼罩
  int page = _homePage;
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
      canPop: page == _homePage,
      onPopInvokedWithResult: (done, _) {
        if (!done) go(_homePage);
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
                child: _TabTransition(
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
                    if (id == null) {
                      return MotionSwap(false, _Dock(page, go, compact));
                    }
                    final row = b.alarms
                        .where((row) => row.id == id)
                        .firstOrNull;
                    return MotionSwap(
                      true,
                      Surface(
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
                            child: PressFeedback(
                              scale: .925,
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
                                            TweenAnimationBuilder<Color?>(
                                              tween: ColorTween(
                                                end: index == i
                                                    ? base
                                                    : secondary,
                                              ),
                                              duration: motion(context),
                                              builder: (_, color, _) =>
                                                  AnimatedScale(
                                                    duration: motion(context),
                                                    curve: easing,
                                                    scale: index == i
                                                        ? 1.08
                                                        : 1,
                                                    child: Icon(
                                                      icons[i],
                                                      size: 23,
                                                      color: color,
                                                    ),
                                                  ),
                                            ),
                                            resizeWithMotion(
                                              context,
                                              child: !compact || i == index
                                                  ? Padding(
                                                      padding:
                                                          const EdgeInsets.only(
                                                            left: 6,
                                                          ),
                                                      child:
                                                          AnimatedDefaultTextStyle(
                                                            duration: motion(
                                                              context,
                                                            ),
                                                            style: type(
                                                              15,
                                                              color: index == i
                                                                  ? base
                                                                  : ink,
                                                              weight: FontWeight
                                                                  .w600,
                                                            ),
                                                            child: Text(
                                                              names[i],
                                                            ),
                                                          ),
                                                    )
                                                  : const SizedBox.shrink(),
                                            ),
                                          ],
                                        ),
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

/// Retain scroll positions and unfinished local edits. Only the visible
/// page accepts input or runs ongoing animations.
class _TabTransition extends StatelessWidget {
  const _TabTransition({required this.index, required this.children});
  final int index;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      for (int i = 0; i < children.length; i++)
        TweenAnimationBuilder<double>(
          tween: Tween(end: index == i ? 1 : 0),
          duration: motion(context),
          curve: easing,
          child: TickerMode(enabled: index == i, child: children[i]),
          builder: (context, t, child) => Offstage(
            offstage: t == 0,
            child: IgnorePointer(
              ignoring: index != i,
              child: ExcludeSemantics(
                excluding: index != i,
                child: Opacity(
                  opacity: t,
                  child: FractionalTranslation(
                    translation: Offset(0, (1 - t) * .022),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class _Alarms extends StatelessWidget {
  const _Alarms(this.b);
  final AlarmBook b;

  @override
  Widget build(BuildContext context) {
    final c = b.c;
    final next = b.nextReady;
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
    final duration = [
      if (remaining >= 60) '${remaining ~/ 60} 小時',
      if (remaining % 60 != 0) '${remaining % 60} 分鐘',
    ].join(' ');
    final action = next != null && next.music && b.phoneReady ? '響鈴' : '喚醒';
    final summary = next == null
        ? (b.next == null ? '尚未啟用鬧鐘' : '尚未完成設定')
        : remaining == 0
        ? '即將$action'
        : '$duration後$action';
    // Keep the visual order stable when a switch changes. The book itself
    // remains ordered by next occurrence for scheduling and mask sync.
    final rows = [...b.alarms]
      ..sort((a, b) {
        final result = (a.hour * 60 + a.minute).compareTo(
          b.hour * 60 + b.minute,
        );
        return result != 0 ? result : a.id.compareTo(b.id);
      });
    final wait = b.syncStatus;
    final desired = b.desired;
    final maskRow = desired == 0
        ? null
        : rows
              .where((a) => a.on && a.mask && a.at ~/ 1000 == desired)
              .firstOrNull;
    final permission =
        rows.any((a) => a.music && (a.on || a.snoozeAt > 0)) && !b.phoneReady;
    void edit([Alarm? a]) => showPanel<void>(context, _Editor(b, a));

    Widget connect(String message) => TextButton.icon(
      onPressed: () {
        if (!c.linked) {
          devicesPanel(context, c, scan: true);
        } else {
          b.sync();
        }
      },
      icon: const Icon(Icons.bluetooth_rounded, size: 18),
      label: Text(message, textAlign: TextAlign.center),
    );
    final needsSync =
        wait != null && (!c.linked || !b.clockReady || !b.matches);
    final empty = rows.isEmpty;
    final queued = b.targets.toSet();
    final pending = queued.difference(b.deviceTargets.toSet());
    final header = Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 6),
      child: Row(
        children: [
          const SunriseMark(width: 26),
          const SizedBox(width: 10),
          Expanded(child: Text('AuraWake', style: type(24, spacing: -.9))),
          MotionSwap(
            empty,
            empty
                ? const SizedBox(height: 48)
                : CircleAction(
                    Icons.add_rounded,
                    '新增鬧鐘',
                    () => edit(),
                    active: true,
                  ),
          ),
        ],
      ),
    );
    final brightness = c.online ? c.state.wakeBrightness : null;
    final dial = brightness == null
        ? null
        : SunriseDial(
            value: brightness,
            enabled: !c.busy,
            commit: c.setWakeBrightness,
          );
    final summaryPanel = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          icon: const Icon(Icons.wb_twilight),
          label: const Text('實體日出展示 · 35 秒'),
          onPressed: () => showPanel<void>(context, _DemoSun(b)),
        ),
        if (!c.online)
          connect('連接眼罩設定日出亮度')
        else if (brightness == null)
          Text('更新眼罩韌體後可預設日出亮度', style: type(14)),
        MotionSwap(
          permission,
          permission
              ? ActionRow(
                  Icons.notifications_none_rounded,
                  '開啟鬧鐘權限',
                  onTap: () => b.call('authorize', {
                    'id': b.status['notifications'] == true
                        ? 'exact'
                        : 'notifications',
                  }),
                )
              : const SizedBox.shrink(),
        ),
        MotionSwap(
          maskRow == null && needsSync ? wait : null,
          needsSync && maskRow == null
              ? connect(wait)
              : const SizedBox.shrink(),
        ),
        MotionSwap(
          empty,
          empty
              ? Column(
                  children: [
                    SizedBox(
                      height:
                          (MediaQuery.sizeOf(context).height *
                                  (dial == null ? .19 : .115))
                              .clamp(46, 195),
                    ),
                    dial ?? const Horizon(daylight: true),
                    const SizedBox(height: 32),
                    PressFeedback(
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
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: MediaQuery.sizeOf(context).height < 720 ? 12 : 26,
                    ),
                    if (dial == null) ...[
                      Center(
                        child: SizedBox(
                          width: 215,
                          height: 57,
                          child: FittedBox(
                            child: SizedBox(
                              width: 360,
                              child: Horizon(daylight: next != null),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 13),
                    ],
                    MotionSwap(
                      summary,
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          summary,
                          style: type(
                            29,
                            weight: FontWeight.w600,
                            color: next == null ? secondary : ink,
                          ),
                        ),
                      ),
                    ),
                    if (dial != null) ...[const SizedBox(height: 10), dial],
                    SizedBox(
                      height: MediaQuery.sizeOf(context).height < 720 ? 16 : 24,
                    ),
                    if (pending.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Text(
                          c.linked
                              ? '另有 ${pending.length} 個眼罩時段排隊中，保持連線即可依序補上。'
                              : '手機已儲存全部鬧鐘，請連線確認眼罩排程。',
                          style: type(14, color: secondary),
                        ),
                      ),
                  ],
                ),
          alignment: Alignment.topCenter,
        ),
      ],
    );
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 570),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 82),
            child: Column(
              children: [
                header,
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(child: summaryPanel),
                      _AlarmList(
                        rows: rows,
                        builder: (a) => _HoldToDelete(
                          key: ValueKey(a.id),
                          enabled: b.status['ringing'] != a.id,
                          remove: () => b.change(a, remove: true),
                          builder: (offset) => _AlarmCard(
                            swipeOffset: offset,
                            b: b,
                            alarm: a,
                            edit: () => edit(a),
                            nextDay: next == a ? day : null,
                            queued:
                                a.on &&
                                a.mask &&
                                pending.contains(a.at ~/ 1000) &&
                                !b.maskReady(a),
                            connection: needsSync && maskRow == a
                                ? connect(wait)
                                : null,
                          ),
                        ),
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 14)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DemoSun extends StatefulWidget {
  const _DemoSun(this.book);
  final AlarmBook book;
  @override
  State<_DemoSun> createState() => _DemoSunState();
}

class _DemoSunState extends State<_DemoSun> {
  Control get c => widget.book.c;
  bool own = false, ringing = false;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    c.addListener(update);
  }
  void update() {
    if (!mounted) return;
    if (!c.linked || c.state.running) own = false;
    if (own && c.state.showMs == 35001) {
      own = false;
      ringing = true;
      unawaited(widget.book.preview(widget.book.track, widget.book.volume));
      timer = Timer(const Duration(seconds: 5), silence);
    }
    setState(() {});
  }
  void silence() {
    timer?.cancel();
    if (ringing) unawaited(widget.book.stop());
    ringing = false;
    if (mounted) setState(() {});
  }
  @override
  void dispose() {
    c.removeListener(update);
    timer?.cancel();
    if (ringing) unawaited(widget.book.stop());
    if (own && c.linked && c.state.showing) unawaited(c.showcase(false));
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final s = c.state;
    final active = s.showing;
    final ms = s.showMs ?? 0;
    final reason = !c.linked || c.demo ? '請先在眼罩頁連接實體眼罩'
        : s.showMs == null ? '請更新眼罩韌體'
        : !s.canLight ? '桌面展示：請將白紙靠近配戴感測器'
        : s.mode != Light.off || s.running ? '請先關閉燈光，避開正式喚醒' : '';
    return Sheet('實體日出展示', [
      Text('30 秒漸亮 → 5 秒恆亮 → 關燈並試播手機鈴聲', style: type(15)),
      space,
      if (c.linked && s.wakeBrightness != null)
        LightSlider(title: '日出亮度', icon: Icons.wb_sunny, value: s.wakeBrightness!,
          low: 7, high: 15, enabled: !c.busy && !s.running,
          commit: c.setWakeBrightness, preview: (_) {}, hue: peach),
      Text('亮度會同步到所有眼罩鬧鐘，不改起床時間。', style: type(14, color: secondary)),
      space,
      LinearProgressIndicator(value: active ? ms / 35000 : ringing ? 1 : 0),
      space,
      Text(ringing ? '播放鈴聲中' : active ? '${ms < 30000 ? "日出漸亮" : "恆亮"} · 剩 ${35-ms~/1000} 秒'
          : reason.isEmpty ? '請保持此頁開啟 · ${widget.book.title(widget.book.track)}' : reason, style: type(15)),
      space,
      FilledButton(onPressed: ringing ? silence : c.busy || (!active && reason.isNotEmpty) ? null : () async {
        if (active) {
          own = false;
          await c.showcase(false);
        } else {
          await widget.book.stop();
          if (!mounted) return;
          final ok = await c.showcase(true);
          if (!mounted && ok) { await c.showcase(false); return; }
          own = ok;
        }
      }, child: Text(ringing ? '停止鈴聲' : active ? '停止展示' : '開始展示')),
    ]);
  }
}

class _AlarmCard extends StatelessWidget {
  const _AlarmCard({
    required this.b,
    required this.alarm,
    required this.edit,
    required this.nextDay,
    required this.connection,
    required this.queued,
    required this.swipeOffset,
  });
  final AlarmBook b;
  final Alarm alarm;
  final VoidCallback edit;
  final String? nextDay;
  final Widget? connection;
  final bool queued;
  final double swipeOffset;

  @override
  Widget build(BuildContext context) {
    final a = alarm;
    final snooze = a.snoozeAt > 0;
    final focused = nextDay != null;
    final repeat = a.repeat;
    final time = b.format(a.time);
    final channels = [
      if (a.music) '音樂',
      if (a.mask) queued ? '眼罩待排入' : '眼罩',
    ].join('＋');
    final enabled = a.on || snooze;
    final duration = motion(context);
    final reveal = (swipeOffset / _deleteReveal).clamp(0.0, 1.0);
    return AnimatedContainer(
      duration: duration,
      curve: easing,
      decoration: BoxDecoration(
        borderRadius: _alarmRadius,
        color: focused
            ? const Color(0xff333044)
            : enabled
            ? panel
            : const Color(0xff22222c),
      ),
      child: Material(
        color: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        borderRadius: _alarmRadius,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: edit,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 15, 13, 15),
                child: Row(
                  children: [
                    Expanded(
                      child: AnimatedOpacity(
                        duration: duration,
                        opacity: enabled ? 1 : .55,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: MotionSwap(
                                    time,
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        time,
                                        style: number(
                                          39,
                                          weight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                if (!snooze)
                                  MotionSwap(
                                    nextDay,
                                    nextDay == null
                                        ? const SizedBox.shrink()
                                        : Padding(
                                            padding: const EdgeInsets.only(
                                              left: 10,
                                            ),
                                            child: Text(
                                              nextDay!,
                                              style: type(14, color: accent),
                                            ),
                                          ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(repeat, style: type(14, color: secondary)),
                                Text(
                                  '  ·  $channels',
                                  style: type(14, color: secondary),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Transform.translate(
                      offset: Offset(-swipeOffset, 0),
                      child: Opacity(
                        opacity: 1 - reveal,
                        child: Semantics(
                          label: '啟用 $time',
                          child: Switch(
                            value: a.on,
                            onChanged: (v) async {
                              HapticFeedback.selectionClick();
                              final ok = await b.change(
                                Alarm.from(a.json)..on = v,
                              );
                              if (!ok && context.mounted) edit();
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            MotionSwap(
              (snooze, connection != null),
              !snooze && connection == null
                  ? const SizedBox.shrink()
                  : Transform.translate(
                      offset: Offset(-swipeOffset / 2, 0),
                      child: Column(
                        children: [
                          Divider(
                            height: 1,
                            indent: 18 + swipeOffset / 2,
                            endIndent: 18 + swipeOffset / 2,
                            color: Color(0x22ffffff),
                          ),
                          if (snooze)
                            TextButton.icon(
                              icon: const Icon(Icons.snooze_rounded, size: 18),
                              label: Text(
                                '貪睡至 ${b.format(DateTime.fromMillisecondsSinceEpoch(a.snoozeAt))} · 取消貪睡',
                              ),
                              onPressed: () => b.change(Alarm.from(a.json)),
                            ),
                          ?connection,
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
