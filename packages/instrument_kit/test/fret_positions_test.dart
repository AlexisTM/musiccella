import 'package:instrument_kit/instrument_kit.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

List<NoteEvent> _arrange(Score s) => const GuitarArranger().arrange(s).parts.first.notes;

List<(int, int)> _positions(Iterable<NoteEvent> notes) => [for (final n in notes) (n.stringNumber!, n.fret!)];

void main() {
  group('GuitarArranger', () {
    test('a C major scale stays in open position', () {
      final b = ScoreBuilder()..addPart('P');
      for (final p in [48, 50, 52, 53, 55, 57, 59, 60]) {
        b.note(p, 1);
      }
      final notes = _arrange(b.build());
      expect(_positions(notes), [(5, 3), (4, 0), (4, 2), (4, 3), (3, 0), (3, 2), (2, 0), (2, 1)]);
    });

    test('a C chord lands as x32010', () {
      final b = ScoreBuilder()..addPart('P');
      b.chord([48, 52, 55, 60, 64], 4);
      final notes = [..._arrange(b.build())]..sort((a, b) => a.pitch - b.pitch);
      expect(_positions(notes), [(5, 3), (4, 2), (3, 0), (2, 1), (1, 0)]);
    });

    test('a melody over a held open bass never takes its string', () {
      final b = ScoreBuilder()..addPart('P');
      b.note(45, 4, voice: 2);
      for (final p in [57, 59, 60, 62]) {
        b.note(p, 1);
      }
      final notes = _arrange(b.build());
      final bass = notes.firstWhere((n) => n.pitch == 45);
      for (final n in notes.where((n) => n != bass)) {
        expect(n.stringNumber, isNot(bass.stringNumber), reason: 'pitch ${n.pitch}');
      }
    });

    test('notes below the neck move up an octave', () {
      final b = ScoreBuilder()..addPart('P', staves: [Clef.bass]);
      b.note(28, 1);
      b.note(36, 1);
      final notes = _arrange(b.build());
      expect([for (final n in notes) n.pitch], [40, 48]);
      expect(notes.every((n) => n.fret != null), isTrue);
    });

    test('unison doubles merge and an onset never holds more notes than strings', () {
      final b = ScoreBuilder()..addPart('P', staves: [Clef.treble, Clef.bass]);
      b.chord([60, 64, 67, 72, 76, 79], 2);
      b.chord([36, 48, 52], 2, staff: 1);
      final notes = _arrange(b.build());
      expect(notes.length, lessThanOrEqualTo(6));
      expect({for (final n in notes) n.stringNumber}.length, notes.length);
      expect(notes.map((n) => n.pitch), containsAll([79, 48]), reason: 'top and bottom kept, 36 folded to 48');
    });

    test('positions a score gives are kept', () {
      final b = ScoreBuilder()..addPart('P');
      b.note(64, 1);
      final s = b.build();
      final given = s.mapParts(
        (p) => p.copyWith(notes: [for (final n in p.notes) n.copyWith(stringNumber: 2, fret: 5)]),
      );
      expect(_positions(_arrange(given)), [(2, 5)]);
    });

    test('a 2000-note piece arranges quickly', () {
      final b = ScoreBuilder()..addPart('P', staves: [Clef.treble, Clef.bass]);
      const melody = [64, 66, 67, 69, 71, 72, 74, 76, 74, 72, 71, 69];
      for (var i = 0; i < 1000; i++) {
        b.note(melody[i % melody.length], 0.5);
      }
      for (var i = 0; i < 250; i++) {
        b.chord([40 + i % 5, 47 + i % 5, 52 + i % 5, 55 + i % 3], 2, staff: 1);
      }
      final s = b.build();
      final watch = Stopwatch()..start();
      final notes = const GuitarArranger().arrange(s).parts.first.notes;
      watch.stop();
      expect(notes.every((n) => n.fret != null), isTrue);
      expect(watch.elapsedMilliseconds, lessThan(200));
    });
  });

  group('FretboardLayout', () {
    test('the open column comes first and frets fill the rest in order', () {
      final l = FretboardLayout(firstFret: 1, lastFret: 5);
      expect(l.cells.first.fret, 0);
      expect(l.cells.last.right, closeTo(1, 1e-9));
      for (var i = 1; i < l.cells.length - 1; i++) {
        expect(l.cells[i].width, greaterThan(l.cells[i + 1].width), reason: 'frets narrow up the neck');
      }
    });

    test('fitting covers the frets the notes use', () {
      final l = FretboardLayout.fitting(const [
        NoteEvent(id: 1, pitch: 69, start: 0, duration: 1, stringNumber: 1, fret: 5),
        NoteEvent(id: 2, pitch: 73, start: 0, duration: 1, stringNumber: 1, fret: 9),
      ]);
      expect(l.shows(5), isTrue);
      expect(l.shows(9), isTrue);
    });
  });
}
