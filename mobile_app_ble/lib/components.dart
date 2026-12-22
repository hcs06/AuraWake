import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import 'art.dart';

/// A zero-duration AnimatedSize can request a second layout during layout.
/// Remove it entirely when the user disables motion.
Widget resizeWithMotion(
  BuildContext context, {
  required Widget child,
  Alignment alignment = Alignment.center,
}) {
  final duration = motion(context);
  if (duration == Duration.zero) return child;
  return AnimatedSize(
    duration: duration,
    curve: easing,
    alignment: alignment,
    child: child,
  );
}

/// Fade between two meanings of the same control. Outgoing content cannot
/// be tapped or read by a screen reader while it leaves.
class MotionSwap extends StatelessWidget {
  const MotionSwap(
    this.state,
    this.child, {
    super.key,
    this.alignment = Alignment.center,
  });
  final Object? state;
  final Widget child;
  final Alignment alignment;
  @override
  Widget build(BuildContext context) {
    final duration = motion(context);
    if (duration == Duration.zero) return child;
    return AnimatedSize(
      alignment: alignment,
      curve: easing,
      duration: duration,
      child: AnimatedSwitcher(
        duration: duration,
        switchInCurve: easing,
        switchOutCurve: Curves.easeIn,
        layoutBuilder: (current, previous) => Stack(
          alignment: alignment,
          children: [
            for (final old in previous)
              ExcludeSemantics(child: IgnorePointer(child: old)),
            ?current,
          ],
        ),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween(begin: .965, end: 1.0).animate(animation),
            child: child,
          ),
        ),
        child: KeyedSubtree(key: ValueKey(state), child: child),
      ),
    );
  }
}

/// Listen without competing with the child's tap, drag or long press.
class PressFeedback extends StatefulWidget {
  const PressFeedback({super.key, required this.child, this.scale = .96});
  final Widget child;
  final double scale;
  @override
  State<PressFeedback> createState() => _PressFeedbackState();
}

class _PressFeedbackState extends State<PressFeedback>
    with SingleTickerProviderStateMixin {
  late final press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 85),
    reverseDuration: const Duration(milliseconds: 155),
  );
  int? pointer;

  void release(PointerEvent event) {
    if (!mounted || pointer != event.pointer) return;
    pointer = null;
    if (!press.isAnimating || event is PointerCancelEvent) press.reverse();
  }

  @override
  void dispose() {
    press.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Listener(
      onPointerDown: (event) {
        if (reduce || pointer != null) return;
        pointer = event.pointer;
        press.forward().then((_) {
          if (mounted && pointer == null) press.reverse();
        });
      },
      onPointerUp: release,
      onPointerCancel: release,
      child: ScaleTransition(
        scale: press
            .drive(CurveTween(curve: Curves.easeOut))
            .drive(Tween(begin: 1.0, end: reduce ? 1.0 : widget.scale)),
        child: widget.child,
      ),
    );
  }
}

class Surface extends StatelessWidget {
  const Surface({super.key, required this.child, this.radius = 24});
  final Widget child;
  final double radius;
  @override
  Widget build(BuildContext context) => Material(
    color: panel,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

class CircleAction extends StatelessWidget {
  const CircleAction(
    this.icon,
    this.hint,
    this.tap, {
    super.key,
    this.active = false,
    this.bare = false,
  });
  final IconData icon;
  final String hint;
  final VoidCallback? tap;
  final bool active, bare;
  @override
  Widget build(BuildContext context) => PressFeedback(
    scale: .90,
    child: IconButton(
      tooltip: hint,
      onPressed: tap,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(48),
        backgroundColor: active
            ? accent
            : bare
            ? base
            : panel,
        foregroundColor: active ? base : ink,
        disabledBackgroundColor: panel,
        disabledForegroundColor: secondary,
      ),
      icon: Icon(icon, size: 22),
    ),
  );
}

class ActionRow extends StatelessWidget {
  const ActionRow(
    this.icon,
    this.text, {
    super.key,
    this.onTap,
    this.detail,
    this.trailing,
    this.danger = false,
  });
  final IconData icon;
  final String text;
  final String? detail;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool danger;
  @override
  Widget build(BuildContext context) => PressFeedback(
    scale: onTap == null ? 1 : .98,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 18),
        child: Row(
          children: [
            Icon(
              icon,
              size: 22,
              color: danger ? const Color(0xffff9185) : accent,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    text,
                    style: type(
                      16,
                      color: danger ? const Color(0xffff9185) : ink,
                    ),
                  ),
                  if (detail != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        detail!,
                        style: type(
                          14,
                          color: secondary,
                          weight: FontWeight.w400,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            if (trailing != null)
              trailing!
            else if (onTap != null)
              const Icon(
                CupertinoIcons.chevron_right,
                color: secondary,
                size: 18,
              ),
          ],
        ),
      ),
    ),
  );
}

