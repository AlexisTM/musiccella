import 'package:practice_engine/practice_engine.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  test('a few slow notes in one staff are the easiest there is', () {
    final s = buildScore((b) {
      for (final p in [60, 62, 64, 62, 60, 62, 64, 60]) {
        b.note(p, 1);
      }
    }, bpm: 80);
    final c = Complexity.of(s);
    expect(c.score, lessThan(2));
    expect(c.difficulty, Difficulty.easy);
  });

  test('fast sixteenths in both staves with chords and leaps are very hard', () {
    final s = buildScore((b) {
      for (var i = 0; i < 64; i++) {
        b.note(72 + (i * 7) % 19, 0.25);
        if (i.isEven) b.chord([36 + (i * 5) % 12, 43 + (i * 5) % 12, 50 + (i * 3) % 7], 0.5, staff: 1);
      }
    }, bpm: 160);
    final c = Complexity.of(s);
    expect(c.score, greaterThanOrEqualTo(Complexity.bands.last));
    expect(c.difficulty, Difficulty.veryHard);
  });

  test('the same notes faster score higher', () {
    void notes(dynamic b) {
      for (var i = 0; i < 16; i++) {
        b.note(60 + i % 8, 0.5);
      }
    }

    expect(
      Complexity.of(buildScore(notes, bpm: 160)).score,
      greaterThan(Complexity.of(buildScore(notes, bpm: 60)).score),
    );
  });

  test('bands split the scale in four', () {
    expect(Complexity.band(1), Difficulty.easy);
    expect(Complexity.band(Complexity.bands[0]), Difficulty.medium);
    expect(Complexity.band(Complexity.bands[1]), Difficulty.hard);
    expect(Complexity.band(10), Difficulty.veryHard);
  });
}
