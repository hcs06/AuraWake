import 'package:aurawake/art.dart';
import 'package:aurawake/wake_sheet.dart';
import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:aurawake/controller.dart';
import 'package:aurawake/main.dart';
import 'package:aurawake/protocol.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const channel = MethodChannel('aurawake/device');
final messenger =
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('mask preview uses matching shade endpoints and cosine envelope', () {
    for (var p=0;p<4;p++) {
      expect(moodBands[p].first,moodTint(p,24));
      expect(moodBands[p].last,moodTint(p,100));
    }
    expect(moodTint(2,50), const Color(0xffff911c));
    expect(moodTint(3,100), const Color(0xff7d96af));
    expect(pulseScale(0),1);
    expect(pulseScale(.5),closeTo(.65,.0001));
    expect(pulseScale(1),closeTo(.30,.0001));
  });
  setUp(() {
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'permission' ? false : null,
    );
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });
  Future<Control> open(WidgetTester t, Size size, {double scale = 1}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
      t.platformDispatcher.clearTextScaleFactorTestValue();
    });
    final c = Control(clock: () => DateTime(2026, 12, 12, 22));
    await t.pumpWidget(AuraApp(control: c));

    await t.pumpAndSettle();
    expect(find.byTooltip('眼罩設定'), findsOneWidget);
    return c;
  }

  testWidgets(
    'each mode uses C3 brightness limits including external 100 percent',
    (t) async {
      final c = await open(t, const Size(390, 844));
      var slider = t.widget<Slider>(find.byType(Slider).first);
      expect(slider.min, 7);
      expect(slider.max, 100);
      expect(t.widget<Slider>(find.byType(Slider).last).min, 2700);
      await t.tap(find.text('心情光'));
      await t.pumpAndSettle();
      slider = t.widget<Slider>(find.byType(Slider).first);
      expect(slider.max, 100);
      expect(t.widget<Slider>(find.byType(Slider).last).min, 24);
      c.sim.state = c.state.copy(brightness: 100);
      c.setAuto(c.autoLink); // 收到外部狀態更新後重建畫面。
      await t.pumpAndSettle();
      slider = t.widget<Slider>(find.byType(Slider).first);
      expect(slider.value, 100);
      expect(c.state.brightness, 100);
      await t.tap(find.text('舒適光'));
      await t.pumpAndSettle();
      slider = t.widget<Slider>(find.byType(Slider).first);
      expect(slider.value, 100);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'mask controls and device settings never create a separate wake schedule',
    (t) async {
      final c = await open(t, const Size(390, 844));
      await t.tap(find.text('心情光'));
      await t.pumpAndSettle();
      expect(c.state.mode, Light.mood);
      await t.ensureVisible(find.byTooltip('綠色'));
      await t.tap(find.byTooltip('綠色'));
      await t.pumpAndSettle();
      expect(c.state.palette, 1);
      await t.ensureVisible(find.text('呼吸'));
      await t.pumpAndSettle();
      await t.tap(find.text('呼吸'));
      await t.pump(const Duration(milliseconds: 420));
      expect(c.state.breath, true);
      await t.tap(find.text('恆亮'));
      await t.pumpAndSettle();
      await t.drag(find.byType(Slider).first, const Offset(80, 0));
      await t.pumpAndSettle();
      expect(c.state.brightness, greaterThan(35));
      await t.ensureVisible(find.text('舒適光'));
      await t.tap(find.text('舒適光'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('關閉燈光'));
      await t.pumpAndSettle();
      expect(c.state.lit, false);
      expect(c.scheduled, false);
      await t.tap(find.byTooltip('開啟燈光'));
      await t.pumpAndSettle();
      expect(find.text('日出喚醒'), findsNothing);
      await t.tap(find.byTooltip('眼罩設定'));
      await t.pumpAndSettle();
      await t.tap(find.byType(Switch).last);
      await t.pumpAndSettle();
      expect(c.state.worn, false);
      await t.tap(find.byTooltip('關閉'));
      await t.pumpAndSettle();
      expect(find.text('模擬戴上眼罩'), findsOneWidget);
      await t.tap(find.text('模擬戴上眼罩'));
      await t.pumpAndSettle();
      expect(c.state.worn, true);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('denying bluetooth retains demo', (t) async {
    final c = await open(t, const Size(360, 740));
    await t.tap(find.text('連接眼罩'));
    await t.pumpAndSettle();
    expect(find.text('開啟系統設定'), findsOneWidget);
    expect(c.demo, true);
    await t.tap(find.text('繼續展示模式'));
    await t.pumpAndSettle();
    expect(find.text('展示模式'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'temperature changes before release and keeps the final value',
    (t) async {
      final c = await open(t, const Size(412, 915));
      final slider = find.byType(Slider).last;
      await t.ensureVisible(slider);
      final bounds = t.getRect(slider);
      final finger = await t.startGesture(
        Offset(bounds.left + 76, bounds.center.dy),
      );
      await finger.moveBy(const Offset(175, 0));
      await t.pump(const Duration(milliseconds: 250));
      final preview = t
          .widget<MaskStudio>(find.byType(MaskStudio))
          .state
          .kelvin;
      expect(preview, greaterThan(3200));
      expect(c.state.kelvin, preview);
      await finger.up();
      await t.pumpAndSettle();
      expect(c.state.kelvin, preview);
      expect(c.state.kelvin % 50, 0);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'preview is local and time wheel edits are saved only on confirmation',
    (t) async {
      final c = await open(t, const Size(390, 844));
      final original = c.state.alarm;
      await t.tap(find.bySemanticsLabel('鬧鐘'));
      await t.pumpAndSettle();
      await t.tap(find.text('新增鬧鐘'));
      await t.pumpAndSettle();
      final dial = find.byType(CupertinoPicker);
      expect(dial, findsNWidgets(2));
      await t.drag(dial.last, const Offset(0, -80));
      await t.pumpAndSettle();
      expect(c.state.alarm, original);
      final selected =
          t.widget<CupertinoPicker>(dial.last).scrollController!.selectedItem %
          60;
      expect(selected, isNot(0));
      await t.ensureVisible(find.textContaining('漸亮'));
      await t.pumpAndSettle();
      await t.tap(find.textContaining('漸亮'));
      await t.pumpAndSettle();
      await t.tap(find.text('預覽 15 秒'));
      await t.pump();
      await t.pump(const Duration(seconds: 16));
      expect(find.text('重播'), findsOneWidget);
      expect(c.state.alarm, original);
      expect(c.state.mode, Light.eye);
      expect(find.text('07:${two(selected)}'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'brightness tracks finger before release and flushes last move',
    (t) async {
      final c = await open(t, const Size(412, 915));
      final slider = find.byType(Slider).first;
      await t.ensureVisible(slider);
      final bounds = t.getRect(slider);
      final start = c.state.brightness;
      final finger = await t.startGesture(Offset(bounds.left+40,bounds.center.dy));
      await finger.moveBy(const Offset(60,0));
      await t.pump(const Duration(milliseconds:120));
      expect(c.state.brightness, lessThan(start));
      final mid = c.state.brightness;
      await finger.moveBy(const Offset(120,0));
      await finger.up();
      await t.pumpAndSettle();
      expect(c.state.brightness, greaterThan(mid));
      expect(t.widget<Slider>(slider).value, c.state.brightness.toDouble());
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'unworn and lost simulation link both remove interactive sliders',
    (t) async {
      final c = await open(t, const Size(360, 740));
      c.simulateLink(false);
      await t.pumpAndSettle();
      expect(find.byType(Slider), findsNothing);
      await t.tap(find.text('恢復模擬連線').first);
      await t.pumpAndSettle();
      expect(c.online, isTrue);
      expect(c.scheduled, isFalse);
      await t.tap(find.byTooltip('開啟燈光'));
      await t.pumpAndSettle();
      expect(find.byType(Slider), findsNWidgets(2));
      c.wear(false);
      await t.pumpAndSettle();
      expect(find.byType(Slider), findsNothing);
      expect(c.scheduled, isFalse);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a fade across midnight shows the day of each milestone', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SunrisePreview(DateTime(2026, 12, 13, 0, 10), hhmm),
        ),
      ),
    );
    expect(find.text('前一天 23:50'), findsOneWidget);
    final level = find.byKey(const Key('sunrise-preview-level'));
    final slider = t.widget<Slider>(level);
    expect([slider.min, slider.value, slider.max], [7, 10, 15]);
    await t.drag(level, const Offset(800, 0));
    await t.pumpAndSettle();
    expect(t.widget<Slider>(level).value, 15);
    expect(find.text('僅供預覽，未寫入眼罩'), findsOneWidget);
    expect(find.text('00:05'), findsOneWidget);
    expect(find.text('00:10'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'palette and both effects are visible without scrolling at 411x840',
    (t) async {
      await open(t, const Size(411, 840));
      await t.tap(find.text('心情光'));
      await t.pumpAndSettle();
      for (final control in [
        find.text('恆亮'),
        find.text('呼吸'),
        find.byTooltip('橙黃'),
      ]) {
        expect(t.getBottomRight(control).dy, lessThanOrEqualTo(840));
      }
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('flat controls have no outline, elevation, gradient or shadow', (
    t,
  ) async {
    await open(t, const Size(411, 840));
    void inspect() {
      final surfaces = t.widgetList<Material>(find.byType(Material));
      for (final surface in surfaces) {
        expect(surface.elevation, 0);
        if (surface.shape case final OutlinedBorder outline) {
          expect(outline.side.style, BorderStyle.none);
        }
      }
      for (final box in t.widgetList<DecoratedBox>(find.byType(DecoratedBox))) {
        if (box.decoration case final BoxDecoration paint) {
          expect(paint.gradient, isNull);
          expect(paint.boxShadow ?? [], isEmpty);
          expect(paint.border?.dimensions.horizontal ?? 0, 0);
        }
      }
      expect(find.byType(Divider), findsNothing);
    }

    inspect();
    await t.tap(find.text('心情光'));
    await t.pumpAndSettle();
    inspect();
    await t.tap(find.byTooltip('眼罩設定'));
    await t.pumpAndSettle();
    inspect();
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the active swatch has a check mark, independent of its hue', (
    t,
  ) async {
    final c = await open(t, const Size(390, 844));
    await t.tap(find.text('心情光'));
    await t.pumpAndSettle();
    for (int i = 0; i < shadeNames.length; i++) {
      final swatch = find.byTooltip(shadeNames[i]);
      await t.ensureVisible(swatch);
      await t.tap(swatch);
      await t.pumpAndSettle();
      expect(c.state.palette, i);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(
        find.descendant(of: swatch, matching: find.byIcon(Icons.check_rounded)),
        findsOneWidget,
      );
    }
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('select a breathing speed and keep it across mode changes', (t) async {
    final c = await open(t, const Size(390, 844));
    await t.tap(find.text('心情光'));
    await t.pumpAndSettle();
    expect(find.text('6 秒'), findsNothing);
    await t.tap(find.text('呼吸'));
    await t.pump();
    for (var frame = 0; frame < 8; frame++) {
      await t.pump(const Duration(milliseconds: 90));
    }
    expect(find.textContaining('Hz'), findsNothing);
    for (final seconds in [10, 15, 6]) {
      final chip = find.text('$seconds 秒');
      expect(chip, findsOneWidget);
      expect(t.getBottomRight(chip).dy, lessThan(t.getTopLeft(find.text('眼罩')).dy));
      await t.tap(chip);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(c.state.period, seconds);
      expect(c.state.breath, isTrue);
    }
    await t.tap(find.text('恆亮'));
    await t.pumpAndSettle();
    expect(c.state.breath, isFalse);
    expect(find.text('6 秒'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('legacy masks and larger type use the fixed breathing message', (t) async {
    final c = await open(t, const Size(320, 740), scale: 1.5);
    await t.ensureVisible(find.text('心情光'));
    await t.tap(find.text('心情光'));
    await t.pumpAndSettle();
    c.sim.state = c.state.copy(breath: true, period: 4);
    c.setAuto(c.autoLink);
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('固定為 4 秒'), findsOneWidget);
    expect(find.text('6 秒'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  for (final s in [
    const Size(320, 640),
    const Size(840, 420),
    const Size(410, 900),
  ]) {
    testWidgets('layout ${s.width} with scaled type', (t) async {
      final c = await open(t, s, scale: s.width == 410 ? 1.6 : 1);
      await t.ensureVisible(find.text('心情光'));
      await t.tap(find.text('心情光'));
      await t.pumpAndSettle();
      expect(c.state.mode, Light.mood);
      expect(find.text('日出喚醒'), findsNothing);
      await t.tap(find.bySemanticsLabel('鬧鐘'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('新增鬧鐘'));
      await t.pumpAndSettle();
      await t.tap(find.text('新增鬧鐘'));
      await t.pumpAndSettle();
      expect(find.text('允許通知'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  }
}
