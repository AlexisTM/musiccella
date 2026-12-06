import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// Chords, repeated notes, a tie over the barline, ornaments and two roles.
Score _piece() => buildScore((b) {
  b.note(60, 1);
  b.chord([64, 67], 1);
  b.note(67, 1);
  b.note(72, 3);
  b.note(67, 1);
  b.note(67, 1);
  for (final p in [74, 72, 71, 72]) {
    b.chord([p], 0.25, ornament: true);
  }
  b.note(60, 2);
  b.note(48, 2, staff: 1);
  b.note(43, 2, staff: 1);
  b.chord([36, 43], 4, staff: 1);
});

const _autoplay = ResolvedConfig(autoplay: AutoplayMode.playedRoles, judgeOrnaments: true);

void _expectPerfect(Harness h) {
  expect(h.session.state, TransportState.finished);
  final r = h.feedback<Finished>().single.result;
  expect(r.accuracy, 1);
  expect(r.stars, 3);
  expect(r.extras, 0);
  expect(r.verdicts, hasLength(h.session.groups.fold<int>(0, (a, g) => a + g.notes.length)));
  for (final v in r.verdicts) {
    expect(v.pitch, PitchVerdict.ok, reason: '$v');
    expect(v.onset, OnsetVerdict.perfect, reason: '$v');
    expect(v.hold, isNot(HoldVerdict.short), reason: '$v');
    expect(v.holdPending, isFalse, reason: '$v');
  }
  expect(h.feedback<WrongNote>(), isEmpty);
}

void main() {
  test('autoplay scores 100% in tempo mode', () {
    final h = Harness(
      _piece(),
      played: const {'upper', 'lower'},
      config: _autoplay,
      step: const StepOptions(countInBars: 1),
    );
    h.start();
    h.runTo(12000);
    _expectPerfect(h);
    expect(h.session.result().timingHistogram.keys, [0]);
  });

  test('autoplay scores 100% in wait mode, every group first try', () {
    final h = Harness(_piece(), mode: Mode.wait, played: const {'upper', 'lower'}, config: _autoplay);
    h.start();
    h.runTo(12000);
    _expectPerfect(h);
    expect(h.feedback<GroupSatisfied>().every((e) => e.firstTry), isTrue);
  });

  test('autoplay scores 100% at another tempo across loop passes', () {
    final h = Harness(
      _piece(),
      played: const {'upper', 'lower'},
      config: _autoplay,
      tempoScale: 0.75,
      loop: const TickRange(0, 1920),
    );
    h.start();
    h.runTo(8000);
    final r = h.session.result();
    expect(r.verdicts.length, greaterThan(15));
    expect(r.accuracy, 1);
    expect(r.extras, 0);
  });

  test('autoplay still scores 100% when the tempo changes mid-run', () {
    final h = Harness(_piece(), played: const {'upper', 'lower'}, config: _autoplay);
    h.start();
    h.runTo(1700);
    h.session.setTempoScale(0.5);
    h.runTo(5000);
    h.session.setTempoScale(1.25);
    h.runTo(15000);
    _expectPerfect(h);
  });

  test('autoplay scores 100% on a rhythm step', () {
    final h = Harness(_piece(), config: _autoplay, step: const StepOptions(countInBars: 0, anyPitch: true));
    h.start();
    h.runTo(12000);
    expect(h.session.result().accuracy, 1);
    expect(h.session.result().extras, 0);
  });

  test('an AutoplaySource can drive any session through the input path', () {
    final h = Harness(_piece(), played: const {'upper'});
    final source = AutoplaySource(h.session);
    h.start();
    for (var t = 0; t <= 12000; t += 10) {
      h.clock.set(h.at(t));
      source.tick();
      h.session.tick();
    }
    expect(h.session.state, TransportState.finished);
    expect(h.session.result().accuracy, 1);
    expect(h.session.result().recording.every((n) => n.playedPitch == n.presentedPitch), isTrue);
  });
}
