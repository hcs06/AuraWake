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
    var text = name.replaceFirst(RegExp(r'\.mp3$', caseSensitive: false), '');
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重新命名'),
        content: TextFormField(
          initialValue: text,
          autofocus: true,
          maxLength: 60,
          decoration: const InputDecoration(suffixText: '.mp3'),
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
        'name':
            '${value.replaceFirst(RegExp(r"\.mp3$", caseSensitive: false), "")}.mp3',
      });
    }
  }

  Widget toggle(IconData icon, String label, Color color, String key) =>
      _ToggleTile(
        icon,
        label,
        color,
        b.settings[key] != false,
        (v) => b.call('settings', {key: v}),
      );
  Widget permission(IconData icon, String name, String key) => ListTile(
    leading: Icon(icon, color: accent),
    title: Text(name, style: type(16)),
    trailing: Text(
      b.status[key] == true ? '已允許' : '尚未允許',
      style: type(14, color: b.status[key] == true ? _mint : secondary),
    ),
    onTap: () => b.call('authorize', {'id': key}),
  );
  @override
  Widget build(BuildContext context) {
    final c = b.c;
    return _page([
      Text('設定', style: type(32, weight: FontWeight.w600)),
      _section('基本設定'),
      Material(
        color: accent,
        borderRadius: BorderRadius.circular(32),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 12, 4),
              child: Row(
                children: [
                  _play(b, b.track, drag ?? b.volume, hero: true),
                  const SizedBox(width: 12),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () async {
                        final id = await _choose(context, b, b.track);
                        if (id != null) await b.call('settings', {'track': id});
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '預設鈴聲',
                                    style: type(
                                      14,
                                      color: const Color(0xff494063),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    b.title(b.track),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: type(
                                      21,
                                      color: nightInk,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              color: nightInk,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Semantics(
              label: '預設音量',
              child: _level(
                drag ?? b.volume,
                (v) => setState(() => drag = v),
                light: true,
                end: (v) async {
                  await b.call('settings', {'volume': v});
                  if (mounted) setState(() => drag = null);
                },
              ),
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: toggle(Icons.graphic_eq_rounded, '音量漸強', peach, 'fade'),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: toggle(Icons.vibration_rounded, '震動提醒', _mint, 'vibrate'),
          ),
        ],
      ),
      const SizedBox(height: 8),
      _Group([
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 19),
          leading: const Icon(Icons.snooze_rounded, color: accent),
          title: Text('預設貪睡時間', style: type(16)),
          trailing: Text('${b.snooze} 分鐘  ›', style: type(15, color: accent)),
          onTap: () async {
            final v = await _minutes(context, b.snooze);
            if (v != null) await b.call('settings', {'snooze': v});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.schedule_rounded, color: accent),
          title: Text('24 小時制', style: type(16)),
          value: b.settings['clock24'] != false,
          onChanged: (v) => b.call('settings', {'clock24': v}),
        ),
      ]),
      _section(
        '我的音樂',
        FilledButton.tonalIcon(
          onPressed: b.importing ? null : b.importMusic,
          icon: const Icon(Icons.add_rounded),
          label: Text(b.importing ? '匯入中…' : '匯入 MP3'),
        ),
      ),
      _Group([
        if (b.tracks.isEmpty)
          ActionRow(
            Icons.library_music_outlined,
            '還沒有音樂',
            detail: '匯入 MP3 後，每組鬧鐘都能選用',
            onTap: b.importing ? null : b.importMusic,
          ),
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
                  '${two(seconds ~/ 60)}:${two(seconds % 60)}${id == b.track ? "  ·  預設鈴聲" : ""}',
                  style: type(14, color: secondary),
                ),
                trailing: PopupMenuButton<String>(
                  tooltip: '管理音樂',
                  onSelected: (op) => action(id, op),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'default', child: Text('設為預設鈴聲')),
                    PopupMenuItem(value: 'rename', child: Text('重新命名')),
                    PopupMenuItem(value: 'delete', child: Text('刪除')),
                  ],
                ),
              );
            },
          ),
      ]),
      _section('系統'),
      _Group([
        permission(Icons.notifications_outlined, '通知權限', 'notifications'),
        permission(Icons.alarm_rounded, '精準鬧鐘', 'exact'),
        permission(Icons.bluetooth_rounded, '藍牙權限', 'bluetooth'),
        ActionRow(
          Icons.bedtime_outlined,
          '眼罩與展示模式',
          detail: c.demo ? '展示模式 · 手機鬧鐘仍會響鈴' : '實體眼罩',
          onTap: () => showPanel<void>(context, SettingsSheet(c)),
        ),
        ActionRow(
          Icons.info_outline_rounded,
          '關於 AuraWake',
          detail: '版本 0.3.1',
          onTap: () => showAboutDialog(
            context: context,
            applicationName: 'AuraWake',
            applicationVersion: '0.3.1',
            applicationIcon: const SunriseMark(width: 36),
          ),
        ),
      ]),
    ]);
  }
}
