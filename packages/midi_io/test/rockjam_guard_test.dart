import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  test('off, the glitch notes pass through as sent', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect();
      final notes = rig.notesOf(c);
      rig.inject([0x90, 72, 60]);
      rig.inject([0x90, 127, 72]);
      expect(notes.map((n) => n.pitch), [72, 127]);
      expect(c.glitched, isFalse);
    });
  });

  test('on, a glitch pair is dropped, held keys are released and the glitch is reported', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect()..rockjamGuard = true;
      final notes = rig.notesOf(c);
      final states = <bool>[];
      c.glitchChanges.listen(states.add);
      rig.inject([0x90, 64, 127]);
      rig.inject([0x90, 72, 60]);
      rig.inject([0x90, 127, 72]);
      expect(notes.map((n) => (n.pitch, n.on)), [(64, true), (64, false)]);
      expect(c.glitched, isTrue);
      expect(states, [true]);
    });
  });

  test('on, everything is ignored until a clean press and its release, which clear it', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect()..rockjamGuard = true;
      final notes = rig.notesOf(c);
      final states = <bool>[];
      c.glitchChanges.listen(states.add);
      rig.inject([0x90, 53, 60]);
      rig.inject([0x90, 60, 0]);
      rig.inject([0x80, 60, 0]);
      rig.inject([0x90, 36, 127]);
      rig.inject([0x80, 36, 0]);
      expect(notes, isEmpty, reason: 'the recovering press is not trusted until its release');
      expect(c.glitched, isFalse);
      expect(states, [true, false]);
      rig.inject([0x90, 62, 127]);
      expect(notes.map((n) => (n.pitch, n.on)), [(62, true)]);
    });
  });

  test('on, velocity 127 inside the garble does not clear the glitch', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect()..rockjamGuard = true;
      final notes = rig.notesOf(c);
      rig.inject([0x90, 64, 60]);
      rig.inject([0x90, 59, 60]);
      rig.inject([0x90, 53, 127]);
      rig.inject([0x90, 127, 53]);
      rig.inject([0x90, 60, 127]);
      rig.inject([0x90, 66, 60]);
      rig.inject([0x80, 60, 0]);
      expect(c.glitched, isTrue);
      expect(notes, isEmpty);
    });
  });

  test('on, a clean keyboard plays untouched', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect()..rockjamGuard = true;
      final notes = rig.notesOf(c);
      rig.inject([0x90, 60, 127]);
      rig.inject([0x90, 60, 0]);
      rig.inject([0x90, 62, 127]);
      rig.inject([0x80, 62, 64]);
      expect(notes.map((n) => (n.pitch, n.on)), [(60, true), (60, false), (62, true), (62, false)]);
      expect(c.glitched, isFalse);
    });
  });
}
