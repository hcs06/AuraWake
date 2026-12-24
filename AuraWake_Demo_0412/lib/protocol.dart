import 'dart:convert';

enum Light { off, eye, mood, wake }

/// 與目前 C3 韌體一致的工程限制，不是眼睛照光安全認證值。
abstract final class C3Contract {
  static const minBrightness = 7;
  static const wakeMaxBrightness = 15;
  static const eyeMaxBrightness = 100;
  static const moodMaxBrightness = 100;
  static const rise = Duration(minutes: 15);
  static const hold = Duration(minutes: 5);
  static Duration leadFor(int minutes) =>
      Duration(minutes: minutes) + hold;
  static const lap = Duration(seconds: 15);
  static const lead = Duration(minutes: 20);

  static int maxBrightness(Light mode) => switch (mode) {
    Light.wake => wakeMaxBrightness,
    Light.eye => eyeMaxBrightness,
    Light.mood => moodMaxBrightness,
    _ => 100,
  };

  static int brightness(int value, Light mode) =>
      value.clamp(minBrightness, maxBrightness(mode)).toInt();
  static int kelvin(int value) => value.clamp(2700, 5000).toInt();
  static int palette(int value) => value.clamp(0, 3).toInt();
  static const minShade = 24;
  static int shade(int value) => value.clamp(minShade, 100).toInt();
  // 手機左淺右深，C3 則是 0 最深、100 最淺。收送都在協定邊界反轉。
  static int flipShade(int value) => 100 - value.clamp(0, 100).toInt();
  static String shadeCommand(int value) => 'S:${flipShade(shade(value))}';
}

int epoch(DateTime dt) => dt.millisecondsSinceEpoch ~/ 1000;
String two(int n) => n.toString().padLeft(2, '0');
String hhmm(DateTime t) => '${two(t.hour)}:${two(t.minute)}';

DateTime nextWake(DateTime now, int hour, int minute) {
  final today = DateTime(now.year, now.month, now.day, hour, minute);
  if (today.isAfter(now)) return today;
  return DateTime(now.year, now.month, now.day + 1, hour, minute);
}

String dayTime(DateTime t, DateTime now) {
  final date = DateTime(now.year, now.month, now.day);
  final local = DateTime(t.year, t.month, t.day);
  final prefix = local == date
      ? '今天'
      : local == DateTime(now.year, now.month, now.day + 1)
      ? '明天'
      : '${t.month}/${t.day}';
  return '$prefix ${hhmm(t)}';
}

String syncCommand(DateTime now) =>
    'T:${epoch(now)},${now.timeZoneOffset.inMinutes}';

/// Wire format of buildBleStateJson in firmware 7420a90. A partial notification
/// or an older layout cannot prove that an alarm was persisted.
String queueCommand(List<int> times) {
  if (times.isEmpty || times.length > 3) throw ArgumentError.value(times);
  var previous = 1577836800;
  final fields = <String>[];
  for (final t in times) {
    final minutes = (t - 1577836800) ~/ 60;
    if (t <= previous || t % 60 != 0 || minutes > 0xffffff) {
      throw ArgumentError.value(t);
    }
    previous = t;
    fields.add(minutes.toRadixString(16).padLeft(6, '0'));
  }
  return 'J:${fields.join().padRight(18, '0')}';
}

class MaskState {
  const MaskState({
    this.mode = Light.off,
    this.brightness = 35,
    this.wakeBrightness,
    this.showMs,
    this.kelvin = 3200,
    this.palette = 0,
    this.shade = 60,
    this.breath = false,
    this.period = 4,
    this.queued = const [],
    this.sleep = const [],
    this.worn = false,
    this.standby = true,
    this.sensor = false,
    this.led = false,
    this.synced = false,
    this.alarm = 0,
    this.running = false,
    this.progress = 0,
    this.clock = 0,
    this.zone = 0,
    this.estimatedMa = 0,
    this.lap = 15,
    this.duration = 15,
  });
  final Light mode;
  final int? wakeBrightness;
  final int? showMs;
  bool get showing => showMs != null && showMs! > 0 && showMs! <= 35000;
  final int brightness,
      kelvin,
      palette,
      shade,
      alarm,
      clock,
      zone,
      estimatedMa,
      lap,
      duration;
  final bool breath, worn, standby, sensor, led, synced, running;
  final int period;
  final List<int> queued;
  // 防誤觸、定時、柔和曲線、鎖定中、剩餘秒數、最近事件時間/類型/目標
  final List<int> sleep;
  bool get enhanced => sleep.length == 8;
  Duration get lead => C3Contract.leadFor(duration);
  List<int> get slots => [alarm, ...queued].where((t) => t > 0).toList();
  final double progress;
  bool get canLight => sensor && worn && !standby;
  DateTime? get target =>
      alarm == 0 ? null : DateTime.fromMillisecondsSinceEpoch(alarm * 1000);
  bool get lit => mode != Light.off;
  int get effectiveBrightness => C3Contract.brightness(
      mode == Light.wake ? wakeBrightness ?? brightness : brightness, mode);

