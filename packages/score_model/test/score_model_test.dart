import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

void main() {
  group('Spelling', () {
    test('pitch of C4 is 60 and spelling follows key', () {
      expect(const Spelling(Step.c, 4).pitch, 60);
      expect(Spelling.fromPitch(61, fifths: 2).name, 'C#4');
      expect(Spelling.fromPitch(61, fifths: -3).name, 'Db4');
      expect(Spelling.fromPitch(71, fifths: -7).name, 'Cb5');
      expect(Spelling.fromPitch(60, fifths: 7).name, 'B#3');
    });

    test('pitch names parse', () {
      expect(parsePitchName('A0'), 21);
      expect(parsePitchName('Bb3'), 58);
      expect(pitchName(108), 'C8');
    });
  });

  group('TempoMap', () {
    final map = TempoMap(480, [TempoChange.bpm(0, 120), TempoChange.bpm(960, 60)]);

    test('seconds across a tempo change', () {
      expect(map.secondsAt(960), closeTo(1.0, 1e-9));
      expect(map.secondsAt(1440), closeTo(2.0, 1e-9));
    });

    test('tickAtSeconds inverts secondsAt', () {
      for (final t in [0, 100, 960, 1200, 5000]) {
        expect(map.tickAtSeconds(map.secondsAt(t)), closeTo(t, 1e-6));
      }
    });
  });

  group('ScoreBuilder', () {
    test('note crossing a barline is tied and stays one event', () {
      final b = ScoreBuilder();
      b.addPart('Melody');
      b.note(60, 3);
      b.note(62, 2);
      final s = b.build();
      expect(s.measures.length, 2);
      final events = s.parts.single.notes;
      expect(events.map((e) => (e.pitch, e.start, e.duration)), [(60, 0, 1440), (62, 1440, 960)]);
      final m0 = s.parts.single.staves.single.measures[0].voices.single.elements;
      final m1 = s.parts.single.staves.single.measures[1].voices.single.elements;
      expect((m0.last as Chord).heads.single.tie, TieRole.start);
      expect((m1.first as Chord).heads.single.tie, TieRole.stop);
      expect(s.index.eventsOf((m0.last as Chord).heads.single.id).single.pitch, 62);
    });

    test('unrolled measures follow identity order', () {
      final b = ScoreBuilder(time: const TimeSignature(3, 4));
      b.addPart('x');
      for (var i = 0; i < 6; i++) {
        b.note(60 + i, 1);
      }
      final s = b.build();
      expect(s.unrolledMeasures.map((u) => u.performanceStart), [0, 1440]);
      expect(s.unrolledAt(1500)!.measure, 1);
      expect(s.beats().length, 6);
    });
  });

  test('codec round trip keeps every layer', () {
    final b = ScoreBuilder(key: const KeySignature(-1), title: 'T');
    b.addPart('Grand', staves: [Clef.treble, Clef.bass]);
    b.chord([60, 64, 67], 1, fingers: [1, 3, 5]);
    b.note(70, 0.5);
    b.rest(0.5);
    b.note(48, 2, staff: 1);
    final s = b.build();
    final back = ScoreCodec.decodeString(ScoreCodec.encodeString(s));
    expect(ScoreCodec.encode(back), ScoreCodec.encode(s));
    expect(back.parts.single.notes, s.parts.single.notes);
  });

  test('codec round trip keeps fretted positions', () {
    final b = ScoreBuilder()..addPart('Guitar');
    b.note(64, 1);
    final s = b.build().mapParts(
      (p) => p.copyWith(notes: [for (final n in p.notes) n.copyWith(stringNumber: 2, fret: 5)]),
    );
    final back = ScoreCodec.decodeString(ScoreCodec.encodeString(s)).parts.single.notes.single;
    expect((back.stringNumber, back.fret), (2, 5));
  });

  test('stale schema is rejected', () {
    final j = ScoreCodec.encode((ScoreBuilder()..addPart('x')).build())..['schema'] = 0;
    expect(() => ScoreCodec.decode(j), throwsA(isA<SchemaMismatch>()));
  });
}
