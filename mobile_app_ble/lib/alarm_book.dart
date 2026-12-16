import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';

import 'controller.dart';
import 'protocol.dart';

typedef Json = Map<String, dynamic>;
const weekdays = '一二三四五六日';

class Alarm {
  Alarm(
    this.id, {
    this.hour = 7,
    this.minute = 0,
    this.days = 0,
    this.music = true,
    this.mask = false,
    this.on = true,
    this.track = '',
    this.volume = 70,
    this.snooze = 5,
    this.at = 0,
    this.snoozeAt = 0,
    this.legacy = false,
  });
  final String id;
  int hour, minute, days, volume, snooze, at, snoozeAt;
  bool music, mask, on, legacy;
  String track;
  factory Alarm.from(Json j) => Alarm(
    j['id'],
    hour: j['hour'],
    minute: j['minute'],
    days: j['days'] ?? 0,
    music: j['music'],
    mask: j['mask'],
    on: j['on'],
    track: j['track'] ?? '',
    volume: j['volume'],
    snooze: j['snooze'] ?? 5,
    at: j['at'] ?? 0,
    snoozeAt: j['snoozeAt'] ?? 0,
    legacy: j.containsKey('oldUri'),
  );
  Json get json => {
    'id': id,
    'hour': hour,
    'minute': minute,
    'days': days,
    'music': music,
    'mask': mask,
    'on': on,
    'track': track,
    'volume': volume,
    'snooze': snooze,
  };
  String get repeat => switch (days) {
    0 => '單次',
    127 => '每天',
    31 => '週一至週五',
    96 => '週末',
    _ =>
      '週${[for (int i = 0; i < 7; i++)
        if (days & (1 << i) != 0) weekdays[i]].join('、')}',
  };
  DateTime get time => DateTime(2000, 1, 1, hour, minute);
  int get upcoming =>
      snoozeAt > 0 && (at == 0 || snoozeAt < at) ? snoozeAt : at;
  DateTime get target => DateTime.fromMillisecondsSinceEpoch(upcoming);
}

class AlarmBook extends ChangeNotifier with WidgetsBindingObserver {
  AlarmBook(this.c);
  final Control c;
  static const channel = MethodChannel('aurawake/clock');
  Json settings = {}, tracks = {}, status = {};
  List<Alarm> alarms = [];
  String? playing;
  bool loaded = false,
      syncing = false,
      _disposed = false,
      _connected = false,
      importing = false;
  Timer? timer;
  int get volume => settings['volume'] ?? 70;
  int get snooze => settings['snooze'] ?? 5;
  String get track => settings['track'] ?? '';
  String title(String id) => tracks[id]?['name'] ?? '系統鬧鐘';
  Alarm create() => Alarm(
    c.now().microsecondsSinceEpoch.toString(),
    volume: volume,
    snooze: snooze,
    track: track,
  );
  String format(DateTime t) {
    if (settings['clock24'] != false) return hhmm(t);
    return '${t.hour < 12 ? '上午' : '下午'} ${t.hour % 12 == 0 ? 12 : t.hour % 12}:${two(t.minute)}';
  }

  Alarm? get next => alarms.where((a) => a.upcoming > 0).firstOrNull;
  bool get phoneReady =>
      status['notifications'] == true && status['exact'] == true;
  bool maskReady(Alarm a) =>
      a.on &&
      a.mask &&
      a.at > 0 &&
      (c.linked ? c.state.alarm == a.at ~/ 1000 : owns && last == a.at ~/ 1000);
  Alarm? get nextReady => alarms
      .where((a) => a.upcoming > 0 && ((a.music && phoneReady) || maskReady(a)))
      .firstOrNull;
  int get desired {
    final times =
        alarms
            .where(
              (a) => a.on && a.mask && a.at > c.now().millisecondsSinceEpoch,
            )
            .map((a) => a.at ~/ 1000)
            .toList()
          ..sort();
    return times.firstOrNull ?? 0;
  }

  int get last => settings['lastMask'] ?? 0;
  bool get owns => last != 0 && settings['device'] == c.lastId;
  String? get syncStatus {
    if (desired == 0) {
      if (last > epoch(c.now()) &&
          (!c.linked || (owns && c.state.alarm == last))) {
        return '眼罩仍可能亮起，請連線取消舊排程';
      }
      return null;
    }
    if (!c.linked) {
      if (owns && last == desired) return '曾同步至眼罩，點此重新確認';
      if (last > epoch(c.now())) return '舊時間可能仍生效，點此同步眼罩';
      return '眼罩待同步，點此連接';
    }
    if (c.state.alarm == desired) {
      return '眼罩已同步 · ${format(DateTime.fromMillisecondsSinceEpoch(desired * 1000))}';
    }
    return syncing ? '正在同步眼罩…' : '眼罩尚未同步，點此重試';
  }

