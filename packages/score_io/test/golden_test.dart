import 'package:score_io/score_io.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

import 'support/normalize.dart';

void main() {
  final abc = AbcImporter().read(fixture('golden.abc'), name: 'golden.abc');
  final reference = normalize(abc);

  final others = {
    'MusicXML': () => MusicXmlImporter().read(fixture('golden.musicxml'), name: 'golden.musicxml'),
    'MusicXML compressed': () => MusicXmlImporter().read(fixture('golden.mxl'), name: 'golden.mxl'),
    'MuseScore 4': () => MuseScoreImporter().read(fixture('golden_v4.mscx'), name: 'golden_v4.mscx'),
    'MuseScore 3': () => MuseScoreImporter().read(fixture('golden_v3.mscx'), name: 'golden_v3.mscx'),
    'MuseScore zipped': () => MuseScoreImporter().read(fixture('golden.mscz'), name: 'golden.mscz'),
  };

  group('same tune in every notation format', () {
    for (final e in others.entries) {
      test('${e.key} equals ABC in both layers', () {
        final s = e.value();
        final n = normalize(s);
        expect(n['measures'], reference['measures']);
        expect(n['repeats'], reference['repeats']);
        expect(n['order'], reference['order']);
        expect(n['tempo'], reference['tempo']);
        expect(n['ppq'], reference['ppq']);
        final parts = n['parts'] as List;
        final refParts = reference['parts'] as List;
        expect(parts.length, refParts.length);
        for (var p = 0; p < parts.length; p++) {
          final a = parts[p] as Map, b = refParts[p] as Map;
          expect(a['staves'], b['staves'], reason: 'notation layer');
          expect(a['notes'], b['notes'], reason: 'performance layer');
          expect(a['controls'], b['controls']);
          expect(a['transpose'], b['transpose']);
        }
        expect(n, reference);
      });
    }
  });

  group('golden tune reads as written', () {
    test('measures, pickup and repeats', () {
      expect(abc.ticksPerQuarter, 480);
      expect(abc.measures.map((m) => m.length), [480, 1920, 1920, 1920, 1920, 1920]);
      expect(abc.measures.first.implicit, isTrue);
      expect(abc.measures.first.key, const KeySignature(1));
      expect(abc.playbackOrder.segments.map((s) => (s.firstMeasure, s.lastMeasure, s.pass)), [
        (0, 3, 1),
        (1, 2, 2),
        (4, 5, 1),
      ]);
      expect(abc.repeats.marks.whereType<Volta>().map((v) => (v.measure, v.lastMeasure, v.passes.join())), [
        (3, 3, '1'),
        (4, 4, '2'),
      ]);
    });

    test('performance: tempo, dynamics, articulations, ornaments, pedal', () {
      expect(abc.tempoMap.changes.single.bpm, closeTo(96, 1e-6));
      final notes = abc.parts.single.notes;
      final pickup = notes.first;
      expect((pickup.pitch, pickup.start, pickup.duration, pickup.velocity), (74, 0, 480, 49));
      final staccato = notes.firstWhere((n) => n.pitch == 76 && n.start == 480 + 480);
      expect(staccato.duration, 240);
      final trill = notes.where((n) => n.start >= 1440 && n.start < 1920 && n.staff == 0).toList();
      expect(trill.map((n) => n.pitch), [74, 76, 74, 76, 74, 76, 74, 76]);
      expect(trill.where((n) => !n.ornament).single.head, isNotNull);
      final grace = notes.firstWhere((n) => n.ornament && n.pitch == 74 && n.start < 2400 && n.start > 2300);
      expect(grace.start + grace.duration, 2400);
      final accent = notes.firstWhere((n) => n.pitch == 72 && n.start == 2400);
      expect(accent.velocity, 49 + 16);
      final tied = notes.where((n) => n.pitch == 79 && n.start == 10080 + 960).single;
      expect(tied.duration, 960 + 480);
      expect(notes.where((n) => n.start >= 10080).every((n) => n.velocity >= 96 || n.ornament), isTrue);
      expect(abc.parts.single.controls.map((c) => (c.at, c.value)), [(480, 127), (2400, 0), (6240, 127), (8160, 0)]);
      expect(notes.where((n) => n.pitch == 76 && n.duration == 240).map((n) => n.pass), [1, 2]);
    });

    test('every head of a sounding note is linked', () {
      final idx = abc.index;
      for (final n in abc.parts.single.notes.where((n) => !n.ornament)) {
        expect(idx.head(n.head!)!.spelling.pitch, n.pitch);
      }
    });
  });

  test('MIDI export re-imported gives the same performance', () {
    final bytes = const MidiExporter().write(abc);
    final back = MidiImporter().read(bytes, name: 'golden.mid');
    expect(soundOf(back), soundOf(abc));
  });
}
