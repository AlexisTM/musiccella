import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midi_io/midi_io.dart';

import 'support.dart';

void main() {
  const ms = Duration(milliseconds: 1);

  test('without send timestamps, messages fire from the lookahead timer at their due time', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect();
      expect(c.capabilities.timestampedOut, isFalse);
      final due = rig.now + ms * 100;
      c.send([0x91, 60, 100], at: due);
      fa.elapse(ms * 99);
      expect(rig.sentAfterProbe(), isEmpty);
      fa.elapse(ms);
      final s = rig.sentAfterProbe().single;
      expect(s.timestamp, isNull);
      expect(s.sentAt, due);
    });
  });

  test('with send timestamps, messages reach the platform one horizon early', () {
    fakeAsync((fa) {
      final rig = Rig(fa, timing: androidTiming);
      final c = rig.connect();
      final due = rig.now + ms * 500;
      c.send([0x91, 60, 100], at: due);
      fa.elapse(ms * 449);
      expect(rig.sentAfterProbe(), isEmpty);
      fa.elapse(ms);
      final s = rig.sentAfterProbe().single;
      expect(s.sentAt, due - MidiConnection.osHorizon);
      expect(s.timestamp, rig.clock.toMonotonicNanos(due));
    });
  });

  test('due order is kept and cancelPending drops only its tag', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect();
      final a = Object();
      final b = Object();
      c.send([0x91, 62, 100], at: rig.now + ms * 20, tag: a);
      c.send([0x91, 60, 100], at: rig.now + ms * 10, tag: b);
      c.send([0x91, 64, 100], at: rig.now + ms * 30, tag: a);
      c.cancelPending(a);
      fa.elapse(ms * 40);
      expect(rig.sentAfterProbe().map((s) => s.bytes[1]), [60]);
    });
  });

  test('cancelPendingAfter drops only its own sends due after the time', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect();
      final a = Object();
      final b = Object();
      c.send([0x91, 60, 100], at: rig.now + ms * 10, tag: a);
      c.send([0x91, 62, 100], at: rig.now + ms * 30, tag: a);
      c.send([0x91, 64, 100], at: rig.now + ms * 30, tag: b);
      c.cancelPendingAfter(a, rig.now + ms * 20);
      fa.elapse(ms * 40);
      expect(rig.sentAfterProbe().map((s) => s.bytes[1]), [60, 64]);
    });
  });
}
