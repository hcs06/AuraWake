import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'protocol.dart';

class Control extends ChangeNotifier {
  Control({DateTime Function()? clock, MethodChannel? channel})
    : now = clock ?? DateTime.now,
      _channel = channel ?? const MethodChannel('aurawake/device') {
    sim = Simulator(now());
    sim.state = sim.state.copy(alarm: 0);
    _channel.setMethodCallHandler(_event);
  }

  final MethodChannel _channel;
  final DateTime Function() now;
  late final Simulator sim;
  MaskState _real = const MaskState();
  bool demo = true,
      linked = false,
      connecting = false,
      searching = false,
      busy = false,
      autoLink = true;
  bool _disposed = false, _foreground = true;
  int _generation = 0, _retries = 0;
  Timer? _ticker, _retry;
  String? lastId, _candidate, problem, settingsTarget;
  final devices = <String>{};
  final log = <String>[];
  void Function(String)? message;
  int hour = 7, minute = 0;
  Light lastLight = Light.eye;
  MaskState get state => demo ? sim.state : _real;
  bool get online => demo ? sim.connected : linked;
  DateTime get selection => nextWake(now(), hour, minute);
  Completer<bool>? _ack;
  bool Function(MaskState)? _matches;
  bool get canControl => online && !busy && state.canLight;
  bool get scheduled => online && state.alarm > 0;

  void _publish() {
    if (!_disposed) notifyListeners();
  }

  void _log(String description) {
    log.insert(0, '${hhmm(now())}  $description');
    if (log.length > 20) log.removeLast();
  }

