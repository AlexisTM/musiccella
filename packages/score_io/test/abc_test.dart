import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:score_io/score_io.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

Score abc(String text, {int tune = 0}) =>
    AbcImporter(tune: tune).read(Uint8List.fromList(utf8.encode(text)), name: 't.abc');

String tune(String body, {String head = 'M:4/4\nL:1/8\nK:C'}) => 'X:1\nT:t\n$head\n$body\n';

/// Measures of one voice as `name/duration` tokens, `r` for rests.
List<String> bars(Score s, {int part = 0, int staff = 0, int voice = 1}) => [
  for (final m in s.parts[part].staves[staff].measures)
    m.voices
        .where((v) => v.number == voice)
        .expand((v) => v.elements)
        .map((e) {
          final d = e.duration;
          final dur = '${d.value.name}${'.' * d.dots}${d.tuplet == null ? '' : '/${d.tuplet}'}';
          if (e is Rest) {
            final mark = e.hidden ? 'x' : (e.wholeMeasure ? 'Z' : 'r');
            return '$mark/$dur';
          }
          final c = e as Chord;
          return '${c.grace ? 'g:' : ''}${c.heads.map((h) => h.spelling.name).join('+')}/$dur';
        })
        .join(' '),
];

List<int> playOrder(Score s) => [
  for (final seg in s.playbackOrder.segments)
    for (var m = seg.firstMeasure; m <= seg.lastMeasure; m++) m,
];

