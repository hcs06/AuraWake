part of 'clock_ui.dart';

Future<int?> _minutes(BuildContext context, int selected) => showPanel<int>(
  context,
  Builder(
    builder: (ctx) => Sheet('貪睡時間', [
      for (final n in [3, 5, 10, 15, 20, 30])
        ListTile(
          title: Text('$n 分鐘'),
          trailing: n == selected
              ? const Icon(Icons.check_rounded, color: accent)
              : null,
          onTap: () => Navigator.pop(ctx, n),
        ),
    ]),
  ),
);

Future<String?> _choose(
  BuildContext context,
  AlarmBook b,
  String value, {
  int? volume,
}) async {
  await b.stop();
  if (!context.mounted) return null;
  final result = await showPanel<String>(
    context,
    ListenableBuilder(
      listenable: b,
      builder: (ctx, _) => Sheet('選擇鈴聲', [
        Surface(
          child: Column(
            children: [
              for (final id in ['', ...b.tracks.keys])
                ActionRow(
                  id == value
                      ? Icons.check_circle_rounded
                      : Icons.music_note_rounded,
                  b.title(id),
                  onTap: () => Navigator.pop(ctx, id),
                  trailing: _play(b, id, volume ?? b.volume),
                ),
            ],
          ),
        ),
        space,
        MainButton(
          b.importing ? '正在匯入…' : '匯入 MP3',
          b.importing ? null : b.importMusic,
          icon: Icons.add_rounded,
        ),
      ]),
    ),
  );
  await b.stop();
  return result;
}

Future<bool> _confirm(
  BuildContext context,
  String title,
  String detail,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(detail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('刪除', style: TextStyle(color: Color(0xffff9185))),
          ),
        ],
      ),
    ) ??
    false;

class _Editor extends StatefulWidget {
  const _Editor(this.b, this.original);
  final AlarmBook b;
  final Alarm? original;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final b = widget.b;
  late final a = widget.original == null
      ? b.create()
      : (Alarm.from(widget.original!.json)..on = true);
  bool saving = false;
  String? error;
  @override
  void dispose() {
    b.stop();
    super.dispose();
  }

