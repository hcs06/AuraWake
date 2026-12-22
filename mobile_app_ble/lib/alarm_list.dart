part of 'clock_ui.dart';

/// The row owns the gesture. Let the switch win horizontal drags that start
/// on its thumb, and leave vertical gestures to the scroll view.
class _HoldToDelete extends StatefulWidget {
  const _HoldToDelete({
    super.key,
    required this.child,
    required this.remove,
    required this.enabled,
  });
  final Widget child;
  final Future<bool> Function() remove;
  final bool enabled;

  @override
  State<_HoldToDelete> createState() => _HoldToDeleteState();
}

class _HoldToDeleteState extends State<_HoldToDelete>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _hold = Duration(seconds: 3);
  static const _threshold = 72.0;
  static const _reveal = 146.0;
  late final progress = AnimationController(
    vsync: this,
    duration: _hold,
    animationBehavior: AnimationBehavior.preserve,
  );
  Timer? deadline;
  double drag = 0;
  bool removing = false;
  bool visible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    visible =
        TickerMode.valuesOf(context).enabled &&
        ModalRoute.isCurrentOf(context) != false;
    if (!visible) _stop();
  }

  @override
  void didUpdateWidget(_HoldToDelete oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _cancel();
  }

  @override
  void dispose() {
    deadline?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    progress.dispose();
    super.dispose();
  }

  void _stop() {
    deadline?.cancel();
    deadline = null;
    progress.stop();
    drag = 0;
  }

  void _cancel() {
    if (mounted && !removing && (deadline != null || drag != 0)) {
      setState(_stop);
    }
  }

  void _update(DragUpdateDetails event) {
    if (!mounted || removing || !visible || !widget.enabled) return;
    final dx = event.delta.dx;
    if (drag == 0 && dx <= 0) return;
    setState(() {
      drag = (drag + dx).clamp(0.0, _reveal);
      if (drag < _threshold) {
        deadline?.cancel();
        deadline = null;
        progress.stop();
      } else if (deadline == null) {
        HapticFeedback.selectionClick();
        // Accessibility settings must never shorten the three-second hold.
        deadline = Timer(_hold, _finish);
        progress.forward(from: 0);
      }
    });
  }

  Future<void> _finish() async {
    if (!mounted ||
        !visible ||
        !widget.enabled ||
        deadline == null ||
        drag < _threshold ||
        removing) {
      return;
    }
    setState(() {
      deadline = null;
      removing = true;
    });
    HapticFeedback.mediumImpact();
    final ok = await widget.remove();
    if (!mounted || ok) return;
    setState(() {
      removing = false;
      _stop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final armed = deadline != null || removing;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragUpdate: widget.enabled ? _update : null,
      onHorizontalDragEnd: (_) => _cancel(),
      onHorizontalDragCancel: _cancel,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: armed ? _reveal : drag),
        duration: !armed && drag > 0 ? Duration.zero : motion(context),
        curve: easing,
        child: IgnorePointer(ignoring: removing, child: widget.child),
        builder: (context, dx, child) => ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              if (dx > 0)
                Positioned.fill(
                  child: ColoredBox(
                    color: const Color(0xff572d37),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: SizedBox(
                        width: _reveal,
                        child: armed
                            ? _DeleteNotice(progress)
                            : const Align(
                                alignment: Alignment.centerLeft,
                                child: Padding(
                                  padding: EdgeInsets.only(left: 20),
                                  child: Icon(
                                    Icons.delete_outline_rounded,
                                    color: Color(0xffffb4ae),
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
              Transform.translate(offset: Offset(dx, 0), child: child),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeleteNotice extends StatelessWidget {
  const _DeleteNotice(this.progress);
  final Animation<double> progress;

  @override
  Widget build(BuildContext context) {
    const tint = Color(0xffffb4ae);
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          children: [
            SizedBox.square(
              dimension: 36,
              child: AnimatedBuilder(
                animation: progress,
                builder: (context, _) => Stack(
                  alignment: Alignment.center,
                  children: [
                    CircularProgressIndicator(
                      value: reduced ? 1 : 1 - progress.value,
                      strokeWidth: 3,
                      color: tint,
                      backgroundColor: const Color(0xff864550),
                    ),
                    Text(
                      '${(3 * (1 - progress.value)).ceil().clamp(1, 3)}',
                      style: number(19),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('按住刪除', style: type(15, weight: FontWeight.w600)),
                Text('放開取消', style: type(13, color: tint)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Build only visible rows. Editing an existing alarm can move it without
/// changing its identity; new and removed IDs animate independently.
class _AlarmList extends StatefulWidget {
  const _AlarmList({required this.rows, required this.builder});
  final List<Alarm> rows;
  final Widget Function(Alarm) builder;
  @override
  State<_AlarmList> createState() => _AlarmListState();
}

class _AlarmListState extends State<_AlarmList> {
  final list = GlobalKey<SliverAnimatedListState>();

  @override
  void didUpdateWidget(_AlarmList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldIds = oldWidget.rows.map((a) => a.id).toSet();
    final newIds = widget.rows.map((a) => a.id).toSet();
    final duration = motion(context);
    for (int i = oldWidget.rows.length - 1; i >= 0; i--) {
      final item = oldWidget.rows[i];
      if (!newIds.contains(item.id)) {
        list.currentState!.removeItem(
          i,
          (_, animation) => SizeTransition(
            sizeFactor: animation,
            child: const SizedBox(height: 104),
          ),
          duration: duration,
        );
      }
    }
    for (int i = 0; i < widget.rows.length; i++) {
      if (!oldIds.contains(widget.rows[i].id)) {
        list.currentState!.insertItem(i, duration: duration);
      }
    }
  }

  @override
  Widget build(BuildContext context) => SliverAnimatedList(
    key: list,
    initialItemCount: widget.rows.length,
    itemBuilder: (context, i, animation) {
      final item = widget.rows[i];
      return SizeTransition(
        key: ValueKey(item.id),
        sizeFactor: animation,
        child: FadeTransition(
          opacity: animation,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: widget.builder(item),
          ),
        ),
      );
    },
  );
}
