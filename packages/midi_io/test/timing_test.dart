import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midi_io/midi_io.dart';

import 'support.dart';

void main() {
  const ms = Duration(milliseconds: 1);

  test('forPlatform follows flutter_midi_command 1.4.0', () {
    const mach = MachTimebase(125, 3);
    final android = MidiTiming.forPlatform(TargetPlatform.android, MidiLink.usb);
    expect((android.input, android.output), (InputTimeBase.monotonicNanos, OutputTimeBase.monotonicNanos));
    final ios = MidiTiming.forPlatform(TargetPlatform.iOS, MidiLink.usb, mach: mach);
    expect((ios.input, ios.output), (InputTimeBase.monotonicNanos, OutputTimeBase.machTicks));
    final iosNoMach = MidiTiming.forPlatform(TargetPlatform.iOS, MidiLink.usb);
    expect(iosNoMach.timestampedOut, isFalse);
    for (final p in [TargetPlatform.android, TargetPlatform.iOS]) {
      final ble = MidiTiming.forPlatform(p, MidiLink.ble, mach: mach);
      expect((ble.timestampedIn, ble.timestampedOut), (false, false), reason: '$p BLE');
    }
    final linux = MidiTiming.forPlatform(TargetPlatform.linux, MidiLink.usb);
    expect((linux.timestampedIn, linux.timestampedOut), (false, false));
  });

  test('MachTimebase converts nanoseconds to ticks and back', () {
    const tb = MachTimebase(125, 3);
    expect(tb.nanosToTicks(125), 3);
    expect(tb.nanosToTicks(1000000000), 24000000);
    expect(tb.ticksToNanos(24000000), 1000000000);
    expect(tb.nanosToTicks(9000000000000000), 216000000000000);
  });

  test('Android input timestamps convert through the master clock', () {
    fakeAsync((fa) {
      final rig = Rig(fa, timing: androidTiming);
      final c = rig.connect();
      final notes = rig.notesOf(c);
      fa.elapse(const Duration(milliseconds: 37));
      final played = rig.now - ms * 4;
      rig.inject([0x90, 60, 90], timestamp: rig.clock.toMonotonicNanos(played));
      expect(notes.single.at, played);
      expect(c.capabilities.timestampedIn, isTrue);
      expect(c.capabilities.input.timestamped, isTrue);
    });
  });

  test('Android sends carry monotonic nanoseconds', () {
    fakeAsync((fa) {
      final rig = Rig(fa, timing: androidTiming);
      final c = rig.connect();
      final due = rig.now + ms * 30;
      c.send([0x91, 60, 100], at: due);
      final s = rig.sentAfterProbe().single;
      expect(s.timestamp, rig.clock.toMonotonicNanos(due));
      expect(c.capabilities.timestampedOut, isTrue);
    });
  });

  test('iOS input timestamps are nanoseconds, sends are mach ticks', () {
    fakeAsync((fa) {
      final rig = Rig(fa, timing: {MidiLink.usb: iosTiming(MidiLink.usb)});
      final c = rig.connect();
      final notes = rig.notesOf(c);
      final played = rig.now - ms * 2;
      rig.inject([0x90, 64, 70], timestamp: rig.clock.toMonotonicNanos(played));
      expect(notes.single.at, played);

      final due = rig.now + ms * 20;
      c.send([0x91, 64, 100], at: due);
      final ticks = const MachTimebase(125, 3).nanosToTicks(rig.clock.toMonotonicNanos(due));
      expect(rig.sentAfterProbe().single.timestamp, ticks);
    });
  });

  test('BLE input uses arrival time', () {
    fakeAsync((fa) {
      final rig = Rig(fa, timing: androidTiming);
      final c = rig.connect(blePiano);
      expect(c.capabilities.timestampedIn, isFalse);
      expect(c.capabilities.input.timestamped, isFalse);
      final notes = rig.notesOf(c);
      rig.inject([0x90, 60, 90], id: 'ble-1', timestamp: 4321);
      expect(notes.single.at, rig.now);
    });
  });

  test('untimestamped packets fall back to arrival time and downgrade the port', () {
    fakeAsync((fa) {
      final rig = Rig(fa, timing: androidTiming);
      final c = rig.connect();
      final notes = rig.notesOf(c);
      final changes = <MidiPortCapabilities>[];
      c.capabilityChanges.listen(changes.add);
      rig.inject([0x90, 60, 90], timestamp: 0);
      expect(notes.single.at, rig.now);
      expect(c.capabilities.timestampedIn, isFalse);
      expect(changes.single.timestampedIn, isFalse);
    });
  });

  test('implausible timestamps are not trusted', () {
    fakeAsync((fa) {
      final rig = Rig(fa, timing: androidTiming);
      final c = rig.connect();
      final notes = rig.notesOf(c);
      rig.inject([0x90, 60, 90], timestamp: 8191);
      expect(notes.single.at, rig.now);
    });
  });

  test('MonotonicClock round-trips and moves forward', () {
    final clock = MonotonicClock();
    final a = clock.nanos();
    final t = clock.now();
    expect(clock.fromMonotonicNanos(clock.toMonotonicNanos(t)), t);
    expect(clock.nanos(), greaterThanOrEqualTo(a));
    expect(t.micros, greaterThanOrEqualTo(a ~/ 1000));
  });
}
