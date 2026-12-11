import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midi_io/midi_io.dart';

import 'support.dart';

void main() {
  const ms = Duration(milliseconds: 1);

  test('accompaniment goes to the first channel the keyboard does not send on', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect();
      final sink = MidiOutSink(c);
      expect(sink.appChannel, 1, reason: 'unknown transmit channel assumes channel 1');
      rig.inject([0x90, 60, 80]);
      sink.scheduleNoteOn(64, 90, rig.now);
      expect(rig.sentAfterProbe().single.bytes, [0x91, 64, 90]);
    });
  });

  test('a keyboard sending on channel 2 frees channel 1', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect();
      rig.inject([0x91, 60, 80]);
      final sink = MidiOutSink(c);
      sink.scheduleNoteOn(64, 90, rig.now);
      expect(rig.sentAfterProbe().single.bytes, [0x90, 64, 90]);
    });
  });

  test('avoided channels, percussion and further logical channels are skipped', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect();
      final sink = MidiOutSink(c, avoidChannels: {1});
      expect(sink.appChannel, 2);
      expect(sink.physicalChannel(1), 3);
      expect(sink.appChannels, isNot(contains(9)));
    });
  });

  test('a note off follows its note on channel after the transmit channel changes', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect();
      final sink = MidiOutSink(c, latency: Duration.zero);
      sink.scheduleNoteOn(64, 90, rig.now);
      rig.inject([0x91, 60, 80]);
      rig.inject([0x91, 61, 80]);
      sink.scheduleNoteOff(64, rig.now);
      sink.scheduleNoteOn(65, 90, rig.now);
      expect(rig.sentAfterProbe().map((s) => s.bytes), [
        [0x91, 64, 90],
        [0x81, 64, 0],
        [0x90, 65, 90],
      ]);
    });
  });

  test('the metronome click is a GM percussion note on channel 10', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect();
      final sink = MidiOutSink(c, latency: Duration.zero);
      final t = rig.now;
      sink.scheduleClick(t, accent: true);
      sink.scheduleClick(t + ms * 500);
      fa.elapse(ms * 600);
      final sent = rig.sentAfterProbe();
      expect(sent.map((s) => s.bytes), [
        [0x99, 76, 120],
        [0x89, 76, 0],
        [0x99, 77, 90],
        [0x89, 77, 0],
      ]);
      expect(sent.map((s) => s.sentAt), [t, t + sink.clickLength, t + ms * 500, t + ms * 500 + sink.clickLength]);
    });
  });

  test('latency sends early, timestamped where the platform allows', () {
    fakeAsync((fa) {
      final rig = Rig(fa, timing: androidTiming);
      final c = rig.connect();
      final sink = MidiOutSink(c, latency: ms * 10);
      final due = rig.now + ms * 200;
      sink.scheduleNoteOn(60, 90, due);
      fa.elapse(ms * 200);
      final s = rig.sentAfterProbe().single;
      expect(s.timestamp, rig.clock.toMonotonicNanos(due - ms * 10));
      expect(sink.capabilities.scheduled, isTrue);
      expect(sink.capabilities.reportsPresentedPosition, isFalse);
    });
  });

  test('allNotesOff drops pending notes and silences what was played', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect();
      final sink = MidiOutSink(c, latency: Duration.zero);
      sink.scheduleNoteOn(60, 90, rig.now);
      sink.scheduleNoteOn(62, 90, rig.now + ms * 100);
      sink.allNotesOff();
      fa.elapse(ms * 200);
      expect(rig.sentAfterProbe().map((s) => s.bytes), [
        [0x91, 60, 90],
        [0x81, 60, 0],
        [0x81, 62, 0],
        [0xB1, 64, 0],
        [0xB1, 66, 0],
        [0xB1, 67, 0],
        [0xB1, 123, 0],
      ]);
    });
  });

  test('cancelScheduledAfter drops sends due after the time, latency included', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect();
      final sink = MidiOutSink(c, latency: ms * 10);
      final t = rig.now;
      sink.scheduleNoteOn(60, 90, t + ms * 100);
      sink.scheduleNoteOff(60, t + ms * 300);
      sink.cancelScheduledAfter(t + ms * 200);
      sink.scheduleNoteOff(60, t + ms * 400);
      fa.elapse(ms * 500);
      final sent = rig.sentAfterProbe();
      expect(sent.map((s) => s.bytes), [
        [0x91, 60, 90],
        [0x81, 60, 0],
      ]);
      expect(sent.map((s) => s.sentAt), [t + ms * 90, t + ms * 390]);
    });
  });
}
