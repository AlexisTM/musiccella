import 'dart:convert';
import 'dart:typed_data';

import 'package:score_io/score_io.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

import 'support/normalize.dart';

Score xml(String body, {String attrs = '<divisions>2</divisions>'}) => MusicXmlImporter().read(
  Uint8List.fromList(
    utf8.encode(
      '<score-partwise><part-list><score-part id="P"><part-name>x</part-name>'
      '</score-part></part-list><part id="P"><measure number="1"><attributes>$attrs</attributes>'
      '$body</measure></part></score-partwise>',
    ),
  ),
);

String note(String step, int octave, int duration, String type, [String extra = '']) =>
    '<note><pitch><step>$step</step><octave>$octave</octave></pitch><duration>$duration</duration>'
    '<voice>1</voice><type>$type</type>$extra</note>';

void main() {
  test('timewise files read like partwise ones', () {
    final a = MusicXmlImporter().read(fixture('golden.musicxml'));
    final b = MusicXmlImporter().read(fixture('golden_timewise.musicxml'));
    expect(normalize(b), normalize(a));
  });

  group('features fixture', () {
    final s = MusicXmlImporter().read(fixture('features.musicxml'), name: 'features.musicxml');
    final flute = s.parts[0];
    final clarinet = s.parts[1];

    test('jumps from words and signs: D.S. al coda', () {
      expect(s.repeats.marks.map((m) => '${m.runtimeType}${m.measure}'), ['Segno1', 'ToCoda2', 'DalSegno3', 'Coda4']);
      expect((s.repeats.marks[2] as DalSegno).al, JumpTarget.coda);
      final order = [
        for (final seg in s.playbackOrder.segments)
          for (var m = seg.firstMeasure; m <= seg.lastMeasure; m++) m,
      ];
      expect(order, [0, 1, 2, 3, 1, 2, 4, 5]);
    });

    test('tempo words and sound tempo', () {
      final d = flute.staves.single.directions.firstWhere((d) => d.kind == DirectionKind.tempoMark);
      expect((d.at, d.text, d.bpm), (0, 'Allegro', 132.0));
      expect(s.tempoMap.changes.single.bpm, closeTo(132, 1e-3));
    });

    test('ornaments and articulations', () {
      final m0 = flute.staves.single.measures[0].voices.single.elements.cast<Chord>().toList();
      expect(m0.take(3).map((c) => c.ornament), [Ornament.invertedMordent, Ornament.turn, Ornament.invertedTurn]);
      expect(m0[3].articulations, {Articulation.marcato});
      final m1 = flute.staves.single.measures[1].voices.single.elements.cast<Chord>().toList();
      expect(m1.map((c) => c.articulations.single), [Articulation.staccatissimo, Articulation.tenuto]);
      final g = flute.notes.firstWhere((n) => n.pitch == 79 && n.start == 1920);
      expect(g.duration, 240);
      final upper = flute.notes.where((n) => n.start < 480).map((n) => n.pitch).toList();
      expect(upper.take(3), [72, 74, 72]);
    });

    test('pedal start, change and stop on every pass', () {
      expect(flute.controls.map((c) => (c.at, c.value)), [
        (1920, 127),
        (2880, 0),
        (2880, 127),
        (3840, 0),
        (7200, 127),
        (8160, 0),
        (8160, 127),
        (9120, 0),
      ]);
    });

    test('key, time and clef changes', () {
      expect(s.measures[3].time, const TimeSignature(3, 4));
      expect(s.measures[3].key, const KeySignature(1));
      expect(s.measures[3].length, 1440);
      final change = flute.staves.single.measures[3].clefChanges.single;
      expect((change.offset, change.clef), (480, Clef.bass));
    });

    test('transposing part sounds a tone lower and the key comes from a concert part', () {
      expect(clarinet.transposeChromatic, -2);
      expect(s.measures.first.key, KeySignature.cMajor);
      final n = clarinet.notes.single;
      expect(n.pitch, 72);
      expect(s.index.head(n.head!)!.spelling, const Spelling(Step.d, 5));
      final rest = clarinet.staves.single.measures[1].voices.single.elements.single as Rest;
      expect(rest.wholeMeasure, isTrue);
    });

    test('forward in a second voice leaves hidden rests', () {
      final v2 = flute.staves.single.measures[5].voices.firstWhere((v) => v.number == 2).elements;
      expect(v2.map((e) => (e.offset, e is Rest && e.hidden)), [(0, true), (480, false), (960, true)]);
    });
  });

  test('tick base is the lcm of all divisions, at least 480', () {
    final a = xml(
      '${note('C', 4, 3, 'quarter')}<attributes><divisions>8</divisions></attributes>'
      '${note('D', 4, 8, 'quarter')}${note('E', 4, 16, 'half')}',
      attrs: '<divisions>3</divisions>',
    );
    expect(a.ticksPerQuarter, 480);
    expect(a.parts.single.notes.map((n) => (n.start, n.duration)), [(0, 480), (480, 480), (960, 960)]);
    final b = xml(note('C', 4, 4000, 'whole'), attrs: '<divisions>1000</divisions>');
    expect(b.ticksPerQuarter, 1000);
    final c = xml(note('C', 4, 28, 'whole'), attrs: '<divisions>7</divisions>');
    expect(c.ticksPerQuarter, 483);
  });

  test('files without beam elements are beamed by beat', () {
    final s = xml(
      [
            for (final st in ['C', 'D', 'E', 'F']) note(st, 5, 1, 'eighth'),
          ].join() +
          note('G', 5, 4, 'half'),
    );
    final beams = s.parts.single.staves.single.measures.single.voices.single.elements.cast<Chord>().map((c) => c.beam);
    expect(beams, [BeamRole.begin, BeamRole.end, BeamRole.begin, BeamRole.end, BeamRole.none]);
  });

  test('ties, chords and fingering on chord notes', () {
    final s = xml(
      '<note><pitch><step>C</step><octave>4</octave></pitch><duration>8</duration><tie type="start"/>'
      '<voice>1</voice><type>whole</type><notations><technical><fingering>1</fingering></technical></notations></note>'
      '<note><chord/><pitch><step>E</step><octave>4</octave></pitch><duration>8</duration>'
      '<voice>1</voice><type>whole</type><notations><technical><fingering>3</fingering></technical></notations></note>'
      '</measure><measure number="2">'
      '<note><pitch><step>C</step><octave>4</octave></pitch><duration>8</duration><tie type="stop"/>'
      '<voice>1</voice><type>whole</type></note>',
      attrs: '<divisions>2</divisions><time><beats>4</beats><beat-type>4</beat-type></time>',
    );
    final c = s.parts.single.staves.single.measures[0].voices.single.elements.single as Chord;
    expect(c.heads.map((h) => (h.spelling.name, h.finger, h.tie)), [('C4', 1, TieRole.start), ('E4', 3, TieRole.none)]);
    expect(s.parts.single.notes.map((n) => (n.pitch, n.duration)), [(60, 3840), (64, 1920)]);
  });

  test('soft and sostenuto pedals are their own pedal kinds', () {
    final s = xml(
      '<direction><direction-type><words>una corda</words></direction-type><sound soft-pedal="yes"/></direction>'
      '<direction><direction-type><pedal type="sostenuto"/></direction-type></direction>'
      '${note('C', 4, 4, 'half')}'
      '<direction><direction-type><pedal type="stop"/></direction-type><sound sostenuto-pedal="no"/></direction>'
      '<direction><direction-type><words>tre corde</words></direction-type><sound soft-pedal="no"/></direction>'
      '${note('D', 4, 4, 'half')}',
    );
    final pedals = s.parts.single.staves.single.directions.where((d) => d.kind == DirectionKind.pedal);
    expect(pedals.map((d) => (d.at, d.pedal, d.pedalKind, d.text)), [
      (0, PedalMark.start, ControlKind.soft, null),
      (0, PedalMark.start, ControlKind.sostenuto, null),
      (960, PedalMark.stop, ControlKind.sostenuto, null),
      (960, PedalMark.stop, ControlKind.soft, null),
    ]);
    expect(s.parts.single.controls.map((c) => (c.at, c.kind, c.value)), [
      (0, ControlKind.soft, 127),
      (0, ControlKind.sostenuto, 127),
      (960, ControlKind.sostenuto, 0),
      (960, ControlKind.soft, 0),
    ]);
  });

  test('canRead sniffs content, not only the extension', () {
    final m = MusicXmlImporter();
    expect(m.canRead(fixture('golden.musicxml'), 'whatever.txt'), isTrue);
    expect(m.canRead(fixture('golden.mxl'), 'x.zip'), isTrue);
    expect(m.canRead(fixture('golden.mscz'), 'x.mxl'), isFalse);
    expect(m.canRead(fixture('golden_v4.mscx'), 'x.xml'), isFalse);
  });
}
