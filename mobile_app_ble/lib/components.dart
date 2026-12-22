import 'dart:async';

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
    if (pointer != event.pointer) return;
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

class EffectChoice extends StatelessWidget {
  const EffectChoice({
    super.key,
    required this.breathing,
    this.inline = false,
    required this.onChange,
  });
  final bool breathing, inline;
  final ValueChanged<bool>? onChange;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: panel,
      borderRadius: BorderRadius.circular(22),
    ),
    child: Row(
      children: [
        for (final value in [false, true])
          Expanded(
            child: Semantics(
              selected: breathing == value,
              child: AnimatedContainer(
                duration: motion(context),
                curve: easing,
                decoration: BoxDecoration(
                  color: value == breathing ? accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: onChange == null ? null : () => onChange!(value),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (!inline) ...[
                            Icon(
                              value
                                  ? CupertinoIcons.waveform
                                  : CupertinoIcons.lightbulb,
                              size: 20,
                              color: value == breathing ? base : secondary,
                            ),
                            const SizedBox(width: 8),
                          ],
                          Flexible(
                            child: Text(
                              value ? '呼吸' : '恆亮',
                              style: type(
                                16,
                                color: value == breathing ? base : secondary,
                              ),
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
      ],
    ),
  );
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
                          onChangeEnd: interactive ? (v) => change(v, end:true) : null,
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
