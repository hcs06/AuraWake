part of 'clock_ui.dart';

/// The row owns the gesture. Let the switch win horizontal drags that start
/// on its thumb, and leave vertical gestures to the scroll view.
class _HoldToDelete extends StatefulWidget {
  const _HoldToDelete({
    super.key,
    required this.builder,
    required this.remove,
    required this.enabled,
  });
  final Widget Function(double offset) builder;
  final Future<bool> Function() remove;
  final bool enabled;

  @override
  State<_HoldToDelete> createState() => _HoldToDeleteState();
}

class _HoldToDeleteState extends State<_HoldToDelete>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _hold = Duration(seconds: 3);
  static const _threshold = 72.0;
  late final progress = AnimationController(
    vsync: this,
    duration: _hold,
    animationBehavior: AnimationBehavior.preserve,
  );
  Timer? deadline;
  double drag = 0;
  double travel = 0;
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
    travel = 0;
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
      // Keep tracking the finger past the square limit so a slight
      // reversal at full extension does not cancel the countdown.
      travel = (travel + dx).clamp(0.0, double.infinity);
      drag = travel.clamp(0.0, context.size!.height);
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
        // Follow the finger even after arming. Only the return is animated.
        tween: Tween(end: drag),
        duration: drag == 0 ? motion(context) : Duration.zero,
        curve: easing,
        builder: (context, dx, _) => PressFeedback(
          scale: dx == 0 ? .983 : 1,
          child: ClipRRect(
            borderRadius: _alarmRadius,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                // Let the alarm determine the height, including extra rows
                // for snooze and mask syncing. No paint beneath its corners.
                if (dx > 0)
                  Positioned(
                    top: 0,
                    bottom: 0,
                    left: 0,
                    width: dx,
                    child: _DeletePanel(armed: armed, progress: progress),
                  ),
                Transform.translate(
                  offset: Offset(dx, 0),
                  child: IgnorePointer(
                    ignoring: dx > 0,
                    child: widget.builder(dx),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

const _alarmRadius = BorderRadius.all(Radius.circular(26));

class _DeletePanel extends StatelessWidget {
  const _DeletePanel({required this.armed, required this.progress});
  final bool armed;
  final Animation<double> progress;

  @override
  Widget build(BuildContext context) {
    const red = Color(0xffffb4ab);
    const onRed = Color(0xff5e100e);
    final reduced = MediaQuery.disableAnimationsOf(context);
    return AnimatedContainer(
      key: const ValueKey('delete-panel'),
      duration: motion(context),
      curve: easing,
      decoration: BoxDecoration(
        borderRadius: _alarmRadius,
        color: armed ? red : const Color(0xff613036),
      ),
      alignment: Alignment.center,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: AnimatedSwitcher(
          duration: motion(context),
          switchInCurve: easing,
          child: !armed
              ? const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(
                    Icons.delete_outline_rounded,
                    size: 30,
                    color: red,
                  ),
                )
              : Semantics(
                  liveRegion: true,
                  label: '按住刪除，放開取消',
                  excludeSemantics: true,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 10,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedBuilder(
                          animation: progress,
                          builder: (context, _) => SizedBox.square(
                            dimension: 38,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                CircularProgressIndicator(
                                  value: reduced ? 1 : 1 - progress.value,
                                  strokeWidth: 3,
                                  strokeCap: StrokeCap.round,
                                  color: onRed,
                                  backgroundColor: const Color(0x295e100e),
                                ),
                                Text(
                                  '${(3 * (1 - progress.value)).ceil().clamp(1, 3)}',
                                  style: number(
                                    22,
                                    weight: FontWeight.w600,
                                    color: onRed,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '放開取消',
                          style: type(
                            14,
                            weight: FontWeight.w600,
                            color: onRed,
                          ),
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
