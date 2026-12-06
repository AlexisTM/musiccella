import 'package:score_io/score_io.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

List<NoteEvent> notes(List<(int, int, int)> spec) => [
  for (var i = 0; i < spec.length; i++)
    NoteEvent(id: i + 1, pitch: spec[i].$1, start: spec[i].$2, duration: spec[i].$3),
];

Map<int, String> roles(List<NoteEvent> out) => {for (final n in out) n.id: n.role};

void main() {
  const splitter = RoleSplitter();

  test('separate registers go to their side', () {
    final input = notes([(72, 0, 480), (48, 0, 960), (74, 480, 480), (76, 960, 480), (43, 960, 960)]);
    final out = splitter.split(input, upper: 'hi', lower: 'lo', maxSpan: 16);
    expect(roles(out), {1: 'hi', 2: 'lo', 3: 'hi', 4: 'hi', 5: 'lo'});
    expect(
      [for (final n in out) (n.id, n.pitch, n.start, n.duration)],
      [for (final n in input) (n.id, n.pitch, n.start, n.duration)],
    );
  });

  test('a line that dips under the split point keeps its role', () {
    final out = splitter.split(
      notes([(36, 0, 960), (60, 0, 480), (59, 480, 480), (43, 960, 960), (57, 960, 480), (55, 1440, 480)]),
      upper: 'u',
      lower: 'l',
      maxSpan: 16,
    );
    expect(roles(out), {1: 'l', 2: 'u', 3: 'u', 4: 'l', 5: 'u', 6: 'u'});
  });

  test('a wide chord is cut so no role spans more than maxSpan', () {
    final out = splitter.split(
      notes([
        (48, 0, 960),
        (52, 0, 960),
        (55, 0, 960),
        (60, 0, 960),
        (64, 0, 960),
        (67, 0, 960),
        (72, 0, 960),
        (76, 0, 960),
      ]),
      upper: 'u',
      lower: 'l',
      maxSpan: 12,
    );
    final lower = out.where((n) => n.role == 'l').map((n) => n.pitch).toList();
    final upper = out.where((n) => n.role == 'u').map((n) => n.pitch).toList();
    expect(lower, [48, 52, 55, 60]);
    expect(upper, [64, 67, 72, 76]);
  });

  test('held notes count toward the span of their role', () {
    final out = splitter.split(
      notes([(62, 0, 1920), (64, 0, 480), (79, 480, 480), (77, 960, 480)]),
      upper: 'u',
      lower: 'l',
      maxSpan: 12,
    );
    final r = roles(out);
    expect(r[3], 'u');
    expect(r[1], 'l');
    for (final role in ['u', 'l']) {
      final mine = out.where((n) => n.role == role).toList();
      for (final a in mine) {
        for (final b in mine) {
          if (a.start < b.end && b.start < a.end) {
            expect((a.pitch - b.pitch).abs(), lessThanOrEqualTo(12));
          }
        }
      }
    }
  });

  test('initial split point is honoured for a lone note', () {
    expect(splitter.split(notes([(58, 0, 480)]), upper: 'u', lower: 'l', maxSpan: 16).single.role, 'l');
    expect(
      splitter.split(notes([(58, 0, 480)]), upper: 'u', lower: 'l', maxSpan: 16, initialSplit: 55).single.role,
      'u',
    );
  });
}
