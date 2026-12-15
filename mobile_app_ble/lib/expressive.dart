part of 'clock_ui.dart';

const _mint = Color(0xffa1e2cf);
Widget _play(AlarmBook b, String id, int level) {
  final playing = b.playing == id;
  return IconButton(
    tooltip: playing ? '停止試聽' : '試聽',
    padding: EdgeInsets.zero,
    onPressed: () => b.preview(id, level),
    icon: AnimatedContainer(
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

/// Switches control whether a channel runs. The rest of the tile opens
/// that channel's settings without changing the switch.
class _ChannelTile extends StatelessWidget {
  const _ChannelTile({
    required this.title,
    required this.detail,
    this.tooltip,
    required this.icon,
    required this.color,
    required this.active,
    required this.change,
    required this.open,
  });
  final String title, detail;
  final String? tooltip;
  final IconData icon;
  final Color color;
  final bool active;
  final ValueChanged<bool> change;
  final VoidCallback open;
  @override
  Widget build(BuildContext context) {
    final foreground = active ? nightInk : ink;
    return Material(
      color: active ? color : panel,
      animationDuration: motion(context),
      borderRadius: BorderRadius.circular(26),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 10, 15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Icon(
                        icon,
                        size: 26,
                        color: active ? nightInk : color,
                      ),
                    ),
                  ),
                  Semantics(
                    label: '啟用$title',
                    child: Switch(
                      value: active,
                      onChanged: change,
                      activeTrackColor: nightInk,
                      activeThumbColor: color,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                title,
                style: type(17, color: foreground, weight: FontWeight.w600),
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: Tooltip(
                      message: tooltip ?? detail,
                      child: Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type(
                          14,
                          weight: FontWeight.w400,
                          color: active ? nightInk : secondary,
                        ),
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: active ? nightInk : secondary,
                    size: 18,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VolumeTile extends StatelessWidget {
  const _VolumeTile(this.book, this.alarm, this.change);
  final AlarmBook book;
  final Alarm alarm;
  final ValueChanged<int> change;
  @override
  Widget build(BuildContext context) {
    final level = alarm.volume;
    return Material(
      color: panel,
      borderRadius: BorderRadius.circular(26),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 7, 12, 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '$level%',
                      style: number(30, weight: FontWeight.w500),
                    ),
                  ),
                ),
                _play(book, alarm.track, level),
              ],
            ),
            Semantics(
              label: '音量',
              child: SizedBox(
                height: 48,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ExcludeSemantics(
                      child: CustomPaint(painter: _LevelBars(level)),
                    ),
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 0,
                        trackShape: const RectangularSliderTrackShape(),
                        thumbShape: SliderComponentShape.noThumb,
                        overlayShape: SliderComponentShape.noOverlay,
                        activeTrackColor: Colors.transparent,
                        inactiveTrackColor: Colors.transparent,
                      ),
                      child: Slider(
                        min: 1,
                        max: 100,
                        value: level.toDouble(),
                        semanticFormatterCallback: (v) => '${v.round()}%',
                        onChanged: (v) => change(v.round()),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The bars grow in height toward the loud end. The thin marker tracks
/// the actual value independently of the number of bars that fit.
class _LevelBars extends CustomPainter {
  const _LevelBars(this.level);
  final int level;
  @override
  void paint(Canvas canvas, Size size) {
    final count = (size.width / 7).floor().clamp(8, 42);
    final spacing = size.width / count;
    final fraction = (level - 1) / 99;
    final p = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = spacing * .55;
    for (int i = 0; i < count; i++) {
      final x = (i + .5) * spacing;
      final h = 4 + 23 * i / (count - 1);
      p.color = x <= fraction * size.width ? accent : const Color(0xff5a586d);
      canvas.drawLine(
        Offset(x, (size.height - h) / 2),
        Offset(x, (size.height + h) / 2),
        p,
      );
    }
    final x = 2 + (size.width - 4) * fraction;
    canvas.drawLine(
      Offset(x, 6),
      Offset(x, size.height - 6),
      p
        ..color = ink
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(_LevelBars oldDelegate) => level != oldDelegate.level;
}

class _SnoozeTile extends StatelessWidget {
  const _SnoozeTile(this.minutes, this.choose);
  final int minutes;
  final VoidCallback choose;
  @override
  Widget build(BuildContext context) => Material(
    color: panel,
    clipBehavior: Clip.antiAlias,
    borderRadius: BorderRadius.circular(26),
    child: InkWell(
      onTap: choose,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(15, 16, 12, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                const Icon(Icons.snooze_rounded, size: 21, color: accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('貪睡', style: type(15, color: secondary)),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '$minutes',
                            style: number(32, weight: FontWeight.w500),
                          ),
                          TextSpan(text: ' 分鐘', style: type(15)),
                        ],
                      ),
                    ),
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 19,
                  color: secondary,
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
