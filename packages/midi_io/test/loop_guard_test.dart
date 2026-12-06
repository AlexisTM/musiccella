import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midi_io/midi_io.dart';
import 'package:score_model/score_model.dart';

import 'support.dart';

void main() {
  const ms = Duration(milliseconds: 1);

  group('LoopGuard', () {
    test('one sent message cancels one returned message', () {
      final g = LoopGuard()..enabled = true;
      g.sent([0x91, 60, 100], Timestamp.zero);
      expect(g.drop([0x91, 60, 100], Timestamp.zero), isTrue);
      expect(g.drop([0x91, 60, 100], Timestamp.zero), isFalse);
    });

    test('only the head of the queue is matched', () {
      final g = LoopGuard()..enabled = true;
      g.sent([0x91, 60, 100, 0x91, 62, 100], Timestamp.zero);
      expect(g.drop([0x91, 62, 100], Timestamp.zero), isFalse);
      expect(g.drop([0x91, 60, 100], Timestamp.zero), isTrue);
      expect(g.drop([0x91, 62, 100], Timestamp.zero), isTrue);
    });

    test('nothing is dropped while disabled, and stale sends expire', () {
      final off = LoopGuard();
      off.sent([0x91, 60, 100], Timestamp.zero);
      expect(off.drop([0x91, 60, 100], Timestamp.zero), isFalse);

      final g = LoopGuard(maxAge: ms * 500)..enabled = true;
      g.sent([0x91, 60, 100], Timestamp.zero);
      expect(g.drop([0x91, 60, 100], Timestamp.zero + ms * 501), isFalse);
      expect(g.pending, 0);
    });
  });

  test('the echo probe flags a device that loops input back', () {
    fakeAsync((fa) {
      final rig = Rig(fa, timing: androidTiming, echoing: {'usb-1'});
      final c = rig.connect();
      expect(rig.backend.sentTo('usb-1').first.bytes, MidiConnection.probeMessage);
      expect(c.capabilities.echoesInput, isTrue);
      expect(c.capabilities.timestampedOut, isFalse, reason: 'echoing devices fire at due time');
      expect(c.transmitChannels, isEmpty, reason: 'the probe is not keyboard input');
    });
  });

  test('a device that does not echo leaves the guard off', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect();
      expect(rig.backend.sentTo('usb-1').single.bytes, MidiConnection.probeMessage);
      expect(c.capabilities.echoesInput, isFalse);
    });
  });

  test('a returned copy is dropped, a real key press of the same pitch is kept', () {
    fakeAsync((fa) {
      final rig = Rig(fa, echoing: {'usb-1'});
      final c = rig.connect();
      final notes = rig.notesOf(c);
      rig.inject([0x90, 48, 80]);
      rig.inject([0x80, 48, 0]);
      final sink = MidiOutSink(c, latency: Duration.zero);
      sink.scheduleNoteOn(60, 100, rig.now);
      expect(rig.sentAfterProbe().last.bytes, [0x91, 60, 100]);

      rig.inject([0x90, 60, 100]);
      expect(notes.length, 3, reason: 'the real press arrives before the echo and is kept');
      expect((notes.last.pitch, notes.last.on), (60, true));

      fa.elapse(ms * 10);
      expect(notes.length, 3, reason: 'the echo of the sent note is dropped');
    });
  });

  test('one sent message cancels exactly one returned message', () {
    fakeAsync((fa) {
      final rig = Rig(fa, echoing: {'usb-1'});
      final c = rig.connect();
      rig.backend.echoing.clear();
      final notes = rig.notesOf(c);
      c.send([0x91, 60, 100]);
      rig.inject([0x91, 60, 100]);
      rig.inject([0x91, 60, 100]);
      expect(notes.length, 1);
    });
  });
}
