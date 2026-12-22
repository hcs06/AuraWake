import 'dart:convert';

import 'package:aurawake/alarm_book.dart';
import 'package:aurawake/controller.dart';
import 'package:aurawake/protocol.dart';
import 'package:aurawake/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class TestMask extends Control {
  TestMask(DateTime date) : super(clock: () => date) {
    linked = true;
    demo = false;
    lastId = 'C3';
  }
  final commands = <String>[];
  @override
  MaskState state = const MaskState();
  @override
  Future<bool> sync() async {
    commands.add('T');
    state = state.copy(
      synced: true,
      clock: epoch(now()),
      zone: now().timeZoneOffset.inMinutes,
    );
    return true;
  }

  @override
  Future<bool> cancel() async {
    commands.add('H:0');
    state = state.copy(alarm: 0, running: false);
    return true;
  }

  @override
  Future<bool> scheduleQueue(List<int> times) async {
    commands.add(queueCommand(times));
    state = MaskState(
      alarm: times.first,
      queued: [...times.skip(1), ...List.filled(3 - times.length, 0)],
      clock: epoch(now()),
      synced: true,
      zone: now().timeZoneOffset.inMinutes,
    );
    return true;
  }

  @override
  Future<bool> scheduleAt(DateTime time) async {
    commands.add('H');
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const ble = MethodChannel('aurawake/device');
  final now = DateTime(2026, 12, 15, 22);
  late Json data;
  late List<String> writes;
  setUp(() {
    writes = [];
    data = {
      'alarms': <String, dynamic>{},
      'settings': <String, dynamic>{},
      'tracks': {
        'abc': {'name': 'Ocean.mp3', 'ms': 125000},
      },
      'notifications': true,
      'exact': true,
    };
    messenger.setMockMethodCallHandler(ble, (call) async {
      if (call.method == 'write') writes.add(call.arguments as String);
      return null;
    });
    messenger.setMockMethodCallHandler(AlarmBook.channel, (call) async {
      if (call.method == 'previewVolume') {
        data['previewVolume'] = call.arguments;
        return null;
      }
      final arg = jsonDecode(call.arguments as String) as Json;
      if (call.method == 'update') {
        arg['at'] = arg['on']
            ? now.add(const Duration(hours: 9)).millisecondsSinceEpoch
            : 0;
        data['alarms'][arg['id']] = arg;
      }
      if (call.method == 'settings') data['settings'].addAll(arg);
      if (call.method == 'remove') data['alarms'].remove(arg['id']);
      return jsonEncode(data);
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(ble, null);
    messenger.setMockMethodCallHandler(AlarmBook.channel, null);
  });
  Future<void> open(WidgetTester t, double width) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 820);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });
    await t.pumpWidget(AuraApp(control: Control(clock: () => now)));
    await t.pumpAndSettle();
    expect(find.byTooltip('眼罩設定'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('鬧鐘'));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  void populate(int count, {bool mask = false}) {
    data['alarms'] = {
      for (var i = 0; i < count; i++)
        'a$i': {
          ...Alarm('a$i', hour: 7 + i ~/ 60, minute: i % 60, mask: mask).json,
          'at': now.add(Duration(hours: 9, minutes: i)).millisecondsSinceEpoch,
        },
    };
  }

  Future<TestGesture> swipe(WidgetTester t, String time, double dx) async {
    final gesture = await t.startGesture(t.getCenter(find.text(time)));
    await gesture.moveBy(Offset(dx, 0));
    await t.pump();
    await t.pump(const Duration(milliseconds: 210));
    return gesture;
  }

  testWidgets('refills the third offline slot on a mask advance notification', (
    t,
  ) async {
    final times = [for (int i = 0; i < 6; i++) epoch(now) + 600 + i * 3600];
    data['alarms'] = {
      for (int i = 0; i < times.length; i++)
        'm$i': {
          ...Alarm('m$i', hour: i, mask: true, music: false).json,
          'at': times[i] * 1000,
        },
    };
    final c = TestMask(now)..state = const MaskState(queued: [0, 0]);
    final book = AlarmBook(c)..start();
    await t.pumpAndSettle();
    expect(c.state.slots, times.take(3).toList());
    c.setAuto(c.autoLink);
    await t.pumpAndSettle();
    c.state = MaskState(
      alarm: times[1],
      queued: [times[2], 0],
      clock: epoch(now),
      synced: true,
      zone: now.timeZoneOffset.inMinutes,
    );
    c.setAuto(c.autoLink);
    await t.pumpAndSettle();
    expect(c.state.slots, times.sublist(1, 4));
    expect(book.alarms, hasLength(6));
    book.dispose();
    c.dispose();
  });

  testWidgets('unarmed drags and switch interaction never remove an alarm', (
    t,
  ) async {
    populate(1);
    await open(t, 390);
    final gesture = await swipe(t, '07:00', 50);
    await t.pump(const Duration(seconds: 4));
    await gesture.up();
    await t.pumpAndSettle();
    await t.drag(find.byType(Switch).first, const Offset(-40, 0));
    await t.pumpAndSettle();
    final toggle = await t.startGesture(t.getCenter(find.byType(Switch).first));
    await toggle.moveBy(const Offset(86, 0));
    await t.pump(const Duration(seconds: 4));
    await toggle.up();
    await t.pumpAndSettle();
    expect(data['alarms'], hasLength(1));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'delete panel follows the right drag and matches tall alarm corners',
    (t) async {
      populate(1, mask: true);
      await open(t, 390);
      final label = find.text('07:00');
      final row = find
          .ancestor(of: label, matching: find.byType(Material))
          .first;
      final card = t.getRect(row);
      final shape = t.widget<Material>(row).borderRadius;
      final panel = find.byKey(const ValueKey('delete-panel'));
      expect(panel, findsNothing);
      final g = await swipe(t, '07:00', 46);
      void verify(double distance) {
        final rect = t.getRect(panel);
        final moved = t.getRect(row);
        expect(rect.left, closeTo(card.left, .01));
        expect(rect.top, closeTo(moved.top, .01));
        expect(rect.bottom, closeTo(moved.bottom, .01));
        expect(rect.width, closeTo(distance, .01));
        expect(rect.right + 6, closeTo(moved.left, .01));
        final paint =
            t.widget<AnimatedContainer>(panel).decoration as BoxDecoration;
        expect(paint.borderRadius, shape);
      }

      verify(40);
      await g.moveBy(const Offset(38, 0));
      await t.pump();
      verify(78);
      await g.moveBy(const Offset(74, 0));
      await t.pump();
      verify(card.height);
      await g.moveBy(const Offset(-47, 0));
      await t.pump();
      verify(105);
      await g.up();
      await t.pumpAndSettle();
      expect(panel, findsNothing);
      expect(t.getRect(row), card);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a normal alarm stops sliding at a square and follows the finger back',
    (t) async {
      populate(2);
      await open(t, 390);
      final time = find.text('07:01');
      final row = find
          .ancestor(of: time, matching: find.byType(Material))
          .first;
      final card = t.getRect(row);
      final gesture = await swipe(t, '07:01', 210);
      final panel = find.byKey(const ValueKey('delete-panel'));
      expect(t.getSize(panel), Size.square(card.height));
      expect(t.getRect(row).left, closeTo(card.left + card.height + 6, .01));
      await gesture.moveBy(const Offset(-70, 0));
      await t.pump();
      expect(t.getSize(panel), Size.square(card.height));
      await gesture.moveBy(const Offset(-90, 0));
      await t.pump();
      expect(t.getSize(panel).width, closeTo(44, .01));
      await gesture.up();
      await t.pumpAndSettle();
      expect(data['alarms'], hasLength(2));
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('right drag deletes only the held alarm after 1.5 seconds', (
    t,
  ) async {
    populate(8);
    await open(t, 390);
    final gesture = await swipe(t, '07:01', 105);
    expect(find.bySemanticsLabel('按住 1.5 秒刪除，放開取消'), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
    await t.pump(const Duration(milliseconds: 540));
    expect(
      t
          .widget<CircularProgressIndicator>(
            find.byType(CircularProgressIndicator),
          )
          .value,
      closeTo(.5, .01),
    );
    await t.pump(const Duration(milliseconds: 749));
    expect(data['alarms'], hasLength(8));
    await t.pump(const Duration(milliseconds: 1));
    await t.pumpAndSettle();
    expect(data['alarms'], hasLength(7));
    expect(data['alarms']['a1'], isNull);
    expect(find.text('07:01'), findsNothing);
    await gesture.up();
    await t.pumpAndSettle();
    expect(data['alarms'], hasLength(7));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'release, drag back, swipe left and pointer cancellation never delete',
    (t) async {
      populate(2);
      await open(t, 320);
      var gesture = await swipe(t, '07:00', 90);
      await t.pump(const Duration(milliseconds: 1289));
      await gesture.up();
      await t.pumpAndSettle();
      gesture = await swipe(t, '07:00', 90);
      await gesture.moveBy(const Offset(-72, 0));
      await t.pump(const Duration(seconds: 4));
      await gesture.up();
      await t.pumpAndSettle();
      gesture = await swipe(t, '07:00', -45);
      await t.pump(const Duration(seconds: 4));
      await gesture.up();
      await t.pumpAndSettle();
      gesture = await swipe(t, '07:00', 100);
      await gesture.cancel();
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 4));
      expect(data['alarms'], hasLength(2));
      expect(find.byKey(const ValueKey('delete-panel')), findsNothing);
      await tap(t, find.text('07:00'));
      expect(find.text('編輯鬧鐘'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('leaving alarms cancels a hold even with animations disabled', (
    t,
  ) async {
    populate(1);
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await open(t, 390);
    final gesture = await swipe(t, '07:00', 112);
    await t.pump(const Duration(seconds: 1));
    expect(data['alarms'], hasLength(1));
    await t.tap(find.bySemanticsLabel('眼罩'), pointer: 88);
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 4));
    await gesture.up();
    expect(data['alarms'], hasLength(1));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'scrolling a long list keeps add available and cannot remove an alarm',
    (t) async {
      populate(80);
      await open(t, 390);
      expect(find.byType(Switch).evaluate().length, lessThan(80));
      await t.scrollUntilVisible(
        find.text('08:19'),
        390,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      expect(find.text('08:19'), findsOneWidget);
      expect(data['alarms'], hasLength(80));
      await tap(t, find.byTooltip('新增鬧鐘'));
      expect(find.text('儲存鬧鐘'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  test(
    'the phone keeps every time and refills the next free mask slot',
    () async {
      populate(6, mask: true);
      final c = TestMask(now)..state = const MaskState(queued: [0, 0]);
      final b = AlarmBook(c);
      await b.call('read');
      final all = b.targets;
      expect(all, hasLength(6));
      await b.sync();
      expect(c.state.slots, all.take(3).toList());
      expect(b.matches, isTrue);
      await b.change(b.alarms.first, remove: true);
      await Future<void>.delayed(Duration.zero);
      expect(b.alarms, hasLength(5));
      expect(c.state.slots, all.sublist(1, 4));
      expect(b.targets, all.skip(1).toList());
      b.dispose();
      c.dispose();
    },
  );

  testWidgets(
    'countdown and stable alarm cards include the next alarm exactly once',
    (t) async {
      data['alarms'] = {
        for (final mins in [120, 2, 0])
          '$mins': {
            ...Alarm(
              '$mins',
              hour: 7 + mins ~/ 60,
              minute: mins % 60,
              mask: mins == 0,
            ).json,
            'at': now
                .add(Duration(hours: 9, minutes: mins))
                .millisecondsSinceEpoch,
          },
      };
      await open(t, 390);
      expect(find.text('9 小時後響鈴'), findsOneWidget);
      expect(find.text('07:00'), findsOneWidget);
      expect(find.text('眼罩待同步，點此連接'), findsOneWidget);
      expect(find.byType(Switch), findsNWidgets(3));
      await tap(t, find.byType(Switch).first);
      expect(find.text('9 小時 2 分鐘後響鈴'), findsOneWidget);
      expect(find.text('眼罩待同步，點此連接'), findsNothing);
      expect(
        t.getCenter(find.text('07:00')).dy,
        lessThan(t.getCenter(find.text('07:02')).dy),
      );
      expect(t.widget<Switch>(find.byType(Switch).first).value, isFalse);
      await tap(t, find.text('07:02'));
      expect(find.text('編輯鬧鐘'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('system back returns to the default mask tab', (t) async {
    await open(t, 390);
    expect(find.text('新增鬧鐘'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byTooltip('眼罩設定'), findsOneWidget);
    expect(find.text('新增鬧鐘'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'snooze opens from the tile and cancelling leaves the draft intact',
    (t) async {
      await open(t, 390);
      await tap(t, find.text('新增鬧鐘'));
      await t.tap(find.text('貪睡'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 32));
      final start = t.getCenter(find.text('貪睡時間'));
      await t.pumpAndSettle();
      final end = t.getCenter(find.text('貪睡時間'));
      expect(start.dx, greaterThan(end.dx));
      expect(start.dy, greaterThan(end.dy));
      for (final n in [3, 5, 10, 15, 20, 30]) {
        expect(find.bySemanticsLabel('$n 分鐘'), findsOneWidget);
      }
      await t.tapAt(const Offset(12, 20));
      await t.pumpAndSettle();
      await tap(t, find.text('儲存鬧鐘'));
      expect((data['alarms'] as Json).values.single['snooze'], 5);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('default snooze works with larger type and reduced motion', (
    t,
  ) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await open(t, 360);
    await tap(t, find.bySemanticsLabel('設定'));
    await tap(t, find.text('基本設定'));
    await tap(t, find.text('貪睡時間'));
    await tap(t, find.bySemanticsLabel('15 分鐘'));
    expect(data['settings']['snooze'], 15);
    expect(data['alarms'], isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('page transitions handle rapid navigation and reduced motion', (
    t,
  ) async {
    await open(t, 390);
    await t.tap(find.bySemanticsLabel('設定'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    expect(find.text('基本設定'), findsOneWidget);
    expect(find.text('新增鬧鐘'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('眼罩'));
    await t.pumpAndSettle();
    expect(find.text('基本設定'), findsNothing);
    expect(find.text('新增鬧鐘'), findsNothing);
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('鬧鐘'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 16));
    expect(find.text('新增鬧鐘'), findsOneWidget);
    expect(find.byTooltip('眼罩設定'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'phone alarms save and toggle without BLE, weekdays and MP3 selection persist',
    (t) async {
      await open(t, 390);
      await tap(t, find.text('新增鬧鐘'));
      await tap(t, find.text('一'));
      await tap(t, find.text('系統鬧鐘'));
      await tap(t, find.text('Ocean.mp3').last);
      await tap(t, find.text('儲存鬧鐘'));
      expect(find.text('週一'), findsOneWidget);
      expect((data['alarms'] as Json).values.single['track'], 'abc');
      expect(find.text('07:00'), findsOneWidget);
      expect(writes, isEmpty);
      await tap(t, find.byType(Switch).first);
      expect(find.text('尚未啟用鬧鐘'), findsOneWidget);
      await tap(t, find.text('07:00'));
      await tap(t, find.byTooltip('刪除鬧鐘'));
      await tap(t, find.text('刪除'));
      expect(data['alarms'], isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'no silent empty alarm, offline mask-only is explicitly pending',
    (t) async {
      await open(t, 320);
      await tap(t, find.text('新增鬧鐘'));
      await tap(t, find.text('音樂喚醒'));
      await tap(t, find.text('眼罩喚醒'));
      await tap(t, find.text('儲存鬧鐘'));
      expect(find.textContaining('至少開啟'), findsOneWidget);
      await tap(t, find.text('眼罩喚醒'));
      await tap(t, find.text('先儲存，稍後連線'));
      expect(find.text('尚未完成設定'), findsOneWidget);
      expect(find.text('眼罩待同步，點此連接'), findsOneWidget);
      expect(writes, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('settings default and 12-hour preference reach a new alarm', (
    t,
  ) async {
    await open(t, 390);
    await tap(t, find.text('設定'));
    await tap(t, find.text('基本設定'));
    await tap(t, find.text('預設鈴聲'));
    await tap(t, find.text('Ocean.mp3').last);
    await tap(t, find.byType(SwitchListTile).last);
    await tap(t, find.byTooltip('關閉'));
    await tap(t, find.bySemanticsLabel('鬧鐘'));
    await tap(t, find.text('新增鬧鐘'));
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('上午 7:00'),
      ),
      findsOneWidget,
    );
    expect(find.text('Ocean'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'compact tiles keep a long song, preview volume and snooze editable',
    (t) async {
      const name = 'week1_q1_listening_morning_extended.mp3';
      data['tracks']['abc']['name'] = name;
      data['settings']['track'] = 'abc';
      await open(t, 320);
      await tap(t, find.text('新增鬧鐘'));
      final music = t.getCenter(find.text('音樂喚醒'));
      final mask = t.getCenter(find.text('眼罩喚醒'));
      final volume = t.getCenter(find.text('70%'));
      final snooze = t.getCenter(find.text('貪睡'));
      expect(mask.dy, music.dy);
      expect(mask.dx, greaterThan(music.dx));
      expect(snooze.dx, greaterThan(volume.dx));
      expect(volume.dy, greaterThan(music.dy));
      expect(find.byTooltip(name), findsOneWidget);
      expect(
        t.widget<Text>(find.text(name.replaceFirst('.mp3', ''))).overflow,
        TextOverflow.ellipsis,
      );
      await tap(t, find.byTooltip('試聽'));
      await t.drag(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Slider),
        ),
        const Offset(-24, 0),
      );
      await t.pumpAndSettle();
      expect(data['previewVolume'], lessThan(70));
      await tap(t, find.byTooltip('停止試聽'));
      await tap(t, find.text('貪睡'));
      await tap(t, find.bySemanticsLabel('10 分鐘'));
      expect(data['alarms'], isEmpty);
      await tap(t, find.text('儲存鬧鐘'));
      final row = (data['alarms'] as Json).values.single as Json;
      expect(row['snooze'], 10);
      expect(row['volume'], data['previewVolume']);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('toggle tiles and detail actions work independently', (t) async {
    await open(t, 390);
    await tap(t, find.text('新增鬧鐘'));
    expect(find.byType(Switch), findsNothing);
    final musicTile = find
        .ancestor(of: find.text('音樂喚醒'), matching: find.byType(Material))
        .first;
    await tap(t, find.text('眼罩喚醒'));
    await tap(t, musicTile);
    await tap(t, find.text('系統鬧鐘'));
    await tap(t, find.text('Ocean.mp3').last);
    await tap(t, find.text('儲存鬧鐘'));
    expect(find.textContaining('至少開啟'), findsOneWidget);
    await tap(t, find.text('音樂喚醒'));
    await tap(t, find.text('日出預覽'));
    await tap(t, find.byTooltip('關閉').last);
    await tap(t, find.text('儲存鬧鐘'));
    final row = (data['alarms'] as Json).values.single as Json;
    expect(row['music'], true);
    expect(row['track'], 'abc');
    expect(row['mask'], false);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('time wheels step across zero and save independently', (t) async {
    await open(t, 320);
    await tap(t, find.text('新增鬧鐘'));
    await t.tap(find.text('59'));
    await t.pumpAndSettle();
    await t.tap(find.text('08'));
    await t.pumpAndSettle();
    await tap(t, find.text('儲存鬧鐘'));
    final row = (data['alarms'] as Json).values.single as Json;
    expect(row['hour'], 8);
    expect(row['minute'], 59);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('adding an alarm opens a draft with no scheduling side effect', (
    t,
  ) async {
    await open(t, 390);
    expect(find.byType(Switch), findsNothing);
    await tap(t, find.text('新增鬧鐘'));
    expect(find.text('貪睡時間'), findsNothing);
    expect(data['alarms'], isEmpty);
    await tap(t, find.text('儲存鬧鐘'));
    final row = (data['alarms'] as Json).values.single as Json;
    expect(row['hour'], 7);
    expect(row['minute'], 0);
    expect(row['mask'], true);
    expect(row['music'], true);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('feedback replaces today rather than double counting', (t) async {
    await open(t, 360);
    await tap(t, find.text('設定'));
    await tap(t, find.text('起床回饋與比較'));
    await tap(t, find.text('4'));
    await tap(t, find.text('儲存今日回饋'));
    expect(data['settings']['trials'].length, 1);
    await tap(t, find.text('5'));
    await tap(t, find.text('更新今日回饋'));
    expect(data['settings']['trials'].length, 1);
    expect(data['settings']['trials'][0][2], 5);
    await t.pumpWidget(const SizedBox());
  });

  test('sleep state reports timer, lock, sunrise duration and removal', () {
    final s = MaskState.parse(
      jsonEncode({
        'v': 1,
        'd': [
          'off',
          46,
          3600,
          3,
          67,
          12,
          15,
          0,
          1200,
          160,
          100,
          true,
          true,
          false,
          true,
          1023,
          true,
          false,
          true,
          -1,
          1797495265,
          true,
          480,
          'phone',
          154488,
          true,
          0,
          false,
          6,
          0,
          0,
          1,
          10,
          1,
          1,
          0,
          1797495200,
          1,
          1797495300,
        ],
      }),
    );
    expect(s.lead.inMinutes, 17);
    expect(s.copy().sleep, [1, 10, 1, 1, 0, 1797495200, 1, 1797495300]);
    expect(s.enhanced, true);
    expect(const MaskState().enhanced, false);
  });

  testWidgets('two independent alarms and a managed mask target', (t) async {
    data['alarms'] = {
      'one': {
        ...Alarm('one', hour: 6).json,
        'at': now.add(const Duration(hours: 8)).millisecondsSinceEpoch,
      },
      'two': {
        ...Alarm('two', mask: true).json,
        'at': now.add(const Duration(hours: 9)).millisecondsSinceEpoch,
      },
    };
    final c = Control(clock: () => now);
    final book = AlarmBook(c)..start();
    await t.pumpAndSettle();
    expect(book.next!.id, 'one');
    expect(
      book.desired,
      now.add(const Duration(hours: 9)).millisecondsSinceEpoch ~/ 1000,
    );
    expect(book.syncStatus, contains('待同步'));
    await book.change(book.alarms.last, remove: true);
    await t.pumpAndSettle();
    expect(book.desired, 0);
    expect(book.next!.id, 'one');
    expect(writes, isEmpty);
    book.dispose();
    c.dispose();
  });
  test('same target after reboot only resyncs time', () async {
    final c = TestMask(now);
    final target = epoch(now) + 3600;
    c.state = MaskState(alarm: target);
    final b = AlarmBook(c)
      ..loaded = true
      ..alarms = [Alarm('a', mask: true, at: target * 1000)];
    data['alarms'] = {
      'a': {...b.alarms.first.json, 'at': target * 1000},
    };
    expect(b.maskReady(b.alarms.first), isFalse);
    await b.sync();
    expect(c.commands, ['T']);
    expect(b.maskReady(b.alarms.first), isTrue);
    b.dispose();
    c.dispose();
  });
  test(
    'offline cancellation clears only our own pending alarm on reconnect',
    () async {
      final c = TestMask(now)..linked = false;
      final target = epoch(now) + 3600;
      c.state = MaskState(alarm: target);
      final b = AlarmBook(c)
        ..loaded = true
        ..settings = {'device': 'C3', 'lastMask': target};
      await b.sync();
      expect(c.commands, isEmpty);
      c.linked = true;
      c.lastId = 'different';
      await b.sync();
      expect(c.commands, isEmpty);
      c.lastId = 'C3';
      await b.sync();
      expect(c.commands, ['H:0']);
      b.dispose();
      c.dispose();
    },
  );
  test('offline removal precedes clock sync after C3 reboot', () async {
    final c = TestMask(now);
    final target = epoch(now) + 180;
    c.state = MaskState(
      alarm: target,
      queued: const [0, 0],
      sleep: const [1, 0, 0, 0, 0, 0, 0, 0],
    );
    final b = AlarmBook(c)
      ..loaded = true
      ..settings = {'device': 'C3', 'lastMask': target};
    await b.sync();
    expect(c.commands, ['H:0', 'T']);
    expect(c.state.slots, isEmpty);
    b.dispose();
    c.dispose();
  });

  test('next alarm never overwrites a running sunrise', () async {
    final c = TestMask(now);
    c.state = MaskState(alarm: epoch(now) + 120, running: true);
    final b = AlarmBook(c)
      ..loaded = true
      ..alarms = [Alarm('b', mask: true, at: (epoch(now) + 3600) * 1000)];
    await b.sync();
    expect(c.commands, isEmpty);
    b.dispose();
    c.dispose();
  });
  test('import exposes errors, cancellation and successful retry with unknown duration', () async {
    final c = TestMask(now);
    final b = AlarmBook(c);
    var attempt = 0;
    messenger.setMockMethodCallHandler(AlarmBook.channel, (call) async {
      if (++attempt == 1) {
        throw PlatformException(code: 'import', message: '找不到音軌');
      }
      if (attempt == 2) return null;
      data['tracks']['new'] = {'name': '音樂.mp4', 'ms': 0};
      data['importedId'] = 'new';
      return jsonEncode(data);
    });
    await b.importMusic();
    expect(b.importNote, '找不到音軌');
    expect(b.importing, false);
    await b.importMusic();
    expect(b.importNote, '已取消選檔');
    await b.importMusic();
    expect(b.importNote, contains('音樂.mp4'));
    expect(b.tracks['new']['ms'], 0);
    b.dispose();
    c.dispose();
  });
  test('snooze does not replace a repeating alarm', () {
    final alarm = Alarm('a', days: 31, at: 100000, snoozeAt: 50000);
    expect(alarm.upcoming, 50000);
    expect(alarm.repeat, '週一至週五');
    alarm.snoozeAt = 110000;
    expect(alarm.upcoming, 100000);
  });
}
