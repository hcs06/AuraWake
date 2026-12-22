import 'package:aurawake/protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('C3 minute fields use 20 bytes with zero padding', () {
    const t = 1577836800;
    expect(queueCommand([t + 60]), 'J:000001000000000000');
    expect(queueCommand([t + 60, t + 120, t + 960]), 'J:000001000002000010');
    expect(() => queueCommand([t + 60, t + 60]), throwsArgumentError);
    expect(() => queueCommand([t + 61]), throwsArgumentError);
    expect(
      () => queueCommand([t + 60, t + 120, t + 180, t + 240]),
      throwsArgumentError,
    );
    expect(const MaskState(alarm: 1, queued: [2, 3]).copy().slots, [1, 2, 3]);
  });
}