  void start() {
    WidgetsBinding.instance.addObserver(this);
    channel.setMethodCallHandler((call) async {
      if (call.method == 'ringChanged') {
        await stop();
        await refresh();
        return;
      }
      if (call.method == 'error') c.message?.call(call.arguments as String);
      playing = null;
      _emit();
    });
    c.addListener(_connection);
    unawaited(refresh());
    timer = Timer.periodic(const Duration(seconds: 10), (_) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state != null && state != AppLifecycleState.resumed) return;
      if (next != null && !next!.target.isAfter(c.now())) {
        unawaited(refresh());
      } else {
        _emit();
      }
    });
  }

  bool _running = false;
  void _connection() {
    final ended = _running && !c.state.running;
    _running = c.state.running;
    if (ended && c.linked) scheduleMicrotask(sync);
    if (_connected != c.linked) {
      _connected = c.linked;
      if (c.linked) scheduleMicrotask(sync);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(refresh());
  }

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  Future<bool> call(String op, [Json args = const {}]) async {
    try {
      final result = await channel.invokeMethod<String>(op, jsonEncode(args));
      if (_disposed || result == null) return false;
      status = jsonDecode(result);
      settings = status['settings'];
      tracks = status['tracks'];
      alarms =
          (status['alarms'] as Json).values.map((v) => Alarm.from(v)).toList()
            ..sort((a, b) {
              if ((a.upcoming > 0) != (b.upcoming > 0)) {
                return a.upcoming > 0 ? -1 : 1;
              }
              return a.upcoming.compareTo(b.upcoming);
            });
      loaded = true;
      _emit();
      return true;
    } on PlatformException catch (e) {
      c.message?.call(e.message ?? '無法儲存，請再試一次');
    } on MissingPluginException {
      if (op != 'read') c.message?.call('此裝置不支援鬧鐘');
    }
    return false;
  }

  Future<void> refresh() async {
    if (await call('read')) await sync();
  }

  Future<void> sync() async {
    if (!loaded || _disposed || !c.linked || syncing || c.busy) return;
    syncing = true;
    _emit();
    final target = desired;
    final device = c.lastId;
    try {
      if (target == 0) {
        if (!owns) return;
        if (c.state.running && last <= epoch(c.now())) return;
        if (c.state.alarm == last && !await c.cancel()) return;
        await call('settings', {'lastMask': 0});
      } else if (target != c.state.alarm) {
        if (c.state.running && last <= epoch(c.now())) return;
        if (await c.scheduleAt(
          DateTime.fromMillisecondsSinceEpoch(target * 1000),
        )) {
          await call('settings', {'lastMask': target, 'device': device});
        }
      } else if (!owns || last != target) {
        await call('settings', {'lastMask': target, 'device': device});
      }
    } finally {
      syncing = false;
      _emit();
      if (target != desired && !_disposed) scheduleMicrotask(sync);
    }
  }

  Future<bool> change(Alarm alarm, {bool remove = false}) async {
    if (!remove && alarm.on && alarm.music) {
      for (final key in ['notifications', 'exact']) {
        if (status[key] != true) {
          await call('authorize', {'id': key});
          return false;
        }
      }
    }
    final ok = await call(remove ? 'remove' : 'update', alarm.json);
    if (ok) unawaited(sync());
    return ok;
  }

  Future<void> importMusic() async {
    if (importing) return;
    importing = true;
    _emit();
    await call('import');
    importing = false;
    _emit();
  }

  Future<void> preview(String id, int level) async {
    if (playing != null) {
      final same = playing == id;
      await stop();
      if (same) return;
    }
    if (await call('preview', {'id': id, 'volume': level})) {
      playing = id;
      _emit();
    }
  }

  // A drag changes only the active preview, never the stored alarm.
  Future<void> setPreviewVolume(int level) async {
    if (playing == null) return;
    try {
      await channel.invokeMethod<void>('previewVolume', level);
    } on PlatformException {
      await stop();
    }
  }

  Future<void> stop() async {
    if (playing != null) {
      playing = null;
      await call('stop');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    c.removeListener(_connection);
    WidgetsBinding.instance.removeObserver(this);
    channel.setMethodCallHandler(null);
    timer?.cancel();
    super.dispose();
  }
}
