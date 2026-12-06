import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

import 'helpers.dart';

List<int> _pitches(Score s) => [for (final n in s.part('P1').notes) n.pitch];

/// Written pitches of the heads on staff 0, in order, with tie roles.
List<(int, TieRole)> _heads(Score s) => [
  for (final m in s.part('P1').staves.first.measures)
    for (final v in m.voices)
      for (final e in v.elements)
        if (e is Chord)
          for (final h in e.heads) (h.spelling.pitch, h.tie),
];

void main() {
  test('appPlays keeps the score and marks notes out of range', () {
    final s = buildScore((b) {
      b.note(48, 1);
      b.note(60, 1);
      b.note(76, 1);
    });
    final a = RangeAdapter.adapt(s, 'P1', const PitchRange(55, 72), OutOfRangePolicy.appPlays);
    expect(identical(a.presented, s), isTrue);
    final ids = notesOf(s).map((n) => n.id).toList();
    expect(a.appPlays, {ids[0], ids[2]});
    expect(a.originalPitch, {ids[0]: 48, ids[1]: 60, ids[2]: 76});
  });

  test('transpose shifts the whole part by octaves, notation included, on a copy', () {
    final s = buildScore((b) {
      b.note(48, 1);
      b.note(50, 1);
      b.note(52, 3);
    });
    final a = RangeAdapter.adapt(s, 'P1', const PitchRange(60, 72), OutOfRangePolicy.transpose);
    expect(a.octaveShift, 1);
    expect(a.appPlays, isEmpty);
    expect(_pitches(a.presented), [60, 62, 64]);
    expect(_heads(a.presented), [(60, TieRole.none), (62, TieRole.none), (64, TieRole.start), (64, TieRole.stop)]);
    expect(_pitches(s), [48, 50, 52]);
    expect(a.originalPitch.values, [48, 50, 52]);
  });

  test('transpose falls back to appPlays when no octave shift fits', () {
    final s = buildScore((b) {
      b.note(48, 1);
      b.note(80, 1);
    });
    final a = RangeAdapter.adapt(s, 'P1', const PitchRange(60, 72), OutOfRangePolicy.transpose);
    expect(identical(a.presented, s), isTrue);
    expect(a.appPlays, hasLength(2));
  });

  test('fold moves only the offending notes, tie continuations follow', () {
    final s = buildScore((b) {
      b.note(62, 1);
      b.note(62, 1);
      b.note(48, 3);
      b.note(76, 1);
    });
    final a = RangeAdapter.adapt(s, 'P1', const PitchRange(55, 72), OutOfRangePolicy.fold);
    expect(_pitches(a.presented), [62, 62, 60, 64]);
    expect(_heads(a.presented), [
      (62, TieRole.none),
      (62, TieRole.none),
      (60, TieRole.start),
      (60, TieRole.stop),
      (64, TieRole.none),
    ]);
    expect(a.appPlays, isEmpty);
  });

  test('fold leaves notes that fit at no octave to the app', () {
    final s = buildScore((b) => b.note(67, 1));
    final a = RangeAdapter.adapt(s, 'P1', const PitchRange(60, 65), OutOfRangePolicy.fold);
    expect(a.appPlays, {notesOf(s).single.id});
  });

  test('a session sounds out-of-range notes itself and never judges them', () {
    final h = Harness(
      buildScore((b) {
        b.note(60, 1);
        b.note(84, 1);
        b.note(62, 1);
      }),
      range: const PitchRange(48, 72),
    );
    expect(h.session.appPlays, {notesOf(h.score)[1].id});
    expect(h.session.groups.map((g) => g.pitches), [
      {60},
      {62},
    ]);
    h.start();
    h.play(60, 0, 400);
    h.play(62, 1000, 1400);
    h.runTo(2000);
    expect(h.sink.of('on').map((e) => e.pitch), [84]);
    expect(h.session.result().accuracy, 1);
  });

  test('recordings keep original, presented and played pitch; app sound uses the original', () {
    final h = Harness(
      buildScore((b) {
        b.note(48, 1);
        b.note(50, 1);
      }),
      range: const PitchRange(60, 72),
      config: const ResolvedConfig(outOfRange: OutOfRangePolicy.transpose, autoplay: AutoplayMode.playedRoles),
    );
    expect(_pitches(h.session.presentedScore), [60, 62]);
    h.start();
    h.runTo(2000);
    final rec = h.session.result().recording;
    expect([for (final r in rec) (r.originalPitch, r.presentedPitch, r.playedPitch)], [(48, 60, 60), (50, 62, 62)]);
    expect(h.sink.of('on').map((e) => e.pitch), [48, 50]);
  });
}
