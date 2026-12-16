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
        listenable: b,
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
                                '${two(seconds ~/ 60)}:${two(seconds % 60)}${id == b.track ? "  ·  預設鈴聲" : ""}',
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
                    b.importing ? '匯入中…' : '匯入 MP3',
                    b.importing ? null : b.importMusic,
                    icon: Icons.add_rounded,
                  ),
                ],
              ),
              value: b.tracks.isEmpty ? 'MP3' : '${b.tracks.length} 首',
            ),
          ],
        ),
      ),
      space,
      Surface(
        child: Column(
          children: [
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
                applicationVersion: '0.3.7',
                applicationIcon: const SunriseMark(width: 36),
              ),
            ),
          ],
        ),
      ),
    ]);
  }
}
