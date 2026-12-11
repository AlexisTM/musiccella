import 'package:instrument_kit/instrument_kit.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

const _range = PitchRange(72, 98);

Part _arrange(Score s) => const RecorderArranger().arrange(s, s.parts.first.id, _range).parts.first;

List<NoteEvent> _line(Part p) => [
  for (final n in p.notes)
    if (n.role != 'acc') n,
];

void main() {
  group('RecorderArranger', () {
    test('keeps the top note of each chord as one line', () {
      final b = ScoreBuilder()..addPart('P');
      b.chord([72, 76, 79], 1);
      b.chord([74, 77, 81], 1);
      final p = _arrange(b.build());
      expect([for (final n in _line(p)) n.pitch], [79, 81]);
      expect(p.notes.where((n) => n.role == 'acc'), hasLength(4), reason: 'the rest is left to the app');
    });

    test('a lower note under a held one is not the line, and a higher one cuts it', () {
      final b = ScoreBuilder()..addPart('P');
      b.note(84, 2);
      b.note(79, 1, voice: 2);
      b.note(77, 1, voice: 2);
      final p = _arrange(b.build());
      expect([for (final n in _line(p)) n.pitch], [84]);

      final c = ScoreBuilder()..addPart('P');
      c.note(76, 2, voice: 2);
      c.rest(1);
      c.note(84, 1);
      final q = _arrange(c.build());
      final line = _line(q);
      expect([for (final n in line) n.pitch], [76, 84]);
      expect(line.first.end, lessThanOrEqualTo(line.last.start), reason: 'one note at a time');
    });

    test('a melody below the range moves up an octave as a block, written an octave below it', () {
      final b = ScoreBuilder()..addPart('P');
      for (final p in [60, 62, 64, 65, 67]) {
        b.note(p, 1);
      }
      final p = _arrange(b.build());
      expect([for (final n in _line(p)) n.pitch], [72, 74, 76, 77, 79]);
      final heads = {
        for (final st in p.staves)
          for (final m in st.measures)
            for (final v in m.voices)
              for (final e in v.elements)
                if (e is Chord)
                  for (final h in e.heads) h.id: h.spelling.pitch,
      };
      for (final n in p.notes) {
        expect(heads[n.head], n.pitch - 12, reason: 'soprano recorder parts are written an octave down');
      }
    });

    test('a sounding C5 is written as C4 and still sounds C5', () {
      final b = ScoreBuilder()..addPart('P');
      b.note(72, 1);
      final p = _arrange(b.build());
      final head = p.staves.first.measures.first.voices.first.elements.whereType<Chord>().first.heads.single;
      expect(p.notes.single.pitch, 72);
      expect(head.spelling.pitch, 60);
    });

    test('a unison double of the line sounds once', () {
      final b = ScoreBuilder()..addPart('P');
      b.note(76, 1);
      b.note(76, 1, voice: 2);
      b.note(72, 1, voice: 3);
      final p = _arrange(b.build());
      expect([for (final n in p.notes) (n.pitch, n.role == 'acc')], unorderedEquals([(76, false), (72, true)]));
    });

    test('a note still outside after the block move folds on its own', () {
      final b = ScoreBuilder()..addPart('P');
      for (final p in [72, 74, 76, 100]) {
        b.note(p, 1);
      }
      expect([for (final n in _line(_arrange(b.build()))) n.pitch], [72, 74, 76, 88]);
    });
  });

  group('RecorderFingering', () {
    test('covers the whole written range C5 to D7 and nothing outside the chart', () {
      for (var p = 72; p <= 98; p++) {
        expect(RecorderFingering.of(p), isNotNull, reason: '$p');
      }
      expect(RecorderFingering.of(71), isNull);
      expect(RecorderFingering.of(104), isNull);
    });

    test('low C closes everything and low D leaves hole 7 open', () {
      final c = RecorderFingering.of(72)!;
      expect(c.thumb, HoleState.closed);
      expect(c.front, everyElement(HoleState.closed));
      final d = RecorderFingering.of(74)!;
      expect(d.front.take(6), everyElement(HoleState.closed));
      expect(d.front[6], HoleState.open);
      expect(RecorderFingering.of(73)!.front[6], HoleState.half, reason: 'C sharp covers one of the double holes');
    });

    test('baroque F, the upper octave pinch and the open thumb notes', () {
      final f = RecorderFingering.of(77)!;
      expect(f.front[4], HoleState.open);
      expect(f.front.skip(5), everyElement(HoleState.closed));
      expect(RecorderFingering.of(88)!.thumb, HoleState.half);
      expect(RecorderFingering.of(85)!.thumb, HoleState.open);
      expect(RecorderFingering.of(97)!.bellClosed, isTrue);
    });
  });
}
