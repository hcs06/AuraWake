import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;

import 'art.dart';
import 'components.dart';
import 'controller.dart';
import 'devices.dart';
import 'protocol.dart';
import 'wake_sheet.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Outfit',
    ], await rootBundle.loadString('assets/OFL.txt'));
  });
  runApp(const AuraApp());
}

class AuraApp extends StatefulWidget {
  const AuraApp({super.key, this.control});
  final Control? control;
  @override
  State<AuraApp> createState() => _AuraAppState();
}

class _AuraAppState extends State<AuraApp> with WidgetsBindingObserver {
  final messenger = GlobalKey<ScaffoldMessengerState>();
  late final c = widget.control ?? Control();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    c.message = (text) {
      messenger.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
        );
    };
    c.init();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.resumed) {
      c.foreground(state == AppLifecycleState.resumed);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: Brightness.dark,
        ).copyWith(
          surface: sheet,
          onSurface: ink,
          primary: accent,
          onPrimary: base,
          shadow: Colors.transparent,
          surfaceTint: Colors.transparent,
          outline: Colors.transparent,
          outlineVariant: Colors.transparent,
        );
    return MaterialApp(
      title: 'AuraWake',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: messenger,
      locale: const Locale('zh', 'TW'),
      supportedLocales: const [Locale('zh', 'TW')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: scheme,
        scaffoldBackgroundColor: base,
        shadowColor: Colors.transparent,
        splashFactory: NoSplash.splashFactory,
        tooltipTheme: TooltipThemeData(
          decoration: BoxDecoration(
            color: ink,
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: type(14, color: base),
        ),
        bottomSheetTheme: const BottomSheetThemeData(
          elevation: 0,
          modalElevation: 0,
          shadowColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
        ),
        highlightColor: Colors.white.withValues(alpha: .04),
        switchTheme: SwitchThemeData(
          trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
          trackOutlineWidth: const WidgetStatePropertyAll(0),
          thumbColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? base : ink,
          ),
          trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? accent
                : const Color(0xff50505a),
          ),
        ),
        snackBarTheme: SnackBarThemeData(
          elevation: 0,
          backgroundColor: ink,
          contentTextStyle: type(16, color: base),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ),
      home: Dashboard(c),
    );
  }
}

