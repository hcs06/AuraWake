import 'dart:convert';

import 'package:aurawake/controller.dart';
import 'package:aurawake/protocol.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

String packet({
  int alarm = 0,
  int? clock,
  int zone = 480,
  String mode = 'eye',
  int brightness = 35,
}) => jsonEncode({
  'v': 1,
  'd': [
    mode,
    brightness,
    3200,
    2,
    50,
    15,
    15,
    .5,
    1200,
    301,
    95,
    true,
    true,
    false,
    true,
    900,
    true,
    false,
    true,
    -1,
    clock ?? 1800000000,
    true,
    zone,
    'phone',
    180000,
    false,
    alarm,
    false,
  ],
});

void main() {
  test('standby sunrise brightness stays separate and preserves the alarm', () {
    final sim = Simulator(DateTime(2026, 12, 22))..wear(false);
    final before = sim.state;
    expect(before.wakeBrightness, 10);
    for (final n in [7, 15, 16, 6]) {
      sim.apply('D:$n');
      expect(sim.state.wakeBrightness, n == 7 ? 7 : 15);
      expect(sim.state.brightness, before.brightness);
      expect(sim.state.alarm, before.alarm);
      expect(sim.state.mode, Light.off);
    }
  });
  for (final minutes in [10, 15, 20]) {
    test('sunrise $minutes min: midnight rollover, ramp and hold', () {
      final alarm = DateTime(2026, 12, 16, 0, 3);
      final start = alarm.subtract(Duration(minutes: minutes + 5));
      final sim = Simulator(start);
      sim.state = MaskState(
        worn: true, standby: false, sensor: true, led: true,
        duration: minutes, lap: minutes, alarm: epoch(alarm),
      );
      sim.tick(start.subtract(const Duration(seconds: 1)));
      expect(sim.state.running, isFalse);
      sim.tick(start);
      expect(sim.state.running, isTrue);
      expect(sim.state.progress, 0);
      sim.tick(start.add(Duration(seconds: minutes * 30)));
      expect(sim.state.progress, 0.5);
      sim.tick(start.add(Duration(minutes: minutes)));
      expect(sim.state.progress, 1);
      sim.tick(alarm);
      expect(sim.state.progress, 1);
    });
  }
  test('shade goes light to deep and round trips on all palettes', () {
    final sim = Simulator(DateTime(2026,12,15));
    sim.apply('M:mood');
    for (var p = 0; p < 4; p++) {
      sim.apply('P:$p');
      expect(C3Contract.shadeCommand(0), 'S:76');
      expect(C3Contract.shadeCommand(23), 'S:76');
      for (final ui in [24, 33, 50, 67, 100]) {
        final command = C3Contract.shadeCommand(ui);
        expect(command, 'S:${100-ui}');
        sim.apply(command);
        expect(sim.state.shade, ui);
        final data = jsonDecode(packet(mode: 'mood'));
        data['d'][3] = p;
        data['d'][4] = 100-ui;
        expect(MaskState.parse(jsonEncode(data)).shade, ui);
      }
    }
  });
  test('breathing period supports new devices and preserves legacy four seconds', () {
    final sim = Simulator(DateTime(2026,12,15));
    expect(sim.state.period,6);
    sim.apply('M:mood');
    sim.apply('A:breath');
    for (final n in [10,15,6]) {
      sim.apply('R:$n');
      expect(sim.state.period,n);
      expect(sim.state.breath,true);
    }
    sim.apply('R:0');
    expect(sim.state.period,6);
    expect(MaskState.parse(packet()).period,4);
    final msg = jsonDecode(packet()) as Map;
    (msg['d'] as List).add(15);
    expect(MaskState.parse(jsonEncode(msg)).period,15);
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  test('C3 mode limits and effective brightness match firmware output', () {
    expect(C3Contract.brightness(0, Light.wake), 7);
    expect(C3Contract.brightness(6, Light.eye), 7);
    expect(C3Contract.brightness(100, Light.eye), 100);
    expect(C3Contract.brightness(100, Light.mood), 100);
    expect(C3Contract.brightness(101, Light.wake), 15);
    final stored = MaskState.parse(packet(mode: 'eye', brightness: 100));
    expect(stored.brightness, 100); // 不捏造硬體回報的主亮度。
    expect(stored.effectiveBrightness, 100); // 畫面顯示實際模式上限。
    expect(stored.copy(mode: Light.mood).effectiveBrightness, 100);
    expect(stored.copy(mode: Light.wake).effectiveBrightness, 15);
    expect(C3Contract.lead, C3Contract.rise + C3Contract.hold);
    expect(C3Contract.lap, const Duration(seconds: 15));
  });
  test(
    'simulator clamps wire parameters and preserves sleep alarm semantics',
    () {
      final now = DateTime(2026, 12, 13, 6);
      final sim = Simulator(now);
      final target = sim.state.alarm;
      sim.apply('B:0');
      expect(sim.state.brightness, 7);
      sim.apply('B:150');
      expect(sim.state.brightness, 100);
      expect(sim.state.effectiveBrightness, 100);
      sim.apply('E:1000');
      expect(sim.state.kelvin, 2700);
      sim.apply('E:9000');
      expect(sim.state.kelvin, 5000);
      sim.apply('P:9');
      expect(sim.state.palette, 3);
      sim.apply('S:-1');
      expect(sim.state.shade, 100);
      sim.apply('M:off');
      expect(sim.state.alarm, target);
      sim.tick(DateTime(2026, 12, 13, 6, 40));
      expect(sim.state.running, true);
      sim.apply('M:eye');
      expect(sim.state.running, false);
      expect(sim.state.alarm, 0);
    },
  );
  test('v1 state maps schedule, light controls and sensor fields', () {
    final s = MaskState.parse(packet(alarm: 1800001200));
    expect(s.canLight, true);
    expect(s.mode, Light.eye);
    expect(s.palette, 2);
    expect(s.progress, .5);
    expect(s.alarm, 1800001200);
    expect(s.zone, 480);
    expect(s.estimatedMa, 301);
    expect(s.running, false);
  });
  test('invalid versions, missing fields and wrong types are rejected', () {
    for (final value in [
      '{"v":2,"d":[]}',
      packet().substring(0, 70),
      packet(mode: 'bad'),
      packet().replaceFirst('3200', 'null'),
      packet().replaceFirst('3200', '5001'),
    ]) {
      expect(() => MaskState.parse(value), throwsFormatException);
    }
  });
  test('next single occurrence includes midnight and year rollover', () {
    final today = DateTime(2026, 12, 31, 23, 55);
    expect(nextWake(today, 23, 56), DateTime(2026, 12, 31, 23, 56));
    expect(nextWake(today, 0, 7), DateTime(2027, 1, 1, 0, 7));
    expect(nextWake(today, 23, 55), DateTime(2027, 1, 1, 23, 55));
  });
  test('lights off, sleep mode and link loss preserve pending wake', () {
    final now = DateTime(2026, 5, 1, 6, 2);
    final sim = Simulator(now);
    final target = sim.state.alarm;
    sim.apply('M:mood');
    sim.apply('A:breath');
    expect(sim.state.breath, true);
    sim.apply('M:off');
    sim.link(false);
    expect(sim.state.alarm, target);
    expect(sim.state.lit, false);
    sim.tick(DateTime(2026, 5, 1, 6, 39, 59));
    expect(sim.state.running, false);
    sim.tick(DateTime(2026, 5, 1, 6, 40));
    expect(sim.state.running, true);
    sim.tick(DateTime(2026, 5, 1, 6, 47, 30));
    expect(sim.state.progress, .5);
    sim.link(true);
    sim.link(false);
    expect(sim.state.mode, Light.wake);
    sim.tick(DateTime(2026, 5, 1, 6, 55));
    expect(sim.state.progress, 1);
    sim.tick(DateTime(2026, 5, 1, 7, 1));
    expect(sim.state.lit, true);
    sim.wear(false);
    expect(sim.state.lit, false);
    expect(sim.state.alarm, 0);
  });
  test('unworn device refuses lights and expires missed alarm', () {
    final sim = Simulator(DateTime(2026, 5, 1, 6, 1))..wear(false);
    sim.apply('M:eye');
    sim.apply('B:88');
    expect(sim.state.lit, false);
    expect(sim.state.brightness, 35);
    sim.tick(DateTime(2026, 5, 1, 6, 50));
    expect(sim.state.running, false);
    sim.tick(DateTime(2026, 5, 1, 7, 0));
    expect(sim.state.alarm, 0);
    sim.wear(true);
    expect(sim.state.lit, false);
  });
  test('late wear catches up and H:0 cancels only the alarm', () {
    final sim = Simulator(DateTime(2026, 5, 1, 6, 1));
    sim.apply('H:0');
    expect(sim.state.lit, true);
    sim.apply('H:${epoch(DateTime(2026, 5, 1, 7))}');
    sim.wear(false);
    sim.wear(true);
    sim.tick(DateTime(2026, 5, 1, 6, 52));
    expect(sim.state.progress, .8);
    sim.apply('H:0');
    expect(sim.state.lit, false);
    expect(sim.state.running, false);
  });
  const channel = MethodChannel('aurawake/device');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  Future<void> event(String name, String state) async {
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(MethodCall(name, state)),
      (_) {},
    );
  }

  testWidgets(
    'real writes clamp before sending and confirm normalized values',
    (tester) async {
      final c = Control();
      final commands = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'permission') return true;
        if (call.method == 'write') commands.add(call.arguments as String);
        return null;
      });
      addTearDown(() {
        c.dispose();
        messenger.setMockMethodCallHandler(channel, null);
      });
      await c.connect('AA:BB:CC:DD:EE:01');
      for (final sample in [
        ('eye', 100, 100),
        ('mood', 100, 100),
        ('wake', 150, 15),
        ('wake', 1, 7),
      ]) {
        await event('state', packet(mode: sample.$1));
        final pending = c.brightness(sample.$2);
        await tester.pump();
        expect(commands.last, 'B:${sample.$3}');
        await event('state', packet(mode: sample.$1, brightness: sample.$3));
        expect(await pending, isTrue);
      }
    },
  );

  testWidgets('real transport sends T before H and waits for matching echo', (
    tester,
  ) async {
    final t = DateTime(2026, 12, 28, 23, 50);
    final c = Control(clock: () => t);
    final log = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'permission') return true;
      if (call.method == 'write') log.add(call.arguments as String);
      return null;
    });
    addTearDown(() {
      c.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    });
    await c.connect('AA:BB:CC:DD:EE:FF');
    expect(c.online, false);
    await event('state', packet());
    expect(c.online, true);
    final saving = c.schedule(0, 12);
    await tester.pump();
    expect(log, [syncCommand(t)]);
    final target = epoch(DateTime(2026, 12, 29, 0, 12));
    await event(
      'state',
      packet(clock: epoch(t), zone: t.timeZoneOffset.inMinutes),
    );
    await tester.pump();
    expect(log, [syncCommand(t), 'H:$target']);
    expect(c.scheduled, false);
    await event('state', packet(alarm: target));
    expect(await saving, true);
    final cancel = c.cancel();
    await tester.pump();
    expect(log.last, 'H:0');
    await event('lost', '中斷連線');
    expect(await cancel, false);
    expect(c.scheduled, false);
    expect(c.online, false);
    await tester.pump(const Duration(seconds: 2));
    expect(c.connecting, isTrue);
    expect(c.online, isFalse);
    await event('state', packet(alarm: target));
    expect(c.online, isTrue);
    expect(c.state.alarm, target);
    expect(log.where((line) => line == 'H:0'), hasLength(1));
  });

  testWidgets('a write with no state confirmation never indicates success', (
    tester,
  ) async {
    final c = Control();
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'permission' ? true : null,
    );
    addTearDown(() {
      c.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    });
    await c.connect('AA:BB:CC:DD:EE:00');
    await event('state', packet());
    final result = c.brightness(40);
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    expect(await result, false);
    expect(c.state.brightness, 35);
    expect(c.busy, false);
  });
}