  Future<void> init() async {
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!demo || !_foreground) return;
      final before = sim.state;
      sim.tick(now());
      if (before.running ||
          sim.state.running ||
          before.alarm != sim.state.alarm ||
          now().second == 0) {
        _publish();
      }
    });
    try {
      final raw = await _channel.invokeMethod<String>('load');
      if (raw != null && !_disposed) {
        final data = jsonDecode(raw) as Map;
        lastId = data['id'] as String?;
        demo = data['demo'] != false;
        autoLink = data['auto'] != false;
        hour = data['hour'] as int? ?? 7;
        minute = data['minute'] as int? ?? 0;
        sim.state = sim.state.copy(
          alarm: 0,
          period: const [6, 10, 15].contains(data['period'])
              ? data['period'] as int
              : 6,
        );
        _publish();
        if (!demo && lastId != null && autoLink) {
          unawaited(connect(lastId!, automatic: true));
        }
      }
    } on Exception {
      _log('未載入本機設定');
    }
  }

  Future<void> _store() async {
    try {
      await _channel.invokeMethod<void>(
        'store',
        jsonEncode({
          'id': lastId,
          'demo': demo,
          'auto': autoLink,
          'hour': hour,
          'minute': minute,
          'period': sim.state.period,
        }),
      );
    } on Exception {
      _log('本機設定未儲存');
    }
  }

  void foreground(bool value) {
    _foreground = value;
    if (!value) {
      _retry?.cancel();
      return;
    }
    if (demo) {
      sim.tick(now());
      _publish();
    }
    if (!demo &&
        !linked &&
        !connecting &&
        !searching &&
        autoLink &&
        lastId != null &&
        _retries < 2) {
      unawaited(connect(lastId!, automatic: true));
    }
  }

  Future<void> _event(MethodCall call) async {
    if (_disposed) return;
    switch (call.method) {
      case 'found':
        if (!searching || !devices.add(call.arguments as String)) return;
      case 'scanEnd':
        if (!searching) return;
        searching = false;
        if (devices.isEmpty) problem = '找不到眼罩，請確認已開機並靠近手機。';
      case 'scanError':
        searching = false;
        problem = call.arguments as String;
      case 'lost':
        if (demo) return;
        _lost(call.arguments as String);
      case 'state':
        if (demo || (!linked && !connecting)) return;
        try {
          _real = MaskState.parse(call.arguments as String);
        } on FormatException {
          _lost('眼罩狀態格式不相容，請核對韌體版本。', retry: false);
          await _native('disconnect');
          return;
        }
        if (!linked) {
          lastId = _candidate;
          linked = true;
          connecting = false;
          _retries = 0;
          problem = null;
          _log('已連接 AuraWake-C3');
          unawaited(_store());
        }
        if (_real.mode == Light.eye || _real.mode == Light.mood) {
          lastLight = _real.mode;
        }
        if (_ack != null && !_ack!.isCompleted && _matches!(_real)) {
          _ack!.complete(true);
        }
        if (_real.target != null) {
          hour = _real.target!.hour;
          minute = _real.target!.minute;
        }
    }
    _publish();
  }

  void _invalidate() {
    _generation++;
    _retry?.cancel();
    if (_ack != null && !_ack!.isCompleted) _ack!.complete(false);
    _ack = null;
    _matches = null;
    busy = false;
    linked = false;
    connecting = false;
    _real = const MaskState();
  }

  void _lost(String reason, {bool retry = true}) {
    _invalidate();
    problem = reason;
    _log(reason);
    if (retry &&
        autoLink &&
        _candidate == lastId &&
        lastId != null &&
        _foreground &&
        _retries < 2) {
      _retries++;
      _retry = Timer(Duration(seconds: 2 * _retries), () {
        if (!_disposed && !demo && !searching && !connecting && !linked) {
          unawaited(connect(lastId!, automatic: true));
        }
      });
    }
    _publish();
  }

  Future<void> _native(String command, [String? value]) async {
    try {
      await _channel.invokeMethod<void>(command, value);
    } on PlatformException catch (e) {
      problem = e.message;
      _publish();
    }
  }

  Future<bool> _permission({bool request = true}) async {
    final ok = await _channel.invokeMethod<bool>('permission', request);
    if (ok != true) {
      settingsTarget = 'app';
      problem = '沒有搜尋權限。請到系統設定允許藍牙或定位權限。';
    }
    return ok == true;
  }

  void _error(PlatformException e) {
    problem = e.message ?? '無法使用藍牙';
    settingsTarget = problem!.contains('開啟藍牙')
        ? 'bluetooth'
        : problem!.contains('定位')
        ? 'location'
        : e.code == 'access'
        ? 'app'
        : null;
    _log(problem!);
  }

  Future<void> settings() => _native('settings', settingsTarget);

  Future<void> scan() async {
    if (searching || connecting || linked) return;
    _retry?.cancel();
    devices.clear();
    searching = true;
    problem = null;
    settingsTarget = null;
    _publish();
    try {
      if (await _permission() && searching && !_disposed) {
        await _channel.invokeMethod<void>('scan');
        return;
      }
    } on PlatformException catch (e) {
      _error(e);
    }
    searching = false;
    _publish();
  }

  Future<void> stopScan() async {
    if (!searching) return;
    searching = false;
    _publish();
    await _native('stopScan');
  }

  Future<void> connect(String id, {bool automatic = false}) async {
    if (connecting || linked) return;
    await stopScan();
    if (_disposed) return;
    _invalidate();
    final generation = _generation;
    connecting = true;
    _candidate = id;
    problem = null;
    settingsTarget = null;
    if (!automatic) _retries = 0;
    _publish();
    try {
      final granted = await _permission(request: !automatic);
      if (generation != _generation) return;
      if (granted) {
        demo = false;
        _log('正在連接眼罩');
        _publish();
        await _channel.invokeMethod<void>('connect', id);
        return;
      }
    } on PlatformException catch (e) {
      _error(e);
    }
    connecting = false;
    _publish();
  }

  Future<void> disconnect({bool showDemo = false, bool forget = false}) async {
    _invalidate();
    _retries = 2;
    searching = false;
    demo = showDemo;
    problem = null;
    settingsTarget = null;
    devices.clear();
    if (forget) lastId = null;
    if (showDemo) {
      sim.link(true);
      sim.tick(now());
      if (sim.state.target != null) {
        hour = sim.state.target!.hour;
        minute = sim.state.target!.minute;
      }
    }
    _log(showDemo ? '進入展示模式' : '已中斷連線');
    _publish();
    await _native('disconnect');
    await _store();
  }

  void setAuto(bool value) {
    autoLink = value;
    if (!value) _retry?.cancel();
    _publish();
    unawaited(_store());
  }

  void wear(bool worn) {
    if (demo) {
      sim.wear(worn);
      sim.tick(now());
      _publish();
    }
  }

  void simulateLink(bool value) {
    if (demo) {
      sim.link(value);
      _publish();
    }
  }

  Future<bool> _send(String command, bool Function(MaskState) match) async {
    if (!online) return false;
    if (demo) {
      sim.apply(command);
      final result = match(sim.state);
      sim.tick(now());
      _publish();
      return result;
    }
    final ack = Completer<bool>();
    _ack = ack;
    _matches = match;
    try {
      await _channel
          .invokeMethod<void>('write', command)
          .timeout(const Duration(seconds: 7));
      return await ack.future.timeout(
        const Duration(seconds: 4),
        onTimeout: () => false,
      );
    } finally {
      if (_ack == ack) {
        _ack = null;
        _matches = null;
      }
    }
  }

  Future<bool> _run(String title, Future<bool> Function() action) async {
    if (!online || busy) return false;
    final generation = _generation;
    busy = true;
    _publish();
    var success = false;
    try {
      success = await action();
    } on PlatformException catch (e) {
      _error(e);
    } on TimeoutException {
      _log('回應逾時');
    } finally {
      if (generation == _generation) {
        busy = false;
        _log('${demo ? "展示 · " : ""}$title${success ? "" : "未確認"}');
        if (!success) message?.call('尚未確認$title，請檢查眼罩狀態。');
        _publish();
      }
    }
    return success && generation == _generation;
  }

  Future<bool> _sync() {
    final time = now();
    return _send(
      syncCommand(time),
      (s) =>
          s.synced &&
          s.zone == time.timeZoneOffset.inMinutes &&
          (s.clock - epoch(time)).abs() < 10,
    );
  }

  Future<bool> sync() => _run('同步時間', _sync);
  Future<void> setPeriod(int seconds) async {
    if (!const [6, 10, 15].contains(seconds) || state.period == 4) return;
    if (await _light('R:$seconds', (s) => s.period == seconds)) await _store();
  }

  Future<bool> schedule(int h, int m) => scheduleAt(nextWake(now(), h, m));

  Future<bool> scheduleAt(DateTime time) => _run('儲存喚醒', () async {
    final target = epoch(time);
    final generation = _generation;
    if (!await _sync() || generation != _generation || epoch(now()) >= target) {
      return false;
    }
    final ok = await _send('H:$target', (s) => s.alarm == target);
    if (ok) {
      hour = time.hour;
      minute = time.minute;
      unawaited(_store());
    }
    return ok;
  });
  Future<bool> scheduleQueue(List<int> times) => _run('同步眼罩排程', () async {
    final generation = _generation;
    final command = queueCommand(times);
    if (!await _sync() ||
        generation != _generation ||
        state.running ||
        epoch(now()) >= times.first ||
        state.queued.length != 2)
      return false;
    return _send(
      command,
      (s) => s.queued.length == 2 && s.slots.join(',') == times.join(','),
    );
  });

  Future<bool> sleepPlan(int minutes, int lock, int timer, int soft) =>
      _run('睡眠設定', () async {
        if (!linked || demo || state.mode == Light.wake || !state.enhanced)
          return false;
        return _send(
          'U:$minutes,$lock,$timer,$soft',
          (s) =>
              s.enhanced &&
              s.duration == minutes &&
              s.sleep[0] == lock &&
              s.sleep[1] == timer &&
              s.sleep[2] == soft,
        );
      });

  Future<bool> cancel() => _run('取消喚醒', () async {
    final ok = await _send('H:0', (s) => s.slots.isEmpty && !s.running);
    if (ok) {
      unawaited(_store());
    }
    return ok;
  });

  Future<bool> mode(Light m) async {
    if (m != Light.off && (!canControl || state.running)) return false;
    return _run('切換燈光', () async {
      final ok = await _send('M:${m.name}', (s) => s.mode == m);
      if (ok && (m == Light.eye || m == Light.mood)) lastLight = m;
      return ok;
    });
  }

  Future<bool> _light(String command, bool Function(MaskState) match) {
    if (!canControl || !state.lit) return Future.value(false);
    return _run('調整燈光', () => _send(command, match));
  }

  Future<bool> showcase(bool start) => _run('實體展示', () =>
      _send(start ? 'V:1' : 'V:0', (s) => start ? s.showing : s.showMs == 0));

  Future<bool> setWakeBrightness(int n) {
    if (state.wakeBrightness == null) return Future.value(false);
    final value = C3Contract.brightness(n, Light.wake);
    return _run('日出亮度', () =>
        _send('D:$value', (s) => s.wakeBrightness == value));
  }

  Future<bool> brightness(int n) {
    if (state.mode == Light.wake && state.wakeBrightness != null) {
      return setWakeBrightness(n);
    }
    final value = C3Contract.brightness(n, state.mode);
    return _light('B:$value', (s) => s.brightness == value);
  }

  Future<bool> kelvin(int n) {
    final value = C3Contract.kelvin(n);
    return _light('E:$value', (s) => s.kelvin == value);
  }

  Future<bool> palette(int n) {
    final value = C3Contract.palette(n);
    return _light('P:$value', (s) => s.palette == value);
  }

  Future<bool> shade(int n) {
    final value = C3Contract.shade(n);
    return _light(C3Contract.shadeCommand(value), (s) => s.shade == value);
  }

  Future<bool> breath(bool value) =>
      _light(value ? 'A:breath' : 'A:steady', (s) => s.breath == value);

  @override
  void dispose() {
    _disposed = true;
    _ticker?.cancel();
    _invalidate();
    _channel.setMethodCallHandler(null);
    super.dispose();
  }
}
