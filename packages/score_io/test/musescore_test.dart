import 'dart:convert';
import 'dart:typed_data';

import 'package:score_io/score_io.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

import 'support/normalize.dart';

Score mscx(String measures, {String part = ''}) => MuseScoreImporter().read(
  Uint8List.fromList(
    utf8.encode(
      '<museScore version="4.20"><Score><Division>480</Division><Part><Staff id="1"/>$part</Part>'
      '<Staff id="1">$measures</Staff></Score></museScore>',
    ),
  ),
);

String chord(int pitch, String type, [String extra = '']) =>
    '<Chord><durationType>$type</durationType>$extra<Note><pitch>$pitch</pitch></Note></Chord>';

void main() {
  group('features fixture', () {
    final s = MuseScoreImporter().read(fixture('features.mscx'), name: 'features.mscx');
    final p = s.parts.single;

    test('pickup from the len attribute and the meter', () {
      expect(s.measures.map((m) => m.length), [480, 1440, 1440, 1440, 1440]);
      expect(s.measures.first.implicit, isTrue);
      expect(s.measures.first.time, const TimeSignature(3, 4));
      expect(s.meta.title, 'Jumps');
    });

    test('markers and jumps give D.S. al coda', () {
      final order = [
        for (final seg in s.playbackOrder.segments)
          for (var m = seg.firstMeasure; m <= seg.lastMeasure; m++) m,
      ];
      expect(order, [0, 1, 2, 3, 1, 2, 4]);
      expect((s.repeats.marks.whereType<DalSegno>().single).al, JumpTarget.coda);
    });

    test('transposing instrument: written spelling, sounding pitch, written key', () {
      expect(p.transposeChromatic, -2);
      expect(s.measures.first.key, const KeySignature(2));
      final first = p.notes.first;
      expect(first.pitch, 72);
      expect(s.index.head(first.head!)!.spelling, const Spelling(Step.d, 5));
    });

    test('tempo with a dotted beat unit and words', () {
      final d = p.staves.single.directions.firstWhere((d) => d.kind == DirectionKind.tempoMark);
      expect((d.text, d.bpm, d.beatUnit), ('Andante', 60.0, const NotatedDuration(NoteValue.quarter, dots: 1)));
      expect(s.tempoMap.changes.single.bpm, closeTo(90, 1e-3));
    });

    test('location moves a voice forward and invisible rests stay hidden', () {
      final v2 = p.staves.single.measures[1].voices.firstWhere((v) => v.number == 2).elements;
      expect(v2.map((e) => (e.offset, e.runtimeType, e is Rest && e.hidden)), [
        (0, Rest, true),
        (480, Chord, false),
        (960, Rest, true),
      ]);
    });

    test('clef change inside a measure', () {
      final c = p.staves.single.measures[1].clefChanges.single;
      expect((c.offset, c.clef), (960, Clef.bass));
    });

    test('one-shot dynamics and combined articulations', () {
      final sfz = p.notes.firstWhere((n) => n.pitch == 53);
      expect(sfz.velocity, 112);
      final after = p.notes.firstWhere((n) => n.pitch == 52);
      expect(after.velocity, 80);
      final last = p.notes.last;
      expect((last.pitch, last.duration), (48, 1080));
    });
  });

  test('repeat counts and voltas with an end location', () {
    final s = mscx(
      '<Measure><startRepeat/><voice>${chord(60, 'whole')}</voice></Measure>'
      '<Measure><endRepeat>3</endRepeat><voice><Spanner type="Volta"><Volta><endings>1, 2</endings></Volta>'
      '<next><location><measures>1</measures></location></next></Spanner>${chord(62, 'whole')}</voice></Measure>'
      '<Measure><voice><Spanner type="Volta"><Volta><endings>3</endings></Volta>'
      '<next><location><measures>1</measures></location></next></Spanner>${chord(64, 'whole')}</voice></Measure>',
    );
    final order = [
      for (final seg in s.playbackOrder.segments)
        for (var m = seg.firstMeasure; m <= seg.lastMeasure; m++) m,
    ];
    expect(order, [0, 1, 0, 1, 0, 2]);
    expect(s.repeats.marks.whereType<RepeatEnd>().single.times, 3);
  });

  test('instrument clef for a lower staff and measure rests', () {
    final s = MuseScoreImporter().read(
      Uint8List.fromList(
        utf8.encode(
          '<museScore version="3.02"><Score><Part><Staff id="1"/><Staff id="2"/>'
          '<Instrument><clef staff="2">F</clef></Instrument></Part>'
          '<Staff id="1"><Measure><voice><TimeSig><sigN>3</sigN><sigD>4</sigD></TimeSig>'
          '<Rest><durationType>measure</durationType><duration>3/4</duration></Rest></voice></Measure></Staff>'
          '<Staff id="2"><Measure><voice>${chord(48, 'half', '<dots>1</dots>')}</voice></Measure></Staff>'
          '</Score></museScore>',
        ),
      ),
    );
    final p = s.parts.single;
    expect(p.staves.map((st) => st.clef), [Clef.treble, Clef.bass]);
    final rest = p.staves[0].measures[0].voices.single.elements.single as Rest;
    expect((rest.wholeMeasure, rest.duration), (true, const NotatedDuration(NoteValue.half, dots: 1)));
    expect(p.notes.single.staff, 1);
    expect(s.measures.single.length, 1440);
  });

  test('ornament names from versions 3 and 4', () {
    final s = mscx(
      '<Measure><voice>'
      '${chord(60, 'quarter', '<Articulation><subtype>ornamentShortTrill</subtype></Articulation>')}'
      '${chord(62, 'quarter', '<Ornament><subtype>ornamentTurnInverted</subtype></Ornament>')}'
      '${chord(64, 'quarter', '<Articulation><subtype>ornamentTurn</subtype></Articulation>')}'
      '${chord(65, 'quarter', '<Articulation><subtype>articMarcatoAbove</subtype></Articulation>')}'
      '</voice></Measure>',
    );
    final els = s.parts.single.staves.single.measures.single.voices.single.elements.cast<Chord>().toList();
    expect(els.take(3).map((c) => c.ornament), [Ornament.invertedMordent, Ornament.invertedTurn, Ornament.turn]);
    expect(els[3].articulations, {Articulation.marcato});
  });

  test('canRead', () {
    final m = MuseScoreImporter();
    expect(m.canRead(fixture('golden.mscz'), 'a.bin'), isTrue);
    expect(m.canRead(fixture('golden_v3.mscx'), 'a.txt'), isTrue);
    expect(m.canRead(fixture('golden.mxl'), 'a.mscz'), isFalse);
  });
}
