part of 'clock_ui.dart';

const _deleteGap = 6.0;
const _deleteReveal = 60.0 + _deleteGap;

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
  static const _hold = Duration(milliseconds: 1500);
  static const _threshold = 72.0;
  late final progress = AnimationController(
    vsync: this,
    duration: _hold,
    animationBehavior: AnimationBehavior.preserve,
  );
  Timer? deadline;
  double get drag => (travel / _threshold).clamp(0.0, 1.0) * _deleteReveal;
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
      // Keep tracking the finger past the reveal limit so a slight
      // reversal at full extension does not cancel the countdown.
      travel = (travel + dx).clamp(0.0, double.infinity);
      if (travel < _threshold) {
        deadline?.cancel();
        deadline = null;
        progress.stop();
      } else if (deadline == null) {
        HapticFeedback.selectionClick();
        // Accessibility settings must never shorten the hold.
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
        travel < _threshold ||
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
                if (dx > _deleteGap)
                  Positioned(
                    top: 0,
                    bottom: 0,
                    left: 0,
                    width: dx - _deleteGap,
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
    const coral = Color(0xffffa89e);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final duration = motion(context);
    return AnimatedContainer(
      key: const ValueKey('delete-panel'),
      duration: duration,
      curve: easing,
      decoration: BoxDecoration(
        borderRadius: _alarmRadius,
        color: armed ? const Color(0xff532b35) : const Color(0xff3b272f),
      ),
      alignment: Alignment.center,
      child: Semantics(
        container: true,
        liveRegion: armed,
        label: armed ? '按住 1.5 秒刪除，放開取消' : '右滑刪除',
        excludeSemantics: true,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox.square(
            dimension: 48,
            child: Stack(
              alignment: Alignment.center,
              children: [
                AnimatedOpacity(
                  duration: duration,
                  opacity: armed ? 1 : 0,
                  child: SizedBox.square(
                    dimension: 38,
                    child: AnimatedBuilder(
                      animation: progress,
                      builder: (_, _) => CircularProgressIndicator(
                        value: reduced
                            ? (progress.value * 3).floor() / 3
                            : progress.value,
                        strokeCap: StrokeCap.round,
                        strokeWidth: 3,
                        color: coral,
                        backgroundColor: const Color(0x40ffa89e),
                      ),
                    ),
                  ),
                ),
                AnimatedScale(
                  duration: duration,
                  curve: easing,
                  scale: armed ? .88 : 1,
                  child: const Icon(
                    Icons.delete_outline_rounded,
                    size: 26,
                    color: coral,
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
