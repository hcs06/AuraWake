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

class _WakeOption extends StatefulWidget {
  const _WakeOption({
    required this.icon,
    required this.label,
    required this.active,
    required this.change,
    required this.content,
    this.detail,
    this.sun = false,
  });
  final IconData icon;
  final String label;
  final bool active, sun;
  final ValueChanged<bool> change;
  final String? detail;
  final Widget content;
  @override
  State<_WakeOption> createState() => _WakeOptionState();
}

class _WakeOptionState extends State<_WakeOption> {
  bool expanded = false;
  @override
  Widget build(BuildContext context) {
    final open = expanded && widget.active;
    void toggle(bool enabled) {
      widget.change(enabled);
      setState(() => expanded = enabled);
    }

    return Material(
      color: panel,
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(22),
      child: Column(
        children: [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 3,
            ),
            leading: Icon(
              widget.icon,
              color: widget.active
                  ? widget.sun
                        ? peach
                        : accent
                  : secondary,
            ),
            title: Row(
              children: [
                Flexible(child: Text(widget.label, style: type(16))),
                if (widget.active)
                  Icon(
                    open
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 20,
                    color: secondary,
                  ),
              ],
            ),
            subtitle: widget.detail == null || !widget.active || open
                ? null
                : Text(
                    widget.detail!,
                    style: type(13, color: secondary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
            onTap: () {
              if (!widget.active) {
                toggle(true);
              } else {
                setState(() => expanded = !expanded);
              }
            },
            trailing: Switch(value: widget.active, onChanged: toggle),
          ),
          AnimatedSize(
            duration: motion(context),
            curve: easing,
            alignment: Alignment.topCenter,
            child: open
                ? widget.content
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}