  factory MaskState.parse(String data) {
    const bad = FormatException('眼罩回傳的狀態不完整或版本不符');
    final value = jsonDecode(data);
    if (value is! Map || value['v'] != 1 || value['d'] is! List) throw bad;
    final d = value['d'] as List;
    if (d.length < 28) throw bad;
    int i(int index, [int min = 0, int max = 0xffffffff]) {
      final x = d[index];
      if (x is! int || x < min || x > max) throw bad;
      return x;
    }

    bool b(int index) {
      final x = d[index];
      if (x is! bool) throw bad;
      return x;
    }

    final mode = Light.values.where((m) => m.name == d[0]).firstOrNull;
    final fraction = d[7];
    if (mode == null ||
        fraction is! num ||
        !fraction.isFinite ||
        fraction < 0 ||
        fraction > 1) {
      throw bad;
    }
    return MaskState(
      mode: mode,
      brightness: i(1, 0, 100),
      wakeBrightness: d.length >= 40 ? i(39, 7, 15) : null,
      showMs: d.length > 40 ? i(40, 0, 35001) : null,
      kelvin: i(2, 2700, 5000),
      palette: i(3, 0, 3),
      shade: C3Contract.flipShade(i(4, 0, 100)),
      duration: i(5, 1, 60),
      lap: i(6, 1, 60),
      progress: fraction.toDouble(),
      estimatedMa: i(9),
      led: b(11) && b(12),
      sensor: b(14),
      worn: b(16),
      standby: b(17),
      clock: i(20),
      synced: b(21),
      zone: i(22, -720, 840),
      breath: b(25),
      period: d.length > 28 && const [6, 10, 15].contains(d[28]) ? i(28) : 4,
      alarm: i(26),
      sleep: d.length >= 39 ? [for (int n = 31; n <= 38; n++) i(n)] : const [],
      queued: d.length >= 31 ? [i(29), i(30)] : const [],
      running: b(27),
    );
  }

  MaskState copy({
    Light? mode,
    int? brightness,
    int? wakeBrightness,
    int? kelvin,
    int? palette,
    int? shade,
    bool? breath,
    int? period,
    bool? worn,
    bool? standby,
    int? alarm,
    bool? running,
    double? progress,
    bool? synced,
    int? clock,
    int? zone,
  }) => MaskState(
    mode: mode ?? this.mode,
    brightness: brightness ?? this.brightness,
    wakeBrightness: wakeBrightness ?? this.wakeBrightness,
    showMs: showMs,
    kelvin: kelvin ?? this.kelvin,
    palette: palette ?? this.palette,
    shade: shade ?? this.shade,
    breath: breath ?? this.breath,
    period: period ?? this.period,
    queued: queued,
    sleep: sleep,
    worn: worn ?? this.worn,
    standby: standby ?? this.standby,
    alarm: alarm ?? this.alarm,
    running: running ?? this.running,
    progress: progress ?? this.progress,
    synced: synced ?? this.synced,
    clock: clock ?? this.clock,
    zone: zone ?? this.zone,
    led: led,
    sensor: sensor,
    estimatedMa: estimatedMa,
    lap: lap,
    duration: duration,
  );
}

/// In-memory peripheral. It never uses the platform channel or claims to
/// control a mask. Simulated time only advances while the app is running.
class Simulator {
  Simulator(DateTime now)
    : state = MaskState(
        mode: Light.eye,
        wakeBrightness: 10,
        period: 6,
        worn: true,
        standby: false,
        sensor: true,
        led: true,
        synced: true,
        clock: epoch(now),
        zone: now.timeZoneOffset.inMinutes,
        alarm: epoch(nextWake(now, 7, 0)),
      );
  MaskState state;
  bool connected = true;

  void wear(bool value) {
    state = state.copy(worn: value, standby: !value);
    if (!value) off();
  }

  void off() {
    state = state.copy(
      mode: Light.off,
      alarm: state.running ? 0 : state.alarm,
      running: false,
      progress: 0,
    );
  }

  void link(bool value) {
    connected = value;
    if (!value && !state.running) off();
  }

  void tick(DateTime now) {
    final seconds = epoch(now);
    state = state.copy(clock: seconds);
    if (state.alarm == 0) return;
    final elapsed = seconds - state.alarm + state.lead.inSeconds;
    if (!state.running && seconds >= state.alarm) {
      state = state.copy(alarm: 0);
    } else if (elapsed >= 0 && state.canLight) {
      state = state.copy(
        mode: Light.wake,
        running: true,
        progress: (elapsed / (state.duration * 60)).clamp(0, 1),
      );
    }
  }

  void apply(String command) {
    if (!connected) return;
    final arg = command.substring(2);
    if (command.startsWith('D:')) {
      final n = int.tryParse(arg);
      if (n != null && n >= 7 && n <= 15) state = state.copy(wakeBrightness: n);
    } else if (command.startsWith('T:')) {
      state = state.copy(
        synced: true,
        clock: int.parse(arg.split(',').first),
        zone: int.parse(arg.split(',').last),
      );
    } else if (command.startsWith('H:')) {
      if (state.mode == Light.wake) off();
      state = state.copy(alarm: int.parse(arg));
    } else if (command == 'M:off') {
      off();
    } else if (state.canLight) {
      if (command.startsWith('M:') && arg != 'wake' && state.running) off();
      state = switch (command[0]) {
        'M' => state.copy(mode: Light.values.byName(arg), progress: 0),
        'E' => state.copy(kelvin: C3Contract.kelvin(int.parse(arg))),
        // C3 儲存主亮度7–100，再依模式限制實際輸出。
        'B' => state.copy(
          brightness: int.parse(arg)
              .clamp(C3Contract.minBrightness, 100)
              .toInt(),
        ),
        'P' => state.copy(palette: C3Contract.palette(int.parse(arg))),
        'S' => state.copy(shade: C3Contract.flipShade(int.parse(arg))),
        'A' => state.copy(breath: arg == 'breath'),
        'R' =>
          const ['6', '10', '15'].contains(arg)
              ? state.copy(period: int.parse(arg))
              : state,
        _ => state,
      };
    }
  }
}