void main() {
  test('tune titles and tune selection in a multi-tune file', () {
    const text =
        'Some file notes\n\nX:1\nT:First\nK:C\nCDEF|\n\nX:2\nT:Second\nT:Subtitle\nK:G\nGABc|\n\nX:3\nK:D\nD4|\n';
    expect(AbcImporter.tuneTitles(text), ['First', 'Second', '']);
    final s = abc(text, tune: 1);
    expect(s.meta.title, 'Second');
    expect(s.measures.first.key, const KeySignature(1));
    expect(() => abc(text, tune: 5), throwsA(isA<ImportException>()));
  });

  test('pitches, octave marks, accidentals for the rest of the bar, key signature', () {
    final s = abc(tune('C, c c\' ^F F | F _B =B B2 |', head: 'M:4/4\nL:1/8\nK:G'));
    expect(bars(s), [
      'C3/eighth C5/eighth C6/eighth F#4/eighth F#4/eighth',
      'F#4/eighth Bb4/eighth B4/eighth B4/quarter',
    ]);
    expect(s.parts.single.notes.map((n) => n.pitch), [48, 72, 84, 66, 66, 66, 70, 71, 71]);
  });

  test('lengths, broken rhythm, ties and chords', () {
    final s = abc(tune('C2 D/E/ F3/G/ | A>B c<d [CEG]2 [C2E2G2] | [CE]4- [CE]4 |'));
    expect(bars(s), [
      'C4/quarter D4/sixteenth E4/sixteenth F4/eighth. G4/sixteenth',
      'A4/eighth. B4/sixteenth C5/sixteenth D5/eighth. C4+E4+G4/quarter C4+E4+G4/quarter',
      'C4+E4/half C4+E4/half',
    ]);
    final tied = s.parts.single.notes.where((n) => n.pitch == 64 && n.start >= 1200 + 1920).single;
    expect(tied.duration, 1920);
  });

  test('tuplets in both notations', () {
    final s = abc(tune('(3CDE (3:2:2F2G2 A2 | (5CDEFG z3 |'));
    expect(bars(s)[0], 'C4/eighth/3:2 D4/eighth/3:2 E4/eighth/3:2 F4/quarter/3:2 G4/quarter/3:2 A4/quarter');
    final notes = s.parts.single.notes;
    expect(notes.take(5).map((n) => n.start), [0, 160, 320, 480, 800]);
    expect(bars(s)[1].split(' ').first, 'C4/eighth/5:2');
  });

  test('rests: visible, invisible and multi-bar', () {
    final s = abc(tune('z2 x2 C4 | Z2 | D8 |'));
    expect(bars(s)[0], 'r/quarter x/quarter C4/half');
    expect(bars(s)[1], 'Z/whole');
    expect(bars(s)[2], 'Z/whole');
    expect(bars(s)[3], 'D4/whole');
    expect(s.measures.length, 4);
  });

  test('decorations, fingering inside chords, grace notes', () {
    final s = abc(
      tune(
        '!p!T C2 !mordent!D2 !turn!E2 ~F2 | .G2 !tenuto!A2 !accent!B2 H c2 | '
        '{/B}c4 {AB}c4 | [!5!C,!3!E,!1!G,]8 |',
      ),
    );
    final m0 = s.parts.single.staves.single.measures[0].voices.single.elements.cast<Chord>();
    expect(m0.map((c) => c.ornament), [Ornament.trill, Ornament.mordent, Ornament.turn, Ornament.turn]);
    final m1 = s.parts.single.staves.single.measures[1].voices.single.elements.cast<Chord>();
    expect(m1.map((c) => c.articulations.single), [
      Articulation.staccato,
      Articulation.tenuto,
      Articulation.accent,
      Articulation.fermata,
    ]);
    final m2 = s.parts.single.staves.single.measures[2].voices.single.elements.cast<Chord>().toList();
    expect(m2.map((c) => (c.grace, c.graceSlash)), [
      (true, true),
      (false, false),
      (true, false),
      (true, false),
      (false, false),
    ]);
    final chord = s.parts.single.staves.single.measures[3].voices.single.elements.single as Chord;
    expect(chord.heads.map((h) => (h.spelling.name, h.finger)), [('C3', 5), ('E3', 3), ('G3', 1)]);
    expect(s.parts.single.staves.single.directions.first.text, 'p');
    final graces = s.parts.single.notes.where((n) => n.ornament && n.start < 3840 * 2 && n.start >= 3840 - 200);
    expect(graces.isNotEmpty, isTrue);
  });

  test('inline fields change key, meter, unit and tempo mid tune', () {
    final s = abc(
      tune('C2 D2 E2 F2 | [K:D][M:3/4][L:1/4] F G A | [Q:1/4=60] F3 |', head: 'M:4/4\nL:1/8\nQ:1/4=120\nK:C'),
    );
    expect(s.measures[1].key, const KeySignature(2));
    expect(s.measures[1].time, const TimeSignature(3, 4));
    expect(s.measures[1].length, 1440);
    expect(bars(s)[1], 'F#4/quarter G4/quarter A4/quarter');
    expect(s.tempoMap.changes.map((c) => (c.at, c.bpm.round())), [(0, 120), (1920 + 1440, 60)]);
  });

  test('tempo forms and default unit length', () {
    expect(abc(tune('C4|', head: 'M:6/8\nQ:3/8=60\nK:C')).tempoMap.changes.single.bpm, closeTo(90, 1e-3));
    final words = abc(tune('C4|', head: 'M:2/4\nQ:"Allegro" 1/4=132\nK:C'));
    final d = words.parts.single.staves.single.directions.single;
    expect((d.kind, d.text, d.bpm), (DirectionKind.tempoMark, 'Allegro', 132.0));
    expect(bars(words).first, 'C4/quarter');
    expect(abc(tune('C4|', head: 'M:C|\nK:C')).measures.first.time, const TimeSignature(2, 2));
  });

  test('keys with modes, clefs and octave shifts', () {
    expect(abc(tune('C|', head: 'K:Dmix')).measures.first.key, const KeySignature(1));
    expect(abc(tune('C|', head: 'K:Am')).measures.first.key, const KeySignature(0, KeyMode.minor));
    expect(abc(tune('C|', head: 'K:F# minor')).measures.first.key, const KeySignature(3, KeyMode.minor));
    expect(abc(tune('C|', head: 'K:Bb')).measures.first.key, const KeySignature(-2));
    final bass = abc(tune('C,4|', head: 'L:1/4\nK:C clef=bass'));
    expect(bass.parts.single.staves.single.clef, Clef.bass);
    final shifted = abc(tune('c|', head: 'K:G clef=treble octave=-1'));
    expect(shifted.parts.single.notes.single.pitch, 60);
    final explicitKey = abc(tune('F c|', head: 'K:D exp ^f'));
    expect(explicitKey.parts.single.notes.map((n) => n.pitch), [66, 72]);
  });

  test('%%score braces make one part with a staff per voice', () {
    final s = abc(
      'X:1\nT:t\nM:4/4\nL:1/4\n%%score {(S A) | B} D\nV:S\nV:A\nV:B clef=bass\nV:D\nK:C\n'
      'V:S\nc d e f|\nV:A\nA B c d|\nV:B\nC, D, E, F,|\nV:D\nG A B c|\n',
    );
    expect(s.parts.length, 2);
    expect(s.parts[0].staves.length, 2);
    expect(s.parts[0].staves[0].measures[0].voices.map((v) => v.number), [1, 2]);
    expect(s.parts[0].staves[1].clef, Clef.bass);
    expect(s.parts[1].staves.length, 1);
    expect(s.parts[0].notes.where((n) => n.staff == 1).map((n) => n.pitch), [48, 50, 52, 53]);
  });

  test('without %%score every voice is a part, and no voice means one part', () {
    final s = abc('X:1\nT:t\nM:4/4\nL:1/4\nK:C\nV:1\nc d e f|\nV:2\nC D E F|\n');
    expect(s.parts.length, 2);
    expect(abc(tune('CDEF GABc|')).parts.single.staves.length, 1);
  });

  test('voice overlay adds a second voice in the bar', () {
    final s = abc(tune('c4 B4 & E8 | c8 |'));
    expect(bars(s, voice: 1)[0], 'C5/half B4/half');
    expect(bars(s, voice: 2)[0], 'E4/whole');
    expect(s.parts.single.notes.firstWhere((n) => n.pitch == 64).voice, 2);
  });

  test('repeats and endings', () {
    final s = abc(tune('C8 |: D8 |1 E8 :|2 F8 |] G8 |'));
    expect(playOrder(s), [0, 1, 2, 1, 3, 4]);
    final s2 = abc(tune('|: C8 :|: D8 :: E8 :| F8 |'));
    expect(playOrder(s2), [0, 0, 1, 1, 2, 2, 3]);
  });

  test('pickup bar is implicit', () {
    final s = abc(tune('G2 | c8 | c6 |'));
    expect(s.measures.map((m) => (m.length, m.implicit)), [(480, true), (1920, false), (1440, true)]);
  });

  test('D.C. al fine and D.S. al coda from decorations', () {
    final dc = abc(tune('C8 | D8 !fine!| E8 !D.C.alfine!|]'));
    expect(playOrder(dc), [0, 1, 2, 0, 1]);
    final ds = abc(tune('C8 | !segno!D8 | E8 !dacoda!| F8 !D.S.alcoda!| !coda!G8 |]'));
    expect(playOrder(ds), [0, 1, 2, 3, 1, 2, 4]);
    final words = abc(tune('C8 | D8 "^Fine"| E8 "^D.C. al Fine"|]'));
    expect(playOrder(words), [0, 1, 2, 0, 1]);
  });

  test('pedal decorations', () {
    final s = abc(tune('!ped!C4 D4 | !ped-up!E8 |'));
    expect(s.parts.single.controls.map((c) => (c.at, c.value)), [(0, 127), (1920, 0)]);
  });

  test('UTF-8 titles survive', () {
    expect(abc('X:1\nT:Für Elise\nK:Am\nA|\n').meta.title, 'Für Elise');
  });

  group('built-in content', () {
    final root = Directory('../../app/assets');
    final files = <String, String>{};
    if (root.existsSync()) {
      for (final f in Directory('${root.path}/library').listSync().whereType<File>()) {
        if (f.path.endsWith('.abc')) files[f.uri.pathSegments.last] = f.readAsStringSync();
      }
      for (final f in Directory('${root.path}/curriculum/lessons').listSync().whereType<File>()) {
        final text = f.readAsStringSync();
        var k = 0;
        for (final m in RegExp(r'abc: \|\n((?:      .*\n|\s*\n)+)').allMatches(text)) {
          files['${f.uri.pathSegments.last}#${k++}'] = m[1]!
              .split('\n')
              .map((l) => l.length >= 6 ? l.substring(6) : l.trim())
              .join('\n');
        }
      }
    }

    test('every tune imports with notes linked to heads', () {
      expect(files, isNotEmpty);
      for (final e in files.entries) {
        final s = abc(e.value);
        final notes = s.parts.expand((p) => p.notes).toList();
        expect(notes, isNotEmpty, reason: e.key);
        for (final n in notes.where((n) => !n.ornament)) {
          expect(s.index.head(n.head!), isNotNull, reason: e.key);
        }
        for (final m in s.measures) {
          expect(m.length, greaterThan(0), reason: e.key);
        }
      }
    }, skip: root.existsSync() ? false : 'app assets not present');

    test('two-staff lessons map RH and LH voices to treble and bass staves', () {
      final s = abc(files['twinkle-twinkle.abc']!);
      final p = s.parts.single;
      expect(p.staves.map((st) => st.clef), [Clef.treble, Clef.bass]);
      expect(s.measures.first.key, const KeySignature(0));
      expect(s.tempoMap.changes.single.bpm, closeTo(96, 1e-3));
      final first = p.staves[0].measures[0].voices.single.elements.first as Chord;
      expect(first.heads.single.finger, 1);
    }, skip: root.existsSync() ? false : 'app assets not present');
  });
}
