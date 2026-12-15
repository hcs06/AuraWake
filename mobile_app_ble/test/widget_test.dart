import 'package:aurawake/art.dart';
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
    return c;
  }

  testWidgets(
    'each mode uses C3 brightness limits including external 100 percent',
    (t) async {
      final c = await open(t, const Size(390, 844));
      var slider = t.widget<Slider>(find.byType(Slider).first);
      expect(slider.min, 7);
      expect(slider.max, 45);
      await t.tap(find.text('心情光'));
      await t.pumpAndSettle();
      slider = t.widget<Slider>(find.byType(Slider).first);
      expect(slider.max, 80);
      c.sim.state = c.state.copy(brightness: 100);
      c.setAuto(c.autoLink); // 收到外部狀態更新後重建畫面。
      await t.pumpAndSettle();
      slider = t.widget<Slider>(find.byType(Slider).first);
      expect(slider.value, 80);
      expect(c.state.brightness, 100);
      await t.tap(find.text('舒適光'));
      await t.pumpAndSettle();
      slider = t.widget<Slider>(find.byType(Slider).first);
      expect(slider.value, 45);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('home, controls, editor, preview and settings', (t) async {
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
    expect(c.scheduled, true);
    await t.tap(find.byTooltip('開啟燈光'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('日出喚醒'));
    await t.tap(find.text('日出喚醒'));
    await t.pumpAndSettle();
    expect(find.text('明天起床'), findsOneWidget);
    expect(find.text('06:40'), findsOneWidget);
    await t.tap(find.text('預覽 15 秒'));
    await t.pump();
    await t.pump(const Duration(seconds: 5));
    expect(find.text('停止預覽'), findsOneWidget);
    await t.tap(find.text('停止預覽'));
    await t.pumpAndSettle();
    await t.tap(find.text('取消這次喚醒'));
    await t.pumpAndSettle();
    expect(c.scheduled, false);
    await t.tap(find.byType(Switch).first);
    await t.pumpAndSettle();
    await t.tap(find.text('儲存展示時間'));
    await t.pumpAndSettle();
    expect(c.scheduled, true);
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('裝置設定'));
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
  });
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
    'a color temperature drag previews on the product before commit',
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
      expect(c.state.kelvin, 3200);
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
      await t.tap(find.text('日出喚醒'));
      await t.pumpAndSettle();
      await t.tap(find.text('預覽 15 秒'));
      await t.pump();
      await t.pump(const Duration(seconds: 16));
      expect(find.text('重播'), findsOneWidget);
      expect(c.state.mode, Light.eye);
      expect(c.state.alarm, original);
      expect(find.textContaining('15 秒預覽只在手機畫面播放'), findsOneWidget);
      final dial = find.byType(CupertinoPicker);
      expect(dial, findsNWidgets(2));
      await t.drag(dial.last, const Offset(0, -80));
      await t.pumpAndSettle();
      expect(c.state.alarm, original);
      final selected =
          t.widget<CupertinoPicker>(dial.last).scrollController!.selectedItem %
          60;
      expect(selected, isNot(0));
      await t.tap(find.text('儲存展示時間'));
      await t.pumpAndSettle();
      expect(c.state.target!.minute, selected);
      expect(c.state.target!.hour, 7);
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
      expect(c.scheduled, isTrue);
      await t.tap(find.byTooltip('開啟燈光'));
      await t.pumpAndSettle();
      expect(find.byType(Slider), findsNWidgets(2));
      c.wear(false);
      await t.pumpAndSettle();
      expect(find.byType(Slider), findsNothing);
      expect(c.scheduled, isTrue);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a fade across midnight shows the day of each milestone', (
    t,
  ) async {
    final c = await open(t, const Size(390, 844));
    expect(await c.schedule(0, 10), isTrue);
    await t.pumpAndSettle();
    await t.tap(find.text('日出喚醒'));
    await t.pumpAndSettle();
    expect(find.text('今天 23:50'), findsOneWidget);
    expect(find.text('明天 00:05'), findsOneWidget);
    expect(find.text('明天 00:10'), findsOneWidget);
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
    await t.tap(find.text('日出喚醒'));
    await t.pumpAndSettle();
    inspect();
    await t.tap(find.byTooltip('關閉'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('裝置設定'));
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
      await t.ensureVisible(find.text('日出喚醒'));
      await t.tap(find.text('日出喚醒'));
      await t.pumpAndSettle();
      expect(find.text('儲存展示時間'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  }
}
