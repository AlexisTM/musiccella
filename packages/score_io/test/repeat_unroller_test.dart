import 'package:score_io/score_io.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

List<MeasureInfo> bars(int n, [int length = 1920]) => [
  for (var i = 0; i < n; i++) MeasureInfo(index: i, start: i * length, length: length),
];

List<int> played(PlaybackOrder o) => [
  for (final s in o.segments)
    for (var m = s.firstMeasure; m <= s.lastMeasure; m++) m,
];

List<int> passes(PlaybackOrder o) => [
  for (final s in o.segments)
    for (var m = s.firstMeasure; m <= s.lastMeasure; m++) s.pass,
];

PlaybackOrder unroll(int n, List<RepeatMark> marks) => const RepeatUnroller().unroll(bars(n), RepeatStructure(marks));

void main() {
  test('no repeats plays straight through in one segment', () {
    final o = unroll(4, const []);
    expect(o, Score.identityOrder(bars(4)));
  });

  test('plain repeat', () {
    final o = unroll(4, const [RepeatStart(1), RepeatEnd(2)]);
    expect(played(o), [0, 1, 2, 1, 2, 3]);
    expect(passes(o), [1, 1, 1, 2, 2, 1]);
    expect(o.segments.map((s) => s.performanceStart), [0, 3 * 1920, 5 * 1920]);
  });

  test('repeat without a start goes back to the beginning', () {
    expect(played(unroll(3, const [RepeatEnd(1)])), [0, 1, 0, 1, 2]);
  });

  test('repeat played three times', () {
    expect(played(unroll(3, const [RepeatStart(0), RepeatEnd(1, times: 3)])), [0, 1, 0, 1, 0, 1, 2]);
  });

  test('first and second endings', () {
    final o = unroll(5, [
      const RepeatStart(0),
      Volta(2, 2, const {1}),
      const RepeatEnd(2),
      Volta(3, 3, const {2}),
    ]);
    expect(played(o), [0, 1, 2, 0, 1, 3, 4]);
    expect(passes(o), [1, 1, 1, 2, 2, 1, 1]);
  });

  test('three endings with two backward repeats', () {
    final o = unroll(5, [
      const RepeatStart(0),
      Volta(1, 1, const {1}),
      const RepeatEnd(1),
      Volta(2, 2, const {2}),
      const RepeatEnd(2),
      Volta(3, 3, const {3}),
    ]);
    expect(played(o), [0, 1, 0, 2, 0, 3, 4]);
  });

  test('shared ending for passes one and two', () {
    final o = unroll(4, [
      const RepeatStart(0),
      Volta(1, 1, const {1, 2}),
      const RepeatEnd(1, times: 3),
      Volta(2, 2, const {3}),
    ]);
    expect(played(o), [0, 1, 0, 1, 0, 2, 3]);
  });

  test('a start repeat inside an open repeat begins a new passage', () {
    final o = unroll(4, const [RepeatStart(0), RepeatStart(1), RepeatEnd(1), RepeatEnd(2)]);
    expect(played(o), [0, 1, 1, 2, 1, 2, 3]);
    expect(passes(o), [1, 1, 2, 1, 3, 2, 1]);
  });

  test('two end repeats share the nearest start', () {
    expect(played(unroll(6, const [RepeatStart(1), RepeatEnd(2), RepeatEnd(3)])), [0, 1, 2, 1, 2, 3, 1, 2, 3, 4, 5]);
  });

  test('a jump inside a repeated passage is taken on its last pass', () {
    final o = unroll(6, const [Segno(1), RepeatStart(2), DalSegno(3), RepeatEnd(4)]);
    expect(played(o), [0, 1, 2, 3, 4, 2, 3, 1, 2, 3, 4, 5]);
  });

  test('repeats not yet reached are still played after a jump', () {
    final o = unroll(6, const [Segno(1), DalSegno(2), RepeatStart(4), RepeatEnd(4, times: 3)]);
    expect(played(o), [0, 1, 2, 1, 2, 3, 4, 4, 4, 5]);
  });

  test('D.C. al fine', () {
    final o = unroll(4, const [Fine(1), DaCapo(3, al: JumpTarget.fine)]);
    expect(played(o), [0, 1, 2, 3, 0, 1]);
    expect(passes(o), [1, 1, 1, 1, 2, 2]);
  });

  test('D.C. al fine skips repeats on the way back', () {
    final o = unroll(4, const [RepeatStart(0), RepeatEnd(1), Fine(1), DaCapo(3, al: JumpTarget.fine)]);
    expect(played(o), [0, 1, 0, 1, 2, 3, 0, 1]);
  });

  test('plain D.C. stops at Fine when there is one', () {
    expect(played(unroll(3, const [Fine(0), DaCapo(2)])), [0, 1, 2, 0]);
  });

  test('D.S. al coda', () {
    final o = unroll(6, const [Segno(1), ToCoda(2), DalSegno(3, al: JumpTarget.coda), Coda(4)]);
    expect(played(o), [0, 1, 2, 3, 1, 2, 4, 5]);
    expect(o.segments.last.performanceStart, 6 * 1920);
  });

  test('D.S. al fine with a repeat inside the sign', () {
    final o = unroll(5, const [Segno(1), RepeatStart(1), RepeatEnd(2), Fine(2), DalSegno(4, al: JumpTarget.fine)]);
    expect(played(o), [0, 1, 2, 1, 2, 3, 4, 1, 2]);
  });

  test('voltas after a D.C. play only the last ending', () {
    final o = unroll(5, [
      const RepeatStart(0),
      Volta(1, 1, const {1}),
      const RepeatEnd(1),
      Volta(2, 2, const {2}),
      const Fine(2),
      const DaCapo(3, al: JumpTarget.fine),
    ]);
    expect(played(o), [0, 1, 0, 2, 3, 0, 2]);
  });

  test('performance starts follow measure lengths, pickup included', () {
    final m = [
      const MeasureInfo(index: 0, start: 0, length: 480, implicit: true),
      const MeasureInfo(index: 1, start: 480, length: 1920),
      const MeasureInfo(index: 2, start: 2400, length: 1920),
    ];
    final o = const RepeatUnroller().unroll(m, const RepeatStructure([RepeatStart(1), RepeatEnd(2)]));
    expect(o.segments.map((s) => (s.firstMeasure, s.lastMeasure, s.performanceStart)), [(0, 2, 0), (1, 2, 4320)]);
  });
}
