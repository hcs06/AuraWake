import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;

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
    mask: settings['defaultMask'] != false,
    volume: volume,
    snooze: snooze,
    track: track,
  );
  String format(DateTime t) {
    if (settings['clock24'] != false) return hhmm(t);
    return '${t.hour < 12 ? '上午' : '下午'} ${t.hour % 12 == 0 ? 12 : t.hour % 12}:${two(t.minute)}';
  }

  int get sunrise => c.linked
      ? c.state.duration
      : (settings['planDevice'] == c.lastId ? settings['sunrise'] ?? 15 : 15);
  Duration get lead => C3Contract.leadFor(sunrise);
  List<List<int>> get history => [
    for (final row in settings['events'] ?? []) List<int>.from(row),
  ];
  bool _savingEvent = false;
  Future<void> capture() async {
    if (!loaded ||
        _disposed ||
        !c.linked ||
        !c.state.enhanced ||
        _savingEvent) {
      return;
    }
    final s = c.state;
    final rows = history;
    final entry = s.sleep.sublist(5);
    final fresh = entry.first > 0 && !rows.any((r) => listEquals(r, entry));
    if (!fresh &&
        settings['planDevice'] == c.lastId &&
        settings['sunrise'] == s.duration) {
      return;
    }
    _savingEvent = true;
    try {
      await call('settings', {
        'planDevice': c.lastId,
        'sunrise': s.duration,
        if (fresh) 'events': [entry, ...rows.take(29)],
      });
    } finally {
      _savingEvent = false;
    }
  }

  Alarm? get next => alarms.where((a) => a.upcoming > 0).firstOrNull;
  bool get phoneReady =>
      status['notifications'] == true && status['exact'] == true;
  bool get clockReady =>
      c.state.synced &&
      c.state.zone == c.now().timeZoneOffset.inMinutes &&
      (c.state.clock - epoch(c.now())).abs() < 10;
  bool maskReady(Alarm a) =>
      a.on &&
      a.mask &&
      a.at > 0 &&
      (c.linked
          ? clockReady && c.state.slots.contains(a.at ~/ 1000)
          : owns && saved.contains(a.at ~/ 1000));
  Alarm? get nextReady => alarms
      .where((a) => a.upcoming > 0 && ((a.music && phoneReady) || maskReady(a)))
      .firstOrNull;
  List<int> get saved =>
      (settings['maskQueue'] as List?)?.cast<int>() ??
      (last == 0 ? <int>[] : [last]);
  bool get multi => c.state.queued.length == 2;
  int get desired => targets.firstOrNull ?? 0;
  bool get matches => listEquals(deviceTargets, c.state.slots);

  // The phone keeps the complete schedule. Only a single BLE transfer
  // is bounded by the number of slots advertised by this firmware.
  int get slotCount => c.linked ? 1 + c.state.queued.length : 3;
  List<int> get deviceTargets => targets.take(slotCount).toList();

  List<int> get targets {
    final now = c.now().millisecondsSinceEpoch;
    final skipped = dismissed.toSet();
    final times =
        alarms
            .where((a) => a.on && a.mask && a.at > now)
            .map((a) => a.at ~/ 1000)
            .where((t) => !skipped.contains(t))
            .toSet()
            .toList()
          ..sort();
    return times;
  }

  int get last => settings['lastMask'] ?? 0;
  List<int> get dismissed => settings['device'] == c.lastId
      ? (settings['dismissedMask'] as List? ?? [])
            .cast<int>()
            .where((t) => t > epoch(c.now()))
            .toList()
      : <int>[];
  bool get owns => last != 0 && settings['device'] == c.lastId;
  String? get syncStatus {
    if (desired == 0) {
      if (saved.any((t) => t > epoch(c.now())) &&
          (!c.linked || (owns && saved.contains(c.state.alarm)))) {
        return '眼罩仍可能亮起，請連線取消舊排程';
      }
      return null;
    }
    if (!c.linked) {
      if (owns && listEquals(saved, deviceTargets)) return '曾同步至眼罩，點此重新確認';
      if (saved.any((t) => t > epoch(c.now()))) return '舊時間可能仍生效，點此同步眼罩';
      return '眼罩待同步，點此連接';
    }
    if (c.state.running && !matches) return '正在喚醒，結束後再同步下一組';
    if (!clockReady) return syncing ? '正在校準眼罩時間…' : '眼罩時間未確認，點此重試';
    if (matches) {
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

  List<int> _previousSlots = const [];
  bool _running = false;
  bool _deferred = false;
  void _connection() {
    if (c.linked && !syncing && !c.busy) unawaited(capture());
    if (_deferred && !c.busy && !syncing && c.linked) {
      _deferred = false;
      scheduleMicrotask(sync);
    }
    // Also refill when a state notification skips the running phase,
    // e.g. the user stopped a sunrise from the mask itself.
    final slots = c.linked ? c.state.slots : const <int>[];
    final advanced =
        _connected &&
        c.linked &&
        _previousSlots.isNotEmpty &&
        slots.length < _previousSlots.length &&
        !slots.contains(_previousSlots.first);
    _previousSlots = slots;
    final ended = _running && !c.state.running;
    _running = c.state.running;
    if ((ended || advanced) && c.linked && !c.state.running && !syncing) {
      scheduleMicrotask(sync);
    }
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
      if (op == 'import') importNote = e.message ?? '匯入失敗，請重新選取';
      c.message?.call(e.message ?? '無法儲存，請再試一次');
    } on MissingPluginException {
      if (op != 'read') c.message?.call('此裝置不支援鬧鐘');
    }
    return false;
  }

  Future<void> refresh() async {
    if (await call('read')) {
      await sync();
      await capture();
    }
  }

  Future<void> sync() async {
    if (!loaded || _disposed || !c.linked || syncing) return;
    if (c.busy) {
      _deferred = true;
      return;
    }
    _deferred = false;
    syncing = true;
    _emit();
    // 眼罩在日出期間跳到下一組：不要把使用者剛關掉的日出排回去。
    if (owns &&
        multi &&
        !c.state.running &&
        (clockReady ||
            (c.state.enhanced &&
                c.state.sleep[7] == last &&
                [1, 2].contains(c.state.sleep[6]))) &&
        last > epoch(c.now()) &&
        last <= epoch(c.now()) + lead.inSeconds &&
        listEquals(saved.skip(1).toList(), c.state.slots)) {
      final ok = await call('settings', {
        'dismissedMask': [...dismissed, last],
        'lastMask': c.state.alarm,
        'maskQueue': c.state.slots,
      });
      if (!ok || !c.linked || _disposed) {
        syncing = false;
        _emit();
        return;
      }
    }
    final times = deviceTargets;
    final target = times.firstOrNull ?? 0;
    final device = c.lastId;
    try {
      // 重啟後若先校時，已離線取消的排程可能立即點燈。先撤銷再校時。
      if (!clockReady &&
          c.state.enhanced &&
          !c.state.running &&
          owns &&
          saved.contains(c.state.alarm) &&
          !times.contains(c.state.alarm)) {
        if (!await c.cancel() || !c.linked || device != c.lastId) return;
      }
      if (!clockReady &&
          target == 0 &&
          !c.state.running &&
          c.state.enhanced &&
          c.state.alarm == 0) {
        if (!await c.sync() || !c.linked || device != c.lastId) return;
      }
      if (target == 0) {
        if (!owns) return;
        if (c.state.running) return;
        if (saved.contains(c.state.alarm) && !await c.cancel()) return;
        if (!c.linked || device != c.lastId) return;
        await call('settings', {'lastMask': 0, 'maskQueue': []});
      } else if (!matches) {
        if (c.state.running) return;
        final ok = multi
            ? await c.scheduleQueue(times)
            : await c.scheduleAt(
                DateTime.fromMillisecondsSinceEpoch(target * 1000),
              );
        if (ok && c.linked && device == c.lastId) {
          await call('settings', {
            'lastMask': target,
            'maskQueue': times,
            'device': device,
          });
        }
      } else {
        // 斷電後排程仍在，但時鐘可能歸零。只校時，不重送 H 以免重啟日出。
        if (!clockReady && !await c.sync()) return;
        if (!c.linked || c.lastId != device || c.state.alarm != target) return;
        if (!owns || !listEquals(saved, times)) {
          await call('settings', {
            'lastMask': target,
            'maskQueue': times,
            'device': device,
          });
        }
      }
    } finally {
      syncing = false;
      _emit();
      if (!_disposed &&
          (!listEquals(times, deviceTargets) || device != c.lastId)) {
        scheduleMicrotask(sync);
      }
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

  String? importNote;
  Future<void> importMusic() async {
    if (importing) return;
    importNote = null;
    importing = true;
    _emit();
    try {
      final ok = await call('import');
      if (ok) {
        final id = status['importedId'];
        importNote = id is String && tracks.containsKey(id)
            ? '已匯入：${title(id)}，可點選試聽'
            : '未新增音檔，請重新選取';
      } else {
        importNote ??= '已取消選檔';
      }
    } finally {
      importing = false;
      _emit();
    }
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