  Future<void> save({bool remove = false}) async {
    if (saving) return;
    if (!remove && !a.music && !a.mask) {
      setState(() => error = '請至少開啟一種喚醒方式');
      return;
    }
    if (remove &&
        !await _confirm(
          context,
          '刪除這個鬧鐘？',
          '${b.format(a.time)} · ${a.repeat}',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      saving = true;
      error = null;
    });
    await b.stop();
    final needsPermission =
        !remove &&
        a.music &&
        (b.status['notifications'] != true || b.status['exact'] != true);
    final ok = await b.change(a, remove: remove);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
      if (!remove && a.mask && !b.c.linked) {
        b.c.message?.call(a.music ? '已儲存手機鬧鐘，請連接眼罩同步' : '尚未連接眼罩，完成同步前不會喚醒');
      }
    } else {
      setState(() {
        saving = false;
        error = needsPermission ? null : '無法儲存，請稍後重試';
      });
    }
  }

  Future<void> _chooseTrack() async {
    final id = await _choose(context, b, a.track, volume: a.volume);
    if (id != null && mounted) {
      setState(() {
        a.track = id;
        error = null;
      });
    }
  }

  Widget _alarmTiles(BuildContext context) {
    final start = a.time.subtract(C3Contract.lead);
    final prefix = a.hour == 0 && a.minute < 20 ? '前一天 ' : '';
    return LayoutBuilder(
      builder: (ctx, constraints) {
        final scale = MediaQuery.textScalerOf(ctx).scale(16) / 16;
        final stack = constraints.maxWidth < 274 || scale > 1.5;
        Widget pair(
          Widget first,
          Widget second, {
          int left = 1,
          int right = 1,
        }) {
          if (stack) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [first, const SizedBox(height: 10), second],
            );
          }
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: left, child: first),
                const SizedBox(width: 10),
                Expanded(flex: right, child: second),
              ],
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            pair(
              _ChannelTile(
                title: '音樂喚醒',
                actionLabel: '選擇鈴聲',
                detail: b
                    .title(a.track)
                    .replaceFirst(RegExp(r'\.mp3$', caseSensitive: false), ''),
                tooltip: b.title(a.track),
                icon: Icons.music_note_rounded,
                color: accent,
                active: a.music,
                open: _chooseTrack,
                change: (v) {
                  if (!v) b.stop();
                  setState(() {
                    a.music = v;
                    error = null;
                  });
                },
              ),
              _ChannelTile(
                title: '眼罩喚醒',
                actionLabel: '預覽日出',
                detail: a.mask ? '$prefix${b.format(start)} 漸亮' : '日出預覽',
                icon: Icons.wb_twilight_rounded,
                color: peach,
                active: a.mask,
                change: (v) => setState(() {
                  a.mask = v;
                  error = null;
                }),
                open: () {
                  b.stop();
                  showPanel<void>(context, SunrisePreview(a.time, b.format));
                },
              ),
            ),
            const SizedBox(height: 10),
            ExcludeSemantics(
              excluding: !a.music,
              child: IgnorePointer(
                ignoring: !a.music,
                child: AnimatedOpacity(
                  opacity: a.music ? 1 : .38,
                  duration: motion(context),
                  child: pair(
                    _VolumeTile(b, a, (v) {
                      setState(() => a.volume = v);
                      if (b.playing == a.track) b.setPreviewVolume(v);
                    }),
                    _SnoozeTile(a.snooze, () async {
                      final n = await _minutes(context, a.snooze);
                      if (n != null && mounted) setState(() => a.snooze = n);
                    }),
                    left: constraints.maxWidth >= 330 ? 3 : 1,
                    right: constraints.maxWidth >= 330 ? 2 : 1,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([b, b.c]),
    builder: (context, _) {
      final missing =
          a.music &&
          (b.status['notifications'] != true || b.status['exact'] != true);

      return SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.original == null ? '新增鬧鐘' : '編輯鬧鐘',
                            style: type(24, weight: FontWeight.w600),
                          ),
                        ),
                        CircleAction(
                          Icons.close_rounded,
                          '關閉',
                          () => Navigator.pop(context),
                        ),
                      ],
                    ),
                    TimeDial(
                      initial: a.time,
                      onChanged: (h, m) => setState(() {
                        a.hour = h;
                        a.minute = m;
                      }),
                    ),
                    if (b.settings['clock24'] == false)
                      Text(
                        b.format(a.time),
                        textAlign: TextAlign.center,
                        style: type(16, color: accent),
                      ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        for (int i = 0; i < 7; i++)
                          Expanded(
                            child: Builder(
                              builder: (ctx) {
                                bool selected(int n) =>
                                    n >= 0 && n < 7 && a.days & (1 << n) != 0;
                                final checked = selected(i);
                                return Semantics(
                                  selected: checked,
                                  label: '週${weekdays[i]}',
                                  button: true,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(28),
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      setState(() => a.days ^= 1 << i);
                                    },
                                    child: PressFeedback(
                                      scale: .9,
                                      child: SizedBox(
                                        height: 48,
                                        child: AnimatedContainer(
                                          margin: EdgeInsets.symmetric(
                                            horizontal: checked ? 1 : 2,
                                            vertical: 3,
                                          ),
                                          alignment: Alignment.center,
                                          curve: easing,
                                          duration: motion(context),
                                          decoration: BoxDecoration(
                                            color: checked ? accent : panel,
                                            borderRadius:
                                                BorderRadius.horizontal(
                                                  left: Radius.circular(
                                                    checked
                                                        ? selected(i - 1)
                                                              ? 6
                                                              : 14
                                                        : 28,
                                                  ),
                                                  right: Radius.circular(
                                                    checked
                                                        ? selected(i + 1)
                                                              ? 6
                                                              : 14
                                                        : 28,
                                                  ),
                                                ),
                                          ),
                                          child: Text(
                                            weekdays[i],
                                            style: type(
                                              16,
                                              color: checked ? base : ink,
                                              weight: checked
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                    space,
                    _alarmTiles(context),
                    MotionSwap(
                      (a.mask && !b.c.linked, a.music),
                      a.mask && !b.c.linked
                          ? Center(
                              child: TextButton.icon(
                                icon: const Icon(
                                  Icons.bluetooth_rounded,
                                  size: 18,
                                ),
                                onPressed: () =>
                                    devicesPanel(context, b.c, scan: true),
                                label: Text(a.music ? '連接眼罩以同步' : '請連接眼罩，才能喚醒'),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                    MotionSwap(
                      missing,
                      missing
                          ? _hint('手機響鈴需允許通知與精準鬧鐘。')
                          : const SizedBox.shrink(),
                    ),
                    if (widget.original?.legacy == true)
                      _hint('儲存後將改用上方選取的鈴聲。'),
                  ],
                ),
              ),
            ),
            MotionSwap(
              error,
              error != null
                  ? Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Text(error!, style: type(15, color: warm)),
                    )
                  : const SizedBox.shrink(),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
              child: Row(
                children: [
                  if (widget.original != null) ...[
                    CircleAction(
                      Icons.delete_outline_rounded,
                      '刪除鬧鐘',
                      saving ? null : () => save(remove: true),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: MainButton(
                      missing
                          ? '允許${b.status['notifications'] == true ? "精準鬧鐘" : "通知"}'
                          : !a.music && a.mask && !b.c.linked
                          ? '先儲存，稍後連線'
                          : widget.original?.on == false
                          ? '儲存並啟用'
                          : '儲存鬧鐘',
                      () => save(),
                      icon: missing
                          ? Icons.lock_open_rounded
                          : Icons.check_rounded,
                      pending: saving,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}
