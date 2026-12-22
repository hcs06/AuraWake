import 'dart:async';
import 'dart:math' as math;

import 'package:aurawake/sunrise_dial.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final dial = find.byKey(const ValueKey('sunrise-dial'));
  Offset point(WidgetTester t, int n) {
    final bounds = t.getRect(dial);
    final angle = math.pi * (190 + (n - 7) * 20) / 180;
    return bounds.topLeft +
        const Offset(136, 106) +
        Offset.fromDirection(angle, 86);
  }

  Future<void> mount(
    WidgetTester t,
    Future<bool> Function(int) send, {
    bool enabled = true,
  }) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SunriseDial(value: 10, enabled: enabled, commit: send),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('taps select each detent and the current value is a no-op', (
    t,
  ) async {
    final sent = <int>[];
    await mount(t, (value) async {
      sent.add(value);
      return true;
    });
    for (var n = 7; n <= 15; n++) {
      await t.tapAt(point(t, n));
      await t.pumpAndSettle();
    }
    expect(sent, [7, 8, 9, 11, 12, 13, 14, 15]);
  });

  testWidgets('rotating previews locally then sends once. The pivot is inert', (
    t,
  ) async {
    final sent = <int>[];
    final reply = Completer<bool>();
    await mount(t, (value) {
      sent.add(value);
      return reply.future;
    });
    final gesture = await t.startGesture(point(t, 10));
    for (final n in [11, 12, 13]) {
      await gesture.moveTo(point(t, n));
      await t.pump(const Duration(milliseconds: 32));
      expect(find.text('$n%'), findsOneWidget);
    }
    await gesture.moveTo(t.getTopLeft(dial) + const Offset(136, 106));
    await t.pump();
    expect(find.text('13%'), findsOneWidget);
    expect(sent, isEmpty);
    await gesture.up();
    await t.pump();
    expect(sent, [13]);
    await t.tapAt(point(t, 7));
    expect(sent, [13]);
    reply.complete(false);
    await t.pumpAndSettle();
    expect(find.text('10%'), findsOneWidget);
  });

  testWidgets('cancelled and disabled dials do not write', (t) async {
    final sent = <int>[];
    Future<bool> send(int value) async {
      sent.add(value);
      return true;
    }

    await mount(t, send);
    final g = await t.startGesture(point(t, 10));
    await g.moveTo(point(t, 14));
    await t.pump();
    await g.cancel();
    await t.pumpAndSettle();
    expect(find.text('10%'), findsOneWidget);
    await mount(t, send, enabled: false);
    await t.tapAt(point(t, 7));
    expect(sent, isEmpty);
  });
  testWidgets(
    'the arc owns diagonal and vertical drags inside the alarm list',
    (t) async {
      final writes = <int>[];
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              controller: scroll,
              children: [
                SunriseDial(
                  value: 7,
                  enabled: true,
                  commit: (value) async {
                    writes.add(value);
                    return true;
                  },
                ),
                const SizedBox(height: 1300),
              ],
            ),
          ),
        ),
      );
      final g = await t.startGesture(point(t, 7));
      await g.moveBy(const Offset(0, -36));
      await t.pump();
      await g.moveTo(point(t, 11));
      await t.pump();
      expect(scroll.offset, 0);
      expect(writes, isEmpty);
      await g.up();
      await t.pumpAndSettle();
      expect(writes, [11]);
      await t.dragFrom(
        t.getTopLeft(dial) + const Offset(5, 65),
        const Offset(0, -95),
      );
      await t.pumpAndSettle();
      expect(scroll.offset, greaterThan(0));
      expect(writes, [11]);
    },
  );
}
