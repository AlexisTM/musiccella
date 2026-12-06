import 'package:score_io/score_io.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

import 'support/normalize.dart';

Score tune(int i) => AbcImporter(tune: i).read(fixture('parts.abc'), name: 'parts.abc');

List<int> order(Score s) => [
  for (final seg in s.playbackOrder.segments)
    for (var m = seg.firstMeasure; m <= seg.lastMeasure; m++) m,
];

void main() {
  test('header play order AABA repeats labelled sections', () {
    final s = tune(0);
    expect(order(s), [0, 1, 0, 1, 2, 3, 0, 1]);
    expect(s.playbackOrder.segments.map((g) => g.pass), [1, 2, 1, 3]);
    final notes = s.parts.single.notes;
    expect(notes.map((n) => n.start ~/ 480), [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]);
    expect(notes.map((n) => n.pitch), [60, 62, 64, 65, 60, 62, 64, 65, 67, 69, 71, 72, 60, 62, 64, 65]);
    expect(notes.where((n) => n.pitch == 60).map((n) => n.pass), [1, 2, 3]);
    expect(
      s.parts.single.staves.single.directions.where((d) => d.kind == DirectionKind.text).map((d) => (d.at, d.text)),
      [(0, 'A'), (1920, 'B')],
    );
  });

  test('groups with counts, dots ignored, unlabelled intro played first', () {
    expect(order(tune(1)), [0, 1, 2, 1, 2, 3]);
  });

  test('inline labels and repeats inside a part', () {
    final s = tune(2);
    expect(order(s), [2, 2, 0, 0, 1]);
    expect(s.parts.single.notes.first.pitch, 67);
  });

  test('labels in one voice order every voice', () {
    final s = tune(3);
    expect(order(s), [1, 0]);
    final first = s.parts.single.notes.where((n) => n.start == 0).map((n) => n.pitch).toList();
    expect(first, [52, 76]);
  });

  test('nested groups expand fully', () {
    expect(order(tune(4)), [0, 1, 0, 1, 2, 0, 1, 0, 1, 2]);
  });

  test('labels without a header order play straight through', () {
    expect(order(tune(5)), [0, 1]);
  });
}