class Dashboard extends StatefulWidget {
  const Dashboard(this.c, {super.key});
  final Control c;
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  final preview = ValueNotifier<MaskState?>(null);
  @override
  void dispose() {
    preview.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: base,
      ),
      child: Scaffold(
        body: SafeArea(
          child: ListenableBuilder(
            listenable: c,
            builder: (context, _) => LayoutBuilder(
              builder: (context, b) {
                final wide = b.maxWidth >= 720;
                final small = b.maxHeight < 798;
                final inset = b.maxWidth < 360 ? 17.0 : 22.0;
                final width = wide
                    ? math.min(300.0, b.maxWidth * .38)
                    : math
                          .min(b.maxWidth * .805, b.maxHeight * .398)
                          .clamp(195.0, 331.0);
                final scale = MediaQuery.textScalerOf(context).scale(16);
                final header = Row(
                  children: [
                    const SunriseMark(width: 30),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'AuraWake',
                            style: type(
                              26,
                              weight: FontWeight.w500,
                              spacing: -.9,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (c.demo)
                      Padding(
                        padding: const EdgeInsets.only(left: 6, right: 12),
                        child: Text(
                          '展示模式',
                          style: type(
                            14,
                            color: secondary,
                            weight: FontWeight.w500,
                          ),
                        ),
                      ),
                    CircleAction(
                      CupertinoIcons.gear_alt,
                      '裝置設定',
                      () => showPanel<void>(context, SettingsSheet(c)),
                    ),
                  ],
                );
                final hero = Column(
                  children: [
                    header,
                    SizedBox(height: small ? 6 : 12),
                    ValueListenableBuilder<MaskState?>(
                      valueListenable: preview,
                      builder: (context, draft, _) {
                        final canPreview =
                            c.online &&
                            c.state.canLight &&
                            c.state.lit &&
                            draft?.mode == c.state.mode;
                        return MaskStudio(
                          !c.online
                              ? const MaskState()
                              : canPreview
                              ? draft!
                              : c.state,
                          width: width,
                        );
                      },
                    ),
                    SizedBox(height: small ? 2 : 8),
                    DeviceButton(c),
                    if (!c.demo &&
                        !c.online &&
                        !c.connecting &&
                        c.problem != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          c.problem!,
                          style: type(15, color: secondary),
                          textAlign: TextAlign.center,
                        ),
                      ),
                  ],
                );
                final controls = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    WakeCard(c),
                    SizedBox(height: small ? 16 : 18),
                    LampControls(c, preview, compact: small || scale > 20),
                  ],
                );
                return SingleChildScrollView(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: wide ? 960 : 525),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          inset,
                          small ? 8 : 13,
                          inset,
                          18,
                        ),
                        child: wide
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: hero),
                                  const SizedBox(width: 26),
                                  Expanded(child: controls),
                                ],
                              )
                            : Column(
                                children: [
                                  hero,
                                  SizedBox(height: small ? 18 : 24),
                                  controls,
                                ],
                              ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class DeviceButton extends StatelessWidget {
  const DeviceButton(this.c, {super.key});
  final Control c;
  @override
  Widget build(BuildContext context) {
    final status = c.linked
        ? (c.state.worn ? '已連線 · 已配戴' : '已連線 · 未配戴')
        : c.connecting
        ? '連接中'
        : c.demo && !c.online
        ? '恢復模擬連線'
        : '連接眼罩';
    return Material(
      color: panel,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          if (c.demo && !c.online) {
            c.simulateLink(true);
            return;
          }
          devicesPanel(context, c, scan: !c.linked && !c.connecting);
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(17, 14, 14, 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (c.connecting)
                const SizedBox.square(
                  dimension: 17,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(
                  c.linked
                      ? Icons.bluetooth_connected_rounded
                      : Icons.bluetooth_rounded,
                  color: c.linked ? const Color(0xff96e0c3) : accent,
                  size: 20,
                ),
              const SizedBox(width: 7),
              Flexible(child: Text(status, style: type(15))),
              const SizedBox(width: 7),
              const Icon(
                CupertinoIcons.chevron_right,
                size: 14,
                color: secondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class WakeCard extends StatelessWidget {
  const WakeCard(this.c, {super.key});
  final Control c;
  @override
  Widget build(BuildContext context) {
    final enabled = c.scheduled;
    final s = c.state;
    final target = s.target ?? c.selection;
    final status = !c.online
        ? '尚未連線'
        : c.linked && !s.synced
        ? '需要校時'
        : s.running
        ? '喚醒中'
        : !enabled
        ? '已關閉'
        : target.day == c.now().day
        ? '今天'
        : '明天';
    Future<void> edit() => c.online
        ? showPanel<void>(context, WakeSheet(c))
        : devicesPanel(context, c);
    return Material(
      color: peach,
      borderRadius: BorderRadius.circular(28),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: Dawn(compact: true, enabled: enabled),
            ),
          ),
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: edit,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 13, 13, 17),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '日出喚醒',
                                  style: type(
                                    18,
                                    color: nightInk,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  status,
                                  style: type(
                                    15,
                                    color: const Color(0xff56404b),
                                  ),
                                ),
                                const SizedBox(width: 3),
                                const Icon(
                                  CupertinoIcons.chevron_right,
                                  color: nightInk,
                                  size: 14,
                                ),
                              ],
                            ),
                          ),
                        ),
                        Semantics(
                          label: '啟用日出喚醒',
                          child: Switch(
                            activeTrackColor: nightInk,
                            activeThumbColor: peach,
                            inactiveTrackColor: const Color(0xff87819f),
                            inactiveThumbColor: ink,
                            value: enabled,
                            onChanged: c.online && !c.busy
                                ? (on) async {
                                    if (on) {
                                      await edit();
                                    } else {
                                      await c.cancel();
                                    }
                                  }
                                : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 11),
                    FractionallySizedBox(
                      widthFactor: .56,
                      alignment: Alignment.centerLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: WakeDigits(
                          time: c.online ? target : null,
                          size: 65,
                          enabled: enabled,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class WakeDigits extends StatelessWidget {
  const WakeDigits({
    super.key,
    required this.time,
    required this.size,
    required this.enabled,
  });
  final DateTime? time;
  final double size;
  final bool enabled;
  @override
  Widget build(BuildContext context) {
    final color = enabled ? nightInk : const Color(0xff4e4b61);
    final digits = number(size, color: color).copyWith(letterSpacing: 0);
    final point = MediaQuery.textScalerOf(context).scale(size);
    return Semantics(
      label: time == null ? '尚未連線' : hhmm(time!),
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(time == null ? '– –' : two(time!.hour), style: digits),
          TimeSeparator(point, color: color),
          Text(time == null ? '– –' : two(time!.minute), style: digits),
        ],
      ),
    );
  }
}

class LampControls extends StatelessWidget {
  const LampControls(this.c, this.preview, {super.key, required this.compact});
  final Control c;
  final ValueNotifier<MaskState?> preview;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final s = c.state;
    final on = c.online && s.lit;
    final ready = c.canControl && on;
    final wake = s.mode == Light.wake;
    final gap = compact ? 12.0 : 20.0;
    final mood = s.mode == Light.mood;
    final hue = s.mode == Light.mood ? shades[s.palette] : accent;
    final power = IconButton(
      tooltip: on ? '關閉燈光' : '開啟燈光',
      onPressed: c.busy || !c.online || (!s.canLight && !on)
          ? null
          : () => c.mode(on ? Light.off : c.lastLight),
      style: IconButton.styleFrom(
        minimumSize: Size.square(compact ? 52 : 58),
        foregroundColor: on ? base : ink,
        backgroundColor: on ? warm : panel,
        disabledBackgroundColor: panel,
        disabledForegroundColor: secondary,
      ),
      icon: const Icon(CupertinoIcons.power, size: 25),
    );
    if (!c.online || !s.canLight) {
      final hint = !c.online
          ? '尚未連線'
          : !s.sensor
          ? '感測器異常'
          : s.worn
          ? '眼罩待機中'
          : '尚未配戴';
      return Surface(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(hint, style: type(18)),
                    const SizedBox(height: 6),
                    TextButton.icon(
                      onPressed: c.demo
                          ? () {
                              c.simulateLink(true);
                              c.wear(true);
                            }
                          : !c.online
                          ? () => devicesPanel(context, c, scan: true)
                          : () => showPanel<void>(context, Diagnostics(c)),
                      icon: const Icon(CupertinoIcons.eye),
                      label: Text(
                        c.demo
                            ? (c.online ? '模擬戴上眼罩' : '恢復模擬連線')
                            : c.online
                            ? '查看配戴狀態'
                            : '搜尋眼罩',
                      ),
                    ),
                  ],
                ),
              ),
              power,
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (!wake)
              for (final mode in [Light.eye, Light.mood]) ...[
                Expanded(
                  child: ModeButton(
                    mode,
                    selected: s.mode == mode,
                    compact: compact,
                    hue: mode == Light.eye ? accent : shades[s.palette],
                    tap: c.canControl && !s.running
                        ? () {
                            if (s.mode != mode) c.mode(mode);
                          }
                        : null,
                  ),
                ),
                SizedBox(width: compact ? 8 : 12),
              ]
            else ...[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text('日出漸亮', style: type(18))),
                        Text(
                          '${(s.progress * 100).round()}%',
                          style: number(19, color: accent),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    LinearProgressIndicator(
                      value: s.progress.clamp(0, 1),
                      borderRadius: BorderRadius.circular(8),
                      minHeight: 8,
                      color: accent,
                      backgroundColor: panel,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 20),
            ],
            power,
          ],
        ),
        if (on) ...[
          SizedBox(height: mood ? 14 : gap + 3),
          LightSlider(
            title: '亮度',
            value: s.effectiveBrightness,
            low: C3Contract.minBrightness,
            high: C3Contract.maxBrightness(s.mode),
            icon: CupertinoIcons.sun_max,
            commit: c.brightness,
            enabled: ready,
            hue: hue,
            preview: (v) =>
                preview.value = v == null ? null : s.copy(brightness: v),
          ),
          SizedBox(height: mood ? 5 : gap * .65),
          Text(
            s.mode == Light.eye
                ? '舒適光範圍 7–45%；上限由 C3 限制'
                : s.mode == Light.mood
                ? '心情光範圍 7–80%；上限由 C3 限制'
                : '喚醒主亮度範圍 7–100%',
            style: type(12, color: secondary),
          ),
          if (s.mode == Light.eye)
            LightSlider(
              title: '色溫',
              value: s.kelvin,
              low: 2700,
              high: 5000,
              step: 50,
              icon: CupertinoIcons.thermometer,
              commit: c.kelvin,
              enabled: ready,
              hue: accent,
              spectrum: kelvins,
              preview: (v) =>
                  preview.value = v == null ? null : s.copy(kelvin: v),
            ),
          if (s.mode == Light.mood) ...[
            LightSlider(
              title: '顏色深淺',
              value: s.shade,
              low: 0,
              high: 100,
              icon: CupertinoIcons.drop,
              commit: c.shade,
              enabled: ready,
              hue: hue,
              spectrum: [const Color(0xffe5ddfa), hue],
              preview: (v) =>
                  preview.value = v == null ? null : s.copy(shade: v),
            ),
            const SizedBox(height: 5),
            LayoutBuilder(
              builder: (context, b) {
                final stacked =
                    b.maxWidth < 312 ||
                    MediaQuery.textScalerOf(context).scale(16) > 20;
                final colors = Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    for (int i = 0; i < shades.length; i++)
                      Semantics(
                        selected: s.palette == i,
                        child: IconButton(
                          tooltip: shadeNames[i],
                          onPressed: ready ? () => c.palette(i) : null,
                          style: IconButton.styleFrom(
                            minimumSize: const Size.square(48),
                            padding: const EdgeInsets.all(2),
                          ),
                          icon: AnimatedContainer(
                            duration: motion(context),
                            curve: easing,
                            width: stacked ? 38 : 36,
                            height: stacked ? 38 : 36,
                            decoration: BoxDecoration(
                              color: shades[i],
                              shape: BoxShape.circle,
                            ),
                            child: s.palette == i
                                ? const Icon(
                                    Icons.check_rounded,
                                    color: base,
                                    size: 23,
                                  )
                                : null,
                          ),
                        ),
                      ),
                  ],
                );
                final effects = EffectChoice(
                  breathing: s.breath,
                  onChange: ready ? c.breath : null,
                  inline: !stacked,
                );
                if (stacked) return Column(children: [colors, space, effects]);
                return Row(
                  children: [
                    Expanded(child: colors),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: (b.maxWidth * .38).clamp(110.0, b.maxWidth - 202),
                      child: effects,
                    ),
                  ],
                );
              },
            ),
            if (s.breath) ...[
              const SizedBox(height:10),
              Text('呼吸週期  ·  ${s.period} 秒  ·  ${(1/s.period).toStringAsFixed(3)} Hz',style:type(16)),
              if(s.period==4) const Text('目前眼罩固定 4 秒，更新 C3 韌體後即可調整')
              else Wrap(spacing:8,children:[for(final n in [6,10,15])
                ChoiceChip(label:Text('$n 秒'),selected:s.period==n,onSelected:ready ? (_)=>c.setPeriod(n) : null)]),
            ],
          ],
        ] else
          Padding(
            padding: EdgeInsets.only(top: gap + 8),
            child: Text(
              '燈光已關閉',
              textAlign: TextAlign.center,
              style: type(16, color: secondary),
            ),
          ),
      ],
    );
  }
}

class ModeButton extends StatelessWidget {
  const ModeButton(
    this.mode, {
    super.key,
    required this.selected,
    required this.compact,
    required this.hue,
    required this.tap,
  });
  final Light mode;
  final bool selected, compact;
  final Color hue;
  final VoidCallback? tap;
  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(21);
    final mood = mode == Light.mood;
    return Semantics(
      selected: selected,
      button: true,
      child: AnimatedContainer(
        duration: motion(context),
        curve: easing,
        decoration: BoxDecoration(
          color: selected ? hue : panel,
          borderRadius: radius,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: tap,
            borderRadius: radius,
            child: SizedBox(
              height: compact ? 52 : 58,
              child: LayoutBuilder(
                builder: (context, b) {
                  final slim = b.maxWidth < 116;
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      LightSymbol(
                        mood,
                        color: selected ? nightInk : accent,
                        selected: selected,
                        size: slim ? 22 : 26,
                      ),
                      SizedBox(width: slim ? 6 : 10),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            mood ? '心情光' : '舒適光',
                            style: type(
                              17,
                              color: selected ? nightInk : ink,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
