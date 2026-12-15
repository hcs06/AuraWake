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

Future<String?> _choose(BuildContext context, AlarmBook b, String value) async {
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
                  trailing: _play(b, id, b.volume),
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
  const _Editor(this.b, this.original, {this.hour, this.minute});
  final int? hour, minute;
  final AlarmBook b;
  final Alarm? original;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final b = widget.b;
  late final a = widget.original == null
      ? (b.create()
          ..hour = widget.hour ?? 7
          ..minute = widget.minute ?? 0)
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

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([b, b.c]),
    builder: (context, _) {
      final missing =
          a.music &&
          (b.status['notifications'] != true || b.status['exact'] != true);
      final start = a.time.subtract(C3Contract.lead);
      final day = a.hour >= 5 && a.hour < 18;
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
                        _Sun(
                          day ? Icons.wb_sunny_rounded : Icons.nightlight_round,
                          color: day ? peach : accent,
                          round: !day,
                          size: 44,
                        ),
                        const SizedBox(width: 12),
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
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 10, 4, 9),
                      child: Row(
                        children: [
                          Text('重複', style: type(17, weight: FontWeight.w600)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              a.repeat,
                              textAlign: TextAlign.right,
                              style: type(14, color: secondary),
                            ),
                          ),
                        ],
                      ),
                    ),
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
                                          borderRadius: BorderRadius.horizontal(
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
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                    space,
                    _WakeOption(
                      icon: Icons.music_note_rounded,
                      label: '音樂喚醒',
                      active: a.music,
                      change: (v) {
                        if (!v) b.stop();
                        setState(() {
                          a.music = v;
                          error = null;
                        });
                      },
                      content: Column(
                        children: [
                          ListTile(
                            contentPadding: const EdgeInsets.fromLTRB(
                              20,
                              0,
                              14,
                              0,
                            ),
                            title: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    b.title(a.track),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: type(17, color: ink),
                                  ),
                                ),
                                const Icon(
                                  Icons.chevron_right_rounded,
                                  color: accent,
                                ),
                              ],
                            ),
                            trailing: _play(b, a.track, a.volume),
                            onTap: () async {
                              final id = await _choose(context, b, a.track);
                              if (id != null && mounted) {
                                setState(() => a.track = id);
                              }
                            },
                          ),
                          _level(a.volume, (v) => setState(() => a.volume = v)),
                          const SizedBox(height: 6),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (a.music) ...[
                      Material(
                        color: panel,
                        borderRadius: BorderRadius.circular(28),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          leading: const Icon(
                            Icons.snooze_rounded,
                            color: accent,
                          ),
                          title: Text('貪睡時間', style: type(16)),
                          trailing: Text(
                            '${a.snooze} 分鐘  ›',
                            style: type(15, color: accent),
                          ),
                          onTap: () async {
                            final n = await _minutes(context, a.snooze);
                            if (n != null && mounted) {
                              setState(() => a.snooze = n);
                            }
                          },
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                    _WakeOption(
                      icon: Icons.wb_twilight_rounded,
                      label: '眼罩喚醒',
                      sun: true,
                      active: a.mask,
                      detail: a.mask
                          ? '${a.hour == 0 && a.minute < 20 ? "前一天 " : ""}${b.format(start)} 開始漸亮'
                          : '提前 20 分鐘模擬日出',
                      content: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 14, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextButton.icon(
                                style: TextButton.styleFrom(
                                  foregroundColor: peach,
                                ),
                                onPressed: () => showPanel<void>(
                                  context,
                                  SunrisePreview(a.time, b.format),
                                ),
                                icon: const Icon(Icons.play_arrow_rounded),
                                label: const Text('日出預覽'),
                              ),
                            ),
                            Expanded(
                              child: b.c.linked
                                  ? Text(
                                      '眼罩已連線',
                                      style: type(14, color: _mint),
                                      textAlign: TextAlign.center,
                                    )
                                  : FilledButton.tonal(
                                      onPressed: () => devicesPanel(
                                        context,
                                        b.c,
                                        scan: true,
                                      ),
                                      child: const Text('連接眼罩'),
                                    ),
                            ),
                          ],
                        ),
                      ),
                      change: (v) => setState(() {
                        a.mask = v;
                        error = null;
                      }),
                    ),
                    if (a.mask)
                      _hint(
                        '眼罩只儲存下一次喚醒，每次請重新連線同步。${b.c.linked
                            ? ""
                            : a.music
                            ? "目前只有手機會響鈴。"
                            : "目前未連線，眼罩還不會喚醒。"}',
                      ),
                    if (missing) _hint('儲存前需允許通知和精準鬧鐘。完成授權後請返回儲存。'),
                    if (widget.original?.legacy == true)
                      _hint('儲存後將改用上方選取的鈴聲。'),
                  ],
                ),
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(error!, style: type(15, color: warm)),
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
