part of 'clock_ui.dart';

const _mint = Color(0xffa1e2cf);
const _violet = Color(0xff473d69);
const _apricot = Color(0xff593c35);

/// Ten rounded lobes echo the sunrise. Keep a fixed centre and radius while
/// the control changes from the idle sun to a smooth playing disc.
class _SunClip extends CustomClipper<Path> {
  const _SunClip(this.amount);
  final double amount;
  @override
  Path getClip(Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    const step = math.pi / 10;
    Offset point(int n, double r, double tangent) {
      final angle = n * step - math.pi / 2;
      return center +
          Offset.fromDirection(angle, r * radius) +
          Offset.fromDirection(angle + math.pi / 2, tangent * radius);
    }

    double scale(int i) => i.isEven ? 1 : 1 - .125 * amount;
    double handle(int i) => i.isEven ? .12 : .12 - .055 * amount;
    final path = Path()..moveTo(center.dx, 0);
    for (int i = 0; i < 20; i++) {
      final a = point(i, scale(i), handle(i)),
          b = point(i + 1, scale(i + 1), -handle(i + 1)),
          c = point(i + 1, scale(i + 1), 0);
      path.cubicTo(a.dx, a.dy, b.dx, b.dy, c.dx, c.dy);
    }
    return path..close();
  }

  @override
  bool shouldReclip(_SunClip oldClipper) => oldClipper.amount != amount;
}

class _Sun extends StatelessWidget {
  const _Sun(
    this.icon, {
    required this.color,
    this.size = 48,
    this.round = false,
  });
  final IconData icon;
  final Color color;
  final double size;
  final bool round;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: round ? 0.0 : 1.0),
    duration: motion(context),
    curve: easing,
    builder: (_, t, child) => ClipPath(clipper: _SunClip(t), child: child),
    child: Container(
      width: size,
      height: size,
      color: color,
      alignment: Alignment.center,
      child: Icon(icon, size: size * .49, color: nightInk),
    ),
  );
}

Widget _play(AlarmBook b, String id, int level, {bool hero = false}) {
  final playing = b.playing == id;
  return IconButton(
    tooltip: playing ? '停止試聽' : '試聽',
    padding: EdgeInsets.zero,
    onPressed: () => b.preview(id, level),
    icon: hero
        ? _Sun(
            playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
            color: playing ? _mint : peach,
            size: 66,
            round: playing,
          )
        : AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: 42,
            width: 42,
            decoration: BoxDecoration(
              color: playing ? _mint : accent,
              borderRadius: BorderRadius.circular(playing ? 12 : 28),
            ),
            child: Icon(
              playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
              color: base,
              size: 26,
            ),
          ),
  );
}

Widget _level(
  int level,
  ValueChanged<int> change, {
  ValueChanged<int>? end,
  bool light = false,
}) => Builder(
  builder: (context) {
    final color = light ? nightInk : accent;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        children: [
          Icon(
            level > 55 ? Icons.volume_up_rounded : Icons.volume_down_rounded,
            color: color,
            size: 23,
          ),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 14,
                activeTrackColor: color,
                inactiveTrackColor: light
                    ? const Color(0x40272233)
                    : const Color(0xff655d80),
                trackShape: const GappedSliderTrackShape(),
                thumbShape: const HandleThumbShape(),
                thumbSize: const WidgetStatePropertyAll(Size(5, 34)),
                thumbColor: color,
                trackGap: 5,
              ),
              child: Slider(
                min: 1,
                max: 100,
                value: level.toDouble(),
                semanticFormatterCallback: (v) => '音量 ${v.round()}%',
                onChanged: (v) => change(v.round()),
                onChangeEnd: end == null ? null : (v) => end(v.round()),
              ),
            ),
          ),
          Text(
            '$level%',
            style: type(16, color: color, weight: FontWeight.w600),
          ),
        ],
      ),
    );
  },
);

/// Large corners frame the whole group. Only the seams use small corners.
class _Group extends StatelessWidget {
  const _Group(this.children);
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (int i = 0; i < children.length; i++) ...[
        if (i > 0) const SizedBox(height: 3),
        Material(
          color: panel,
          clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(i == 0 ? 28 : 6),
            bottom: Radius.circular(i == children.length - 1 ? 28 : 6),
          ),
          child: children[i],
        ),
      ],
    ],
  );
}

class _ToggleTile extends StatelessWidget {
  const _ToggleTile(
    this.icon,
    this.label,
    this.color,
    this.enabled,
    this.onChange,
  );
  final IconData icon;
  final String label;
  final Color color;
  final bool enabled;
  final ValueChanged<bool> onChange;
  @override
  Widget build(BuildContext context) {
    final fg = enabled ? nightInk : secondary;
    return MergeSemantics(
      child: AnimatedContainer(
        duration: motion(context),
        curve: easing,
        decoration: BoxDecoration(
          color: enabled ? color : panel,
          borderRadius: BorderRadius.circular(enabled ? 28 : 16),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(enabled ? 28 : 16),
            onTap: () => onChange(!enabled),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 10, 15),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Icon(icon, size: 26, color: fg),
                      Switch(
                        value: enabled,
                        onChanged: onChange,
                        activeTrackColor: nightInk,
                        activeThumbColor: color,
                      ),
                    ],
                  ),
                  Text(
                    label,
                    style: type(16, color: fg, weight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WakeOption extends StatelessWidget {
  const _WakeOption({
    required this.icon,
    required this.label,
    required this.active,
    required this.change,
    this.detail,
    this.content,
    this.sun = false,
  });
  final IconData icon;
  final String label;
  final bool active, sun;
  final ValueChanged<bool> change;
  final String? detail;
  final Widget? content;
  @override
  Widget build(BuildContext context) {
    final tint = sun ? peach : accent;
    final radius = BorderRadius.circular(active ? 32 : 20);
    return AnimatedContainer(
      duration: motion(context),
      curve: easing,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: !active
            ? panel
            : sun
            ? _apricot
            : _violet,
        borderRadius: radius,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            MergeSemantics(
              child: InkWell(
                onTap: () => change(!active),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  child: Row(
                    children: [
                      if (sun)
                        _Sun(
                          icon,
                          color: active ? peach : secondary,
                          round: !active,
                          size: 44,
                        )
                      else
                        AnimatedContainer(
                          duration: motion(context),
                          height: 44,
                          width: 44,
                          decoration: BoxDecoration(
                            color: active ? tint : secondary,
                            borderRadius: BorderRadius.circular(
                              active ? 15 : 24,
                            ),
                          ),
                          child: Icon(icon, color: nightInk, size: 24),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              label,
                              style: type(17, weight: FontWeight.w600),
                            ),
                            if (detail != null)
                              Text(
                                detail!,
                                style: type(
                                  13,
                                  color: active ? tint : secondary,
                                ),
                              ),
                          ],
                        ),
                      ),
                      Switch(
                        value: active,
                        onChanged: change,
                        activeTrackColor: tint,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (content != null)
              AnimatedSize(
                duration: motion(context),
                curve: easing,
                alignment: Alignment.topCenter,
                child: active
                    ? content!
                    : const SizedBox(width: double.infinity),
              ),
          ],
        ),
      ),
    );
  }
}
