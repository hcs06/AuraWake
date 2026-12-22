part of 'clock_ui.dart';

class _Settings extends StatefulWidget {
  const _Settings(this.b);
  final AlarmBook b;
  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  AlarmBook get b => widget.b;
  int? drag;
  Future<void> action(String id, String op) async {
    final name = b.title(id);
    if (op == 'default') {
      await b.call('settings', {'track': id});
      return;
    }
    if (op == 'delete') {
      final count = b.alarms.where((a) => a.track == id).length;
      final used = count > 0 || b.track == id;
      if (await _confirm(
        context,
        '刪除 $name？',
        used ? '有 $count 組鬧鐘使用此音樂。刪除後，引用它的鬧鐘和預設鈴聲會改用系統鬧鐘。' : '只會刪除 App 內的副本。',
      )) {
        await b.call('delete', {'id': id});
      }
      return;
    }
    final extension = name.toLowerCase().endsWith('.mp4') ? '.mp4' : '.mp3';
    final suffix = RegExp(r'\.mp[34]$', caseSensitive: false);
    var text = name.replaceFirst(suffix, '');
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重新命名'),
        content: TextFormField(
          initialValue: text,
          autofocus: true,
          maxLength: 60,
          decoration: InputDecoration(suffixText: extension),
          onChanged: (v) => text = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () {
              if (text.trim().isNotEmpty) Navigator.pop(ctx, text.trim());
            },
            child: const Text('儲存'),
          ),
        ],
      ),
    );
    if (value != null) {
      await b.call('rename', {
        'id': id,
        'name': '${value.replaceFirst(suffix, "")}$extension',
      });
    }
  }

  Widget permission(IconData icon, String name, String key) => ListTile(
    leading: Icon(icon, color: accent),
    title: Text(name, style: type(16)),
    trailing: Text(
      b.status[key] == true ? '已允許' : '尚未允許',
      style: type(14, color: b.status[key] == true ? _mint : secondary),
    ),
    onTap: () => b.call('authorize', {'id': key}),
  );

  Future<void> detail(
    String title,
    List<Widget> Function(StateSetter) content,
  ) async {
    await showPanel<void>(
      context,
      ListenableBuilder(
        listenable: Listenable.merge([b, b.c]),
        builder: (_, _) => StatefulBuilder(
          builder: (ctx, update) => resizeWithMotion(
            ctx,
            alignment: Alignment.topCenter,
            child: Sheet(title, content(update)),
          ),
        ),
      ),
    );
    drag = null;
    await b.stop();
  }

  Widget row(
    IconData icon,
    String name,
    VoidCallback action, {
    String? value,
  }) => PressFeedback(
    scale: .982,
    child: ListTile(
      minTileHeight: 66,
      leading: Icon(icon, color: secondary, size: 23),
      title: Text(name, style: type(17)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (value != null)
            MotionSwap(value, Text(value, style: type(14, color: secondary))),
          const SizedBox(width: 6),
          const Icon(Icons.chevron_right_rounded, color: secondary, size: 19),
        ],
      ),
      onTap: action,
    ),
  );
  List<Widget> planPanel() {
    final c = b.c;
    final s = c.state;
    if (!c.linked || !s.enhanced)
      return [Text(c.linked ? '請先更新眼罩韌體。' : '請連接眼罩，讀取實際設定。', style: type(16))];
    final x = s.sleep;
    final enabled = !c.busy && s.mode != Light.wake;
    void change({int? minutes, int? lock, int? timer, int? soft}) {
      c.sleepPlan(
        minutes ?? s.duration,
        lock ?? x[0],
        timer ?? x[1],
        soft ?? x[2],
      );
    }

    Widget choices(
      String title,
      int current,
      List<int> values,
      ValueChanged<int> set,
    ) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: type(17, weight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final v in values)
              ChoiceChip(
                label: Text(v == 0 ? '不計時' : '$v 分'),
                selected: v == current,
                onSelected: enabled && v != current ? (_) => set(v) : null,
              ),
          ],
        ),
        const SizedBox(height: 12),
      ],
    );
    return [
      if (s.mode == Light.wake)
        Text('喚醒中，結束後可修改。', style: type(15, color: warm)),
      choices('日出漸亮 · 所有眼罩鬧鐘', s.duration, const [
        10,
        15,
        20,
      ], (v) => change(minutes: v)),
      Text(
        '光球每圈 ${s.lap} 秒 · 共 ${s.duration * 60 ~/ s.lap} 圈\n提前 ${s.lead.inMinutes} 分鐘開始，起床前 5 分鐘恆亮。起床後最多再亮 10 分鐘。',
        style: type(14, color: secondary),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text('柔和日出', style: type(16)),
        subtitle: Text('前段亮度增加得更慢', style: type(14, color: secondary)),
        value: x[2] == 1,
        onChanged: enabled ? (v) => change(soft: v ? 1 : 0) : null,
      ),
      const Divider(),
      choices('舒適光與心情光 · 自動熄燈', x[1], [
        0,
        5,
        10,
        15,
        30,
      ], (v) => change(timer: v)),
      Text(
        x[4] > 0
            ? '還有 ${x[4] ~/ 60} 分 ${x[4] % 60} 秒。最後一分鐘漸暗。'
            : '每次開燈開始計時，最後一分鐘漸暗。切換睡前燈光不重計，修改時長會重計。',
        style: type(14, color: secondary),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(x[3] == 1 ? '睡眠鎖 · 已鎖定' : '睡眠鎖', style: type(16)),
        subtitle: Text(
          '關燈後忽略滑動與點擊。長按 3 秒解鎖，放開後再操作。日出時自動解鎖。',
          style: type(14, color: secondary),
        ),
        value: x[0] == 1,
        onChanged: enabled ? (v) => change(lock: v ? 1 : 0) : null,
      ),
    ];
  }

  int trial = 0;
  int? rating;
  bool savingRating = false;
  List<Widget> studyPanel(StateSetter update) {
    const methods = ['只有鈴聲', '只有日出', '日出＋鈴聲'];
    final rows = [
      for (final r in b.settings['trials'] ?? []) List<int>.from(r),
    ];
    final today = b.c.now();
    final day = today.year * 10000 + today.month * 100 + today.day;
    final done = rows.where((r) => r[0] == day).firstOrNull;
    String stats(int method) {
      final scores = rows.where((r) => r[1] == method).map((r) => r[2]);
      if (scores.isEmpty) return '尚無紀錄';
      final avg = scores.reduce((a, b) => a + b) / scores.length;
      return '${avg.toStringAsFixed(1)} / 5 · ${scores.length} 次';
    }

    return [
      Text('今天實際使用哪一種喚醒方式？', style: type(17)),
      Wrap(
        spacing: 6,
        children: [
          for (int i = 0; i < methods.length; i++)
            ChoiceChip(
              label: Text(methods[i]),
              selected: trial == i,
              onSelected: (_) => update(() => trial = i),
            ),
        ],
      ),
      const SizedBox(height: 16),
      Text('起床體驗 · 1 很不滿意，5 很滿意', style: type(16)),
      Wrap(
        spacing: 6,
        children: [
          for (int n = 1; n <= 5; n++)
            ChoiceChip(
              label: Text('$n'),
              showCheckmark: false,
              selected: rating == n,
              onSelected: (_) => update(() => rating = n),
            ),
        ],
      ),
      FilledButton(
        onPressed: rating == null || savingRating
            ? null
            : () async {
                update(() => savingRating = true);
                final ok = await b.call('settings', {
                  'trials': [
                    [day, trial, rating!],
                    ...rows.where((r) => r[0] != day).take(89),
                  ],
                });
                savingRating = false;
                if (mounted && ok) b.c.message?.call('已儲存今日回饋');
              },
        child: Text(done == null ? '儲存今日回饋' : '更新今日回饋'),
      ),
      if (done != null)
        Text(
          '今天：${methods[done[1]]} · ${done[2]} 分',
          style: type(15, color: accent),
        ),
      const Divider(height: 32),
      Text('個人比較', style: type(19, weight: FontWeight.w600)),
      for (int i = 0; i < methods.length; i++)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(methods[i], style: type(16)),
          subtitle: Text(stats(i), style: type(14, color: secondary)),
        ),
      Text(
        '本機保留最近 90 筆，每天一筆。評分由你自行填寫，不代表實際清醒時間或醫療效果。',
        style: type(14, color: secondary),
      ),
    ];
  }

  List<Widget> eventPanel() {
    final rows = b.history;
    const labels = ['未知', '偵測到取下', '手動結束', '錯過排程', '自動結束'];
    final removed = rows.where((r) => r[1] == 1).toList();
    String stamp(int time) {
      final t = DateTime.fromMillisecondsSinceEpoch(time * 1000);
      return '${t.month}/${t.day} ${b.format(t)}';
    }

    return [
      Text('最近 ${rows.length} 筆 · 偵測到取下 ${removed.length} 次', style: type(18)),
      if (removed.isNotEmpty)
        Text(
          '平均取下時間相對鬧鐘：${(removed.fold<int>(0, (n, r) => n + r[0] - r[2]) / 60 / removed.length).toStringAsFixed(1)} 分鐘（負數為提前）',
          style: type(14),
        ),
      Text(
        '只記錄眼罩事件，不代表已清醒。手機保留最近 30 筆，離線期間只補回最後一筆。',
        style: type(14, color: secondary),
      ),
      for (final r in rows)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            r[1] < labels.length ? labels[r[1]] : '其他',
            style: type(16),
          ),
          subtitle: Text(
            '${stamp(r[0])} · 原定 ${stamp(r[2])}',
            style: type(14, color: secondary),
          ),
        ),
    ];
  }

  Widget toggle(IconData icon, String label, String key) => SwitchListTile(
    secondary: Icon(icon, color: secondary),
    title: Text(label, style: type(16)),
    value: b.settings[key] != false,
    onChanged: (v) => b.call('settings', {key: v}),
  );
  @override
  Widget build(BuildContext context) {
    final c = b.c;
    return _page([
      Text('設定', style: type(28, weight: FontWeight.w600)),
      const SizedBox(height: 28),
      Surface(
        child: Column(
          children: [
            row(
              Icons.tune_rounded,
              '基本設定',
              () => detail(
                '基本設定',
                (update) => [
                  _Group([
                    toggle(Icons.wb_sunny_outlined, '新增鬧鐘預選眼罩', 'defaultMask'),
                    SwitchListTile(
                      title: Text('未回應時加強提醒', style: type(16)),
                      subtitle: Text(
                        '音樂鬧鐘響 3 分鐘後漸強至設定音量，5 分鐘改用系統鈴聲，10 分鐘停止。停止或貪睡會取消加強。',
                        style: type(14, color: secondary),
                      ),
                      value: b.settings['backup'] == true,
                      onChanged: (v) => b.call('settings', {'backup': v}),
                    ),
                    ActionRow(
                      Icons.music_note_rounded,
                      '預設鈴聲',
                      detail: b.title(b.track),
                      trailing: _play(b, b.track, drag ?? b.volume),
                      onTap: () async {
                        final track = await _choose(context, b, b.track);
                        if (track != null) {
                          await b.call('settings', {'track': track});
                        }
                      },
                    ),
                    _level(
                      drag ?? b.volume,
                      (v) => update(() => drag = v),
                      end: (v) async {
                        drag = null;
                        await b.call('settings', {'volume': v});
                      },
                    ),
                    Builder(
                      builder: (source) =>
                          row(Icons.snooze_rounded, '貪睡時間', () async {
                            final minutes = await _minutes(source, b.snooze);
                            if (minutes != null) {
                              await b.call('settings', {'snooze': minutes});
                            }
                          }, value: '${b.snooze} 分鐘'),
                    ),
                    toggle(Icons.graphic_eq_rounded, '音量漸強', 'fade'),
                    toggle(Icons.vibration_rounded, '震動提醒', 'vibrate'),
                    toggle(Icons.schedule_rounded, '24 小時制', 'clock24'),
                  ]),
                ],
              ),
            ),
            row(
              Icons.library_music_outlined,
              '我的音樂',
              () => detail(
                '我的音樂',
                (_) => [
                  if (b.tracks.isNotEmpty)
                    _Group([
                      for (final id in b.tracks.keys)
                        Builder(
                          builder: (context) {
                            final seconds = (b.tracks[id]['ms'] as int) ~/ 1000;
                            return ListTile(
                              leading: _play(b, id, b.volume),
                              title: Text(
                                b.title(id),
                                style: type(16),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                '${seconds > 0 ? "${two(seconds ~/ 60)}:${two(seconds % 60)}" : "時長未知"}${id == b.track ? "  ·  預設鈴聲" : ""}',
                                style: type(14, color: secondary),
                              ),
                              trailing: PopupMenuButton<String>(
                                tooltip: '管理音樂',
                                onSelected: (op) => action(id, op),
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'default',
                                    child: Text('設為預設鈴聲'),
                                  ),
                                  PopupMenuItem(
                                    value: 'rename',
                                    child: Text('重新命名'),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text('刪除'),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                    ]),

                  space,
                  MainButton(
                    b.importing ? '匯入中…' : '匯入 MP3 / MP4',
                    b.importing ? null : b.importMusic,
                    icon: Icons.add_rounded,
                  ),
                  if (b.importNote != null)
                    Text(b.importNote!, style: type(15, color: accent)),
                ],
              ),
              value: b.tracks.isEmpty ? 'MP3 / MP4' : '${b.tracks.length} 首',
            ),
          ],
        ),
      ),
      space,
      Surface(
        child: Column(
          children: [
            row(
              Icons.wb_twilight,
              '日出與睡眠',
              () => detail('日出與睡眠', (_) => planPanel()),
            ),
            row(
              Icons.history,
              '喚醒紀錄',
              () => detail('喚醒紀錄', (_) => eventPanel()),
            ),
            row(Icons.rate_review_outlined, '起床回饋與比較', () {
              trial = 0;
              rating = null;
              detail('起床回饋與比較', studyPanel);
            }),
            row(
              Icons.bedtime_outlined,
              '眼罩設定',
              () => showPanel<void>(context, SettingsSheet(c)),
            ),
            row(
              Icons.lock_outline_rounded,
              '權限',
              () => detail(
                '權限',
                (_) => [
                  _Group([
                    permission(
                      Icons.notifications_outlined,
                      '通知',
                      'notifications',
                    ),
                    permission(Icons.alarm_rounded, '精準鬧鐘', 'exact'),
                    permission(Icons.bluetooth_rounded, '藍牙', 'bluetooth'),
                  ]),
                ],
              ),
            ),
            row(
              Icons.info_outline_rounded,
              '關於 AuraWake',
              () => showAboutDialog(
                context: context,
                applicationName: 'AuraWake',
                applicationVersion: '0.4.12',
                applicationIcon: const SunriseMark(width: 36),
              ),
            ),
          ],
        ),
      ),
    ]);
  }
}
