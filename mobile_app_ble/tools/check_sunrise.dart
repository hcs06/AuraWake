import '../lib/protocol.dart';

void main() {
  final sim = Simulator(DateTime(2026, 12, 22))..wear(false);
  final initial = sim.state;
  assert(initial.wakeBrightness == 10);
  for (final n in [7, 10, 15, 16, 0]) {
    sim.apply('D:$n');
    assert(sim.state.mode == Light.off);
    assert(sim.state.alarm == initial.alarm);
    assert(sim.state.brightness == initial.brightness);
    assert(sim.state.wakeBrightness == (n >= 7 && n <= 15 ? n : 15));
  }
  sim.wear(true);
  sim.tick(DateTime.fromMillisecondsSinceEpoch(initial.alarm * 1000)
      .subtract(initial.lead));
  assert(sim.state.mode == Light.wake);
  assert(sim.state.effectiveBrightness == 15);
  print('PASS');
}
