import 'package:instrument_kit/instrument_kit.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

void main() {
  group('KeyboardLayout', () {
    test('88 keys have 52 white keys spanning 0..1', () {
      final k = KeyboardLayout(Profiles.fullRange);
      expect(k.whiteKeys.length, 52);
      expect(k.key(21).left, 0);
      expect(k.key(108).right, closeTo(1, 1e-9));
    });

    test('black key sits across the boundary of its white neighbours', () {
      final k = KeyboardLayout(const PitchRange(60, 72));
      final cs = k.key(61);
      expect(cs.black, isTrue);
      expect(cs.left, lessThan(k.key(60).right));
      expect(cs.right, greaterThan(k.key(62).left));
    });

    test('window starting on a black key snaps to white', () {
      final k = KeyboardLayout(const PitchRange(61, 66));
      expect(k.low, 60);
      expect(k.high, 67);
    });

    test('notes outside the window pin to the edge with overflow', () {
      final k = KeyboardLayout(const PitchRange(48, 72));
      final slot = k.slotOf(const NoteEvent(id: 1, pitch: 30, start: 0, duration: 1))!;
      expect(slot.overflow, -1);
      expect(slot.lane, 0);
    });

    test('pitchAt prefers black keys in the black zone', () {
      final k = KeyboardLayout(const PitchRange(60, 72));
      final cs = k.key(61);
      expect(k.pitchAt(cs.centre, inBlackZone: true), 61);
      expect(k.pitchAt(cs.centre, inBlackZone: false), anyOf(60, 62));
    });
  });

  test('standard sizes give their key count', () {
    for (final n in KeyboardSizes.sizes) {
      expect(KeyboardSizes.rangeFor(n).span, n);
    }
  });

  group('calibration', () {
    test('MIDI flow reads lowest then highest', () {
      final c = MidiRangeCalibration()
        ..onNote(36)
        ..onNote(40);
      expect(c.error, isNotNull);
      c.onNote(96);
      expect(c.result, const PitchRange(36, 96));
    });

    test('mic flow nudges the detected lowest key and keeps the size', () {
      final c = MicRangeCalibration()..chooseSize(61);
      c.onDetected(48);
      c.nudge(-12);
      c.confirm();
      expect(c.result, const PitchRange(36, 96));
    });
  });

  test('profile JSON round trip', () {
    final p = Profiles.piano(const PitchRange(36, 96));
    final back = InstrumentProfile.fromJson(p.toJson());
    expect(back.toJson(), p.toJson());
    expect(Profiles.recorder().lanes(), isNull);
  });

  group('RoleAssigner', () {
    final piano = Profiles.piano();

    test('grand staff: staff 1 is rh, staff 2 is lh', () {
      final b = ScoreBuilder()..addPart('P', staves: [Clef.treble, Clef.bass]);
      b.note(64, 4);
      b.note(48, 4, staff: 1);
      final s = const RoleAssigner().assign(b.build(), piano);
      expect({for (final n in s.parts.single.notes) n.pitch: n.role}, {64: 'rh', 48: 'lh'});
    });

    test('single bass-clef melody goes to lh without splitting', () {
      final b = ScoreBuilder()..addPart('P', staves: [Clef.bass]);
      for (final p in [48, 50, 52, 62, 64]) {
        b.note(p, 1);
      }
      final s = const RoleAssigner().assign(b.build(), piano);
      expect(s.parts.single.notes.map((n) => n.role).toSet(), {'lh'});
    });

    test('explicit staff roles win', () {
      final b = ScoreBuilder()..addPart('P');
      b.note(60, 4);
      final built = b.build();
      final s = const RoleAssigner().assign(
        built,
        piano,
        staffRoles: {
          built.parts.single.id: ['lh'],
        },
      );
      expect(s.parts.single.notes.single.role, 'lh');
    });

    test('two MIDI tracks of the same instrument merge, higher one on staff 1', () {
      final b = ScoreBuilder()
        ..addPart('Low', program: 0)
        ..addPart('High', program: 0);
      b.note(43, 4, part: 0);
      b.note(72, 4, part: 1);
      final built = b.build();
      final midi = built.copyWith(meta: built.meta.copyWith(source: SourceFormat.midi));
      final s = const RoleAssigner().assign(midi, piano);
      expect(s.parts.length, 1);
      expect(s.parts.single.staves.length, 2);
      expect({for (final n in s.parts.single.notes) n.pitch: (n.staff, n.role)}, {43: (1, 'lh'), 72: (0, 'rh')});
    });

    test('one-role profile puts everything on that role', () {
      final b = ScoreBuilder()..addPart('P');
      b.note(76, 1);
      final s = const RoleAssigner().assign(b.build(), Profiles.recorder());
      expect(s.parts.single.notes.single.role, 'melody');
    });
  });
}