/// The selection indicator slides as one piece between the two light modes.
class EffectChoice extends StatelessWidget {
  const EffectChoice({
    super.key,
    required this.breathing,
    required this.onChange,
    required this.hue,
  });
  final bool breathing;
  final Color hue;
  final ValueChanged<bool>? onChange;

  @override
  Widget build(BuildContext context) {
    final duration = motion(context);
    return Material(
      color: panel,
      shape: const StadiumBorder(),
      child: Stack(
        children: [
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: AnimatedAlign(
                alignment: breathing
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                duration: duration,
                curve: easing,
                child: FractionallySizedBox(
                  widthFactor: .5,
                  heightFactor: 1,
                  child: AnimatedContainer(
                    duration: duration,
                    curve: easing,
                    decoration: ShapeDecoration(
                      color: hue,
                      shape: const StadiumBorder(),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final breathe in [false, true])
                Expanded(
                  child: Semantics(
                    selected: breathing == breathe,
                    button: true,
                    child: PressFeedback(
                      child: InkWell(
                        customBorder: const StadiumBorder(),
                        onTap: onChange == null
                            ? null
                            : () {
                                if (breathing != breathe) onChange!(breathe);
                              },
                        child: SizedBox(
                          height: 50,
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: TweenAnimationBuilder<Color?>(
                                duration: duration,
                                curve: easing,
                                tween: ColorTween(
                                  end: breathing == breathe
                                      ? nightInk
                                      : secondary,
                                ),
                                builder: (context, color, _) => Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      breathe
                                          ? Icons.waves_rounded
                                          : Icons.light_mode_rounded,
                                      size: 17,
                                      color: color,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      breathe ? '呼吸' : '恆亮',
                                      style: type(
                                        15,
                                        color: color!,
                                        weight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Each miniature curve covers the same interval so spacing conveys speed.
class BreathPeriods extends StatelessWidget {
  const BreathPeriods({
    super.key,
    required this.period,
    required this.hue,
    required this.onChange,
  });
  final Color hue;
  final int period;
  final ValueChanged<int>? onChange;

  @override
  Widget build(BuildContext context) {
    if (period == 4) {
      return Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Text(
          '呼吸週期固定為 4 秒，更新眼罩韌體後可調整。',
          style: type(14, color: secondary),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: '呼吸週期',
        child: Row(
          children: [
            for (final n in [6, 10, 15]) ...[
              if (n != 6) const SizedBox(width: 9),
              Expanded(child: _button(context, n)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _button(BuildContext context, int n) {
    final active = period == n;
    final duration = motion(context);
    return Semantics(
      button: true,
      selected: active,
      child: PressFeedback(
        child: Material(
          clipBehavior: Clip.antiAlias,
          animationDuration: duration,
          color: active
              ? Color.alphaBlend(hue.withValues(alpha: .19), panel)
              : panel,
          borderRadius: BorderRadius.circular(active ? 26 : 18),
          child: InkWell(
            onTap: onChange == null
                ? null
                : () {
                    if (!active) onChange!(n);
                  },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
              child: TweenAnimationBuilder<Color?>(
                duration: duration,
                curve: easing,
                tween: ColorTween(end: active ? hue : secondary),
                builder: (context, color, _) => Column(
                  children: [
                    ExcludeSemantics(
                      child: CustomPaint(
                        size: const Size(58, 16),
                        painter: _BreathWave(n, color!),
                      ),
                    ),
                    const SizedBox(height: 5),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          resizeWithMotion(
                            context,
                            child: active
                                ? Padding(
                                    padding: const EdgeInsets.only(right: 4),
                                    child: Icon(
                                      Icons.check_rounded,
                                      size: 16,
                                      color: color,
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                          Text(
                            '$n 秒',
                            style: type(
                              15,
                              color: color,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BreathWave extends CustomPainter {
  const _BreathWave(this.period, this.color);
  final int period;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    for (int i = 0; i <= 72; i++) {
      final x = i / 72;
      final y =
          size.height *
          (.5 - .38 * math.cos((x - .5) * 2 * math.pi * 15 / period));
      if (i == 0) {
        path.moveTo(0, y);
      } else {
        path.lineTo(x * size.width, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.25,
    );
  }

  @override
  bool shouldRepaint(_BreathWave old) =>
      period != old.period || color != old.color;
}

class TimeSeparator extends StatelessWidget {
  const TimeSeparator(this.size, {super.key, required this.color});
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final dot = Container(
      height: size * .106,
      width: size * .106,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
    return SizedBox(
      width: size * .26,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          dot,
          SizedBox(height: size * .206),
          dot,
        ],
      ),
    );
  }
}

class LightSlider extends StatefulWidget {
  const LightSlider({
    super.key,
    required this.title,
    required this.icon,
    required this.value,
    required this.low,
    required this.high,
    required this.commit,
    required this.preview,
    required this.enabled,
    required this.hue,
    this.step = 1,
    this.spectrum,
  });
  final String title;
  final IconData icon;
  final int value, low, high, step;
  final Future<bool> Function(int) commit;
  final ValueChanged<int?> preview;
  final bool enabled;
  final Color hue;
  final List<Color>? spectrum;
  @override
  State<LightSlider> createState() => _LightSliderState();
}

class _LightSliderState extends State<LightSlider> {
  int? draft;
  bool sending = false, released = false;
  int? pending, confirmed;
  Timer? throttle;
  // 自己的 BLE 寫入也會使控制器 busy，不能因此中斷手上的拖曳。
  bool get interactive => widget.enabled || (sending && draft != null);

  void change(double value, {bool end = false}) {
    if (!interactive) return;
    final n = value.round();
    if (draft == null) confirmed = null;
    released = end;
    if (draft != n) {
      setState(() => draft = n);
      widget.preview(n);
    }
    pending = n;
    if (end) {
      throttle?.cancel();
      throttle = null;
    }
    pump();
  }

  Future<void> pump() async {
    if (!mounted || sending || throttle != null) return;
    final n = pending;
    pending = null;
    if (n != null && n != confirmed) {
      sending = true;
      if (!released) {
        throttle = Timer(const Duration(milliseconds: 60), () {
          throttle = null;
          pump();
        });
      }
      final ok = await widget.commit(n);
      if (!mounted) return;
      sending = false;
      if (!ok) {
        throttle?.cancel();
        throttle = null;
        pending = confirmed = null;
        widget.preview(null);
        setState(() => draft = null);
        return;
      }
      confirmed = n;
      if (pending != null && pending != confirmed) {
        pump();
        return;
      }
      pending = null;
    }
    if (released && draft != null) {
      widget.preview(null);
      setState(() => draft = null);
    }
  }

  @override
  void dispose() {
    throttle?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(LightSlider old) {
    super.didUpdateWidget(old);
    if (!sending && !widget.enabled) {
      throttle?.cancel();
      throttle = null;
      pending = draft = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = (draft ?? widget.value).clamp(widget.low, widget.high);
    final ratio = (value - widget.low) / (widget.high - widget.low);
    final unit = widget.high > 100 ? ' K' : '%';
    final dragging = draft != null;
    return Column(
      children: [
        Row(
          children: [
            Icon(widget.icon, color: ink, size: 21),
            const SizedBox(width: 10),
            Expanded(
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(widget.title, style: type(17)),
                  if (widget.title == '亮度')
                    Text(
                      '${widget.low}–${widget.high}%',
                      style: type(13, color: secondary),
                    ),
                ],
              ),
            ),
            Text(
              '$value$unit',
              style: number(
                19,
                color: dragging ? widget.hue : ink,
                weight: FontWeight.w500,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 48,
          child: LayoutBuilder(
            builder: (context, b) {
              const margin = 17.0;
              final x = margin + (b.maxWidth - margin * 2) * ratio;
              final spectrum = widget.spectrum;
              final bands = spectrum?.length == 2
                  ? List.generate(
                      11,
                      (i) =>
                          Color.lerp(spectrum!.first, spectrum.last, i / 10)!,
                    )
                  : spectrum;
              return Stack(
                alignment: Alignment.centerLeft,
                children: [
                  SizedBox(
                    width: b.maxWidth,
                    height: 30,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: bands == null
                          ? ColoredBox(
                              color: panel,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: AnimatedContainer(
                                  duration: motion(context),
                                  curve: easing,
                                  decoration: BoxDecoration(
                                    color: widget.hue,
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: SizedBox(
                                    width: x + margin,
                                    height: 30,
                                  ),
                                ),
                              ),
                            )
                          : CustomPaint(painter: _BandPainter(bands)),
                    ),
                  ),
                  Positioned(
                    left: x - 2.5,
                    child: AnimatedContainer(
                      duration: motion(context),
                      curve: easing,
                      width: 5,
                      height: dragging ? 22 : 16,
                      decoration: BoxDecoration(
                        color: nightInk,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: Semantics(
                      label: widget.title,
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 0,
                          trackShape: const RectangularSliderTrackShape(),
                          thumbShape: SliderComponentShape.noThumb,
                          tickMarkShape: SliderTickMarkShape.noTickMark,
                          overlayShape: SliderComponentShape.noOverlay,
                          showValueIndicator: ShowValueIndicator.never,
                        ),
                        child: Slider(
                          value: value.toDouble(),
                          min: widget.low.toDouble(),
                          max: widget.high.toDouble(),
                          padding: const EdgeInsets.symmetric(
                            horizontal: margin,
                          ),
                          divisions: (widget.high - widget.low) ~/ widget.step,
                          semanticFormatterCallback: (v) => '${v.round()}$unit',
                          onChanged: interactive ? change : null,
                          onChangeEnd: interactive
                              ? (v) => change(v, end: true)
                              : null,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

// Adjacent blocks share an exact edge. The slider keeps full resolution even
// when its paint is grouped into a small set of colors.
class _BandPainter extends CustomPainter {
  const _BandPainter(this.colors);
  final List<Color> colors;
  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width / colors.length;
    final paint = Paint()..isAntiAlias = false;
    for (int i = 0; i < colors.length; i++) {
      canvas.drawRect(
        Rect.fromLTRB(i * width, 0, (i + 1) * width, size.height),
        paint..color = colors[i],
      );
    }
  }

  @override
  bool shouldRepaint(_BandPainter old) => old.colors != colors;
}

class Sheet extends StatelessWidget {
  const Sheet(this.title, this.children, {super.key, this.action});
  final String title;
  final List<Widget> children;
  final Widget? action;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Text(title, style: type(24, weight: FontWeight.w600)),
              ),
              action ??
                  CircleAction(
                    CupertinoIcons.xmark,
                    '關閉',
                    () => Navigator.pop(context),
                  ),
            ],
          ),
          const SizedBox(height: 18),
          ...children,
        ],
      ),
    ),
  );
}

Future<T?> showPanel<T>(BuildContext context, Widget child) =>
    showModalBottomSheet<T>(
      context: context,
      backgroundColor: sheet,
      elevation: 0,
      showDragHandle: false,
      sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : const AnimationStyle(
              duration: Duration(milliseconds: 310),
              reverseDuration: Duration(milliseconds: 230),
            ),
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 540),
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      builder: (_) => child,
    );
const space = SizedBox(height: 14);

class MainButton extends StatelessWidget {
  const MainButton(
    this.label,
    this.action, {
    super.key,
    this.icon,
    this.pending = false,
  });
  final String label;
  final VoidCallback? action;
  final IconData? icon;
  final bool pending;
  @override
  Widget build(BuildContext context) => PressFeedback(
    scale: .975,
    child: FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        backgroundColor: accent,
        elevation: 0,
        shadowColor: Colors.transparent,
        foregroundColor: base,
        textStyle: type(17),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
      onPressed: pending ? null : action,
      child: MotionSwap(
        (label, pending),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (pending) ...[
              const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 10),
            ] else if (icon != null) ...[
              Icon(icon, size: 22),
              const SizedBox(width: 9),
            ],
            Flexible(child: Text(label, textAlign: TextAlign.center)),
          ],
        ),
      ),
    ),
  );
}
