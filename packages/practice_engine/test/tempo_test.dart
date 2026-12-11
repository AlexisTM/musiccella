import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// C4 quarter, D4 quarter, E4 half at 120 bpm: onsets at 0, 500, 1000 ms.
Score _melody() => buildScore((b) {
  b.note(60, 1);
  b.note(62, 1);
  b.note(64, 2);
});

List<(PitchVerdict, OnsetVerdict, HoldVerdict)> _parts(Harness h, [RoleId role = 'upper']) => [
  for (final n in notesOf(h.session.presentedScore, role))
    if (h.session.verdicts[n.id] case final v?) (v.pitch, v.onset, v.hold),
];

void main() {
  test('notes on time are perfect with holds ok', () {
    final h = Harness(_melody());
    h.start();
    h.play(60, 0, 450);
    h.play(62, 500, 950);
    h.play(64, 1000, 1900);
    h.runTo(2500);
    expect(_parts(h), List.filled(3, (PitchVerdict.ok, OnsetVerdict.perfect, HoldVerdict.ok)));
    final r = h.session.result();
    expect(r.accuracy, 1);
    expect(r.stars, 3);
    expect(r.extras, 0);
  });

  test('early and late lower the stars, not the accuracy', () {
    final h = Harness(_melody());
    h.start();
    h.play(60, 0, 450);
    h.play(62, 420, 950);
    h.play(64, 1120, 1950);
    h.runTo(2500);
    expect(_parts(h).map((p) => p.$2), [OnsetVerdict.perfect, OnsetVerdict.early, OnsetVerdict.late]);
    expect(h.verdictAt(1).offset, const Duration(milliseconds: -80));
    final r = h.session.result();
    expect(r.accuracy, 1);
    expect(r.stars, 2);
    expect(r.timingHistogram, {0: 1, -80: 1, 120: 1});
  });

  test('an input outside the window is extra and the note is missed', () {
    final h = Harness(_melody());
    h.start();
    h.play(60, 0, 450);
    h.play(62, 700, 900);
    h.play(64, 1000, 1900);
    h.runTo(2500);
    expect(h.verdictAt(1).onset, OnsetVerdict.missed);
    final r = h.session.result();
    expect(r.extras, 1);
    expect(r.accuracy, 0.5);
  });

  test('repeated notes pair one input each', () {
    final h = Harness(
      buildScore((b) {
        for (var i = 0; i < 4; i++) {
          b.note(60, 1);
        }
      }),
    );
    h.start();
    h.play(60, 0, 400);
    h.play(60, 500, 900);
    h.play(60, 1500, 1900);
    h.runTo(2500);
    expect(_parts(h).map((p) => p.$2), [
      OnsetVerdict.perfect,
      OnsetVerdict.perfect,
      OnsetVerdict.missed,
      OnsetVerdict.perfect,
    ]);
    expect(h.session.result().accuracy, 0.75);
  });

  test('a tied note is one expected note judged over its whole length', () {
    Harness run(num releaseAt) {
      final h = Harness(
        buildScore((b) {
          b.rest(2);
          b.note(60, 3);
          b.note(62, 1);
        }),
      );
      h.start();
      h.play(60, 1000, releaseAt);
      h.play(62, 2500, 2900);
      h.runTo(3500);
      return h;
    }

    final held = run(2200);
    expect(notesOf(held.score), hasLength(2));
    expect(held.verdictAt(0).hold, HoldVerdict.ok);
    expect(held.session.result().verdicts, hasLength(2));
    expect(run(1900).verdictAt(0).hold, HoldVerdict.short);
  });

  group('ornaments', () {
    Score turn() => buildScore((b) {
      b.note(60, 1);
      for (final p in [62, 60, 59, 60]) {
        b.chord([p], 0.25, ornament: true);
      }
      b.note(64, 1);
    });

    test('with judgeOrnaments off they are neither expected nor extra', () {
      final h = Harness(turn());
      expect(h.session.groups, hasLength(2));
      h.start();
      h.play(60, 0, 400);
      for (final (i, p) in [62, 60, 59, 60].indexed) {
        h.play(p, 500 + i * 125, 560 + i * 125);
      }
      h.play(64, 1000, 1400);
      h.runTo(2000);
      final r = h.session.result();
      expect(r.extras, 0);
      expect(r.accuracy, 1);
    });

    test('with judgeOrnaments on, or forced by the step, they are matched like any note', () {
      final on = Harness(turn(), config: const ResolvedConfig(judgeOrnaments: true));
      final forced = Harness(turn(), step: const StepOptions(countInBars: 0, forceJudgeOrnaments: true));
      for (final h in [on, forced]) {
        expect(h.session.groups, hasLength(6));
        h.start();
        h.play(60, 0, 400);
        h.play(64, 1000, 1400);
        h.runTo(2000);
        expect(h.session.result().accuracy, closeTo(2 / 6, 1e-9));
      }
    });
  });

  test('a chord played together is perfect; rolled, the last note is late', () {
    Harness run(List<int> offsets) {
      final h = Harness(buildScore((b) => b.chord([60, 64, 67], 1)));
      h.start();
      for (final (i, p) in [60, 64, 67].indexed) {
        h.play(p, offsets[i], 450);
      }
      h.runTo(1000);
      return h;
    }

    expect(_parts(run([0, 0, 0])), List.filled(3, (PitchVerdict.ok, OnsetVerdict.perfect, HoldVerdict.ok)));
    expect(_parts(run([0, 40, 90])).map((p) => p.$2), [OnsetVerdict.perfect, OnsetVerdict.perfect, OnsetVerdict.late]);
    expect(run([0, 40, 90]).session.result().accuracy, 1);
  });

  test('extra notes count against accuracy', () {
    final h = Harness(_melody());
    h.start();
    h.play(60, 0, 450);
    h.play(78, 250, 300);
    h.play(62, 500, 950);
    h.play(64, 1000, 1900);
    h.runTo(2500);
    expect(h.feedback<WrongNote>().single.pitch, 78);
    expect(h.session.result().extras, 1);
    expect(h.session.result().accuracy, 0.75);
  });

  test('a wrong key inside the window is a wrong pitch, not an extra', () {
    final wrong = Harness(_melody());
    wrong.start();
    wrong.play(60, 0, 450);
    wrong.play(63, 500, 950);
    wrong.play(64, 1000, 1900);
    wrong.runTo(2500);
    final v = wrong.verdictAt(1);
    expect((v.pitch, v.onset, v.playedPitch), (PitchVerdict.wrong, OnsetVerdict.perfect, 63));
    expect(wrong.session.result().extras, 0);
    expect(wrong.session.result().accuracy, closeTo(2 / 3, 1e-9));

    final corrected = Harness(_melody());
    corrected.start();
    corrected.play(60, 0, 450);
    corrected.play(63, 500, 520);
    corrected.play(62, 540, 950);
    corrected.play(64, 1000, 1900);
    corrected.runTo(2500);
    expect(corrected.verdictAt(1).pitch, PitchVerdict.ok);
    expect(corrected.session.result().extras, 1);
    expect(corrected.session.result().accuracy, 0.75);
  });

  test('wrong octave is only reported by sources with reliable octaves', () {
    PitchVerdict run(SourceId source) {
      final h = Harness(_melody());
      h.start();
      h.press(74, 500, source: source);
      h.runTo(2500);
      return h.verdictAt(1).pitch;
    }

    expect(run('midi'), PitchVerdict.wrongOctave);
    expect(run('mic'), PitchVerdict.wrong);
  });

  test('notes of roles not being played are ignored when played', () {
    final h = Harness(
      buildScore((b) {
        b.note(60, 1);
        b.note(62, 1);
        b.note(48, 1, staff: 1);
        b.note(55, 1, staff: 1);
      }),
    );
    h.start();
    h.play(60, 0, 400);
    h.play(48, 0, 400);
    h.play(62, 500, 900);
    h.play(55, 500, 900);
    h.runTo(1500);
    expect(h.session.result().extras, 0);
    expect(h.session.result().accuracy, 1);

    final other = Harness(h.score);
    other.start();
    other.play(60, 0, 400);
    other.play(62, 500, 900);
    other.play(57, 510, 900);
    other.runTo(1500);
    expect(other.session.result().extras, 1);
  });

  test('a short hold lowers stars but not accuracy', () {
    final h = Harness(_melody(), step: const StepOptions(countInBars: 0, stars: StarThresholds(three: 0.95)));
    h.start();
    h.play(60, 0, 450);
    h.play(62, 500, 950);
    h.play(64, 1000, 1500);
    h.runTo(2500);
    expect(h.verdictAt(2).hold, HoldVerdict.short);
    expect(h.session.result().accuracy, 1);
    expect(h.session.result().stars, 2);
  });

  test('the sustain pedal counts as holding', () {
    HoldVerdict run({num? pedalDown, num? pedalUp}) {
      final h = Harness(_melody());
      h.start();
      h.play(60, 0, 450);
      h.play(62, 500, 950);
      if (pedalDown != null) h.pedal(true, pedalDown);
      h.play(64, 1000, 1300);
      if (pedalUp != null) h.pedal(false, pedalUp);
      h.runTo(2500);
      return h.verdictAt(2).hold;
    }

    expect(run(pedalDown: 1100, pedalUp: 2100), HoldVerdict.ok);
    expect(run(pedalDown: 1100, pedalUp: 1500), HoldVerdict.short);
    expect(run(), HoldVerdict.short);
  });

  test('holds are not judged for notes under half a beat or sources without release', () {
    final score = buildScore((b) {
      b.note(60, 0.25);
      b.note(62, 0.75);
      b.note(64, 1);
    });
    final h = Harness(score);
    h.start();
    h.play(60, 0, 60);
    h.play(62, 125, 300);
    h.press(64, 500, source: 'mic');
    h.runTo(1500);
    expect(_parts(h).map((p) => p.$3), [HoldVerdict.notJudged, HoldVerdict.short, HoldVerdict.notJudged]);
  });

  test('brushed keys over MIDI are ignored', () {
    final h = Harness(_melody());
    h.start();
    h.play(60, 0, 450);
    h.play(70, 250, 280, velocity: 10);
    h.play(62, 500, 950);
    h.play(71, 700, 800, velocity: 10);
    h.play(64, 1000, 1900);
    h.play(72, 1300, 1330, velocity: 60);
    h.runTo(2500);
    expect(h.feedback<WrongNote>().map((e) => e.pitch), [71, 72]);
    expect(h.session.result().extras, 2);
  });

  test('windows scale with tempo and widen for estimated pitch and untimestamped input', () {
    OnsetVerdict run(int offset, {double scale = 1, SourceId source = 'midi'}) {
      final h = Harness(
        buildScore((b) => b.note(60, 1)),
        tempoScale: scale,
        inputs: {...sources, 'ble': InputCapabilities.midi.copyWith(timestamped: false)},
      );
      h.start();
      h.press(60, offset, source: source);
      h.runTo(1500);
      return h.verdictAt(0).onset;
    }

    expect(run(80), OnsetVerdict.late);
    expect(run(80, scale: 0.5), OnsetVerdict.perfect);
    expect(run(60), OnsetVerdict.late);
    expect(run(60, source: 'mic'), OnsetVerdict.perfect);
    expect(run(80, source: 'ble'), OnsetVerdict.perfect);
    expect(run(200), OnsetVerdict.missed);
    expect(run(200, source: 'mic'), OnsetVerdict.late);
  });

  test('ambiguous mic input is not judged and never counted against the user', () {
    final h = Harness(_melody());
    h.start();
    h.press(60, 0, source: 'mic', certainty: InputCertainty.ambiguous);
    h.press(70, 250, source: 'mic', certainty: InputCertainty.ambiguous);
    h.play(62, 500, 950);
    h.play(64, 1000, 1900);
    h.runTo(2500);
    expect(h.verdictAt(0).pitch, PitchVerdict.notJudged);
    final r = h.session.result();
    expect(r.extras, 0);
    expect(r.accuracy, 1);
    expect(r.recording, hasLength(3));
  });

  test('guessed mic pitches never match', () {
    final h = Harness(_melody());
    h.start();
    h.play(60, 0, 450);
    h.press(62, 500, source: 'mic', certainty: InputCertainty.guessed);
    h.play(64, 1000, 1900);
    h.runTo(2500);
    expect(h.verdictAt(1).pitch, PitchVerdict.wrong);
    expect(h.session.result().accuracy, closeTo(2 / 3, 1e-9));
  });

  test('an input cannot pair with a group that is already past', () {
    final h = Harness(
      buildScore((b) {
        b.note(60, 0.25);
        b.note(64, 0.25);
        b.note(67, 1);
      }),
    );
    h.start();
    h.play(64, 125, 200);
    h.play(60, 140, 200);
    h.play(67, 250, 700);
    h.runTo(1500);
    expect(h.verdictAt(0).onset, OnsetVerdict.missed);
    expect(h.verdictAt(1).onset, OnsetVerdict.perfect);
    expect(h.session.result().extras, 1);
  });

  test('NoteJudged reports the onset first and the hold when it is decided', () {
    final h = Harness(_melody());
    h.start();
    h.play(60, 0, 450);
    h.runTo(200);
    final first = h.feedback<NoteJudged>().single.verdict;
    expect(first.holdPending, isTrue);
    h.runTo(500);
    final second = h.feedback<NoteJudged>().last.verdict;
    expect((second.holdPending, second.hold), (false, HoldVerdict.ok));
  });

  test('keys played during the count-in are not extras unless they pair', () {
    final h = Harness(_melody(), step: const StepOptions(countInBars: 1));
    h.start();
    h.play(67, 500, 600);
    h.play(60, 1900, 2400);
    h.runTo(5000);
    expect(h.verdictAt(0).onset, OnsetVerdict.early);
    expect(h.session.result().extras, 0);
  });

  group('buildGroups', () {
    final tempo = TempoMap.constant(480, 120);
    NoteEvent n(int id, int pitch, int start, [int duration = 480]) =>
        NoteEvent(id: id, pitch: pitch, start: start, duration: duration);

    test('starts within 30 ms form one group', () {
      final groups = buildGroups([n(1, 60, 0), n(2, 64, 20), n(3, 67, 40)], tempo);
      expect(groups.map((g) => g.pitches), [
        {60, 64},
        {67},
      ]);
      expect(groups.first.start, 0);
    });

    test('unison doubles keep the longest note', () {
      final dropped = <NoteEvent>[];
      final groups = buildGroups([n(1, 60, 0), n(2, 60, 0, 960)], tempo, dropped: dropped);
      expect(groups.single.notes.single.id, 2);
      expect(dropped.single.id, 1);
    });
  });

  test('in Listen mode keys stay down for the whole note, lifting just before a repeat of it', () {
    final h = Harness(
      buildScore((b) {
        b.note(60, 2);
        b.note(60, 1);
      }),
      mode: Mode.listen,
    );
    h.start();
    h.runTo(100);
    expect(h.session.cuedPitches, {60});
    h.runTo(900);
    expect(h.session.cuedPitches, {60}, reason: 'still held late in the half note');
    h.runTo(995);
    expect(h.session.cuedPitches, isEmpty, reason: 'lifted for an instant before the next C');
    h.runTo(1010);
    expect(h.session.cuedPitches, {60});
  });

  test('keys are cued for the first half beat of a note only', () {
    final h = Harness(buildScore((b) => b.note(60, 2)));
    h.start();
    h.runTo(100);
    expect(h.session.cuedPitches, {60});
    h.runTo(400);
    expect(h.session.cuedPitches, isEmpty);
    expect(h.session.expectedPitches, {60});
  });

  test('a note keeps the window of its own tempo when the tempo changes right after it', () {
    final s = buildScore((b) {
      b.note(60, 0.125);
      b.note(62, 1);
    });
    final ppq = s.ticksPerQuarter;
    final h = Harness(s.copyWith(tempoMap: TempoMap(ppq, [TempoChange.bpm(0, 60), TempoChange.bpm(ppq ~/ 8, 160)])));
    h.start();
    h.play(60, 200, 300);
    h.runTo(1500);
    expect((h.verdictAt(0).pitch, h.verdictAt(0).onset), (PitchVerdict.ok, OnsetVerdict.late));
  });

  test('a key released while paused is a short hold', () {
    final h = Harness(buildScore((b) => b.note(60, 2)));
    h.start();
    h.press(60, 0);
    h.runTo(200);
    h.session.pause();
    h.release(60, 250);
    h.runTo(300);
    h.session.resume();
    h.runTo(2000);
    expect(h.verdictAt(0).hold, HoldVerdict.short);
  });

  test('probing the next loop pass does not drop the verdicts of the current one', () {
    final h = Harness(
      buildScore((b) {
        b.note(60, 1);
        b.note(48, 1, staff: 1);
      }),
      loop: const TickRange(0, 480),
    );
    h.start();
    h.play(60, 0, 450);
    h.press(48, 420);
    h.runTo(430);
    expect(h.session.verdicts[notesOf(h.score, 'upper').single.id]?.pitch, PitchVerdict.ok);
    expect(h.session.result().extras, 0);
  });

  test('soft presses held back are judged in the order they were played', () {
    final h = Harness(
      buildScore((b) {
        b.note(60, 0.125);
        b.note(62, 0.125);
        b.note(64, 1);
      }),
    );
    h.start();
    h.play(60, 3, 200, velocity: 10);
    h.play(62, 5, 56, velocity: 10);
    h.runTo(1000);
    expect([h.verdictAt(0).pitch, h.verdictAt(1).pitch], [PitchVerdict.ok, PitchVerdict.ok]);
    expect(h.session.result().extras, 0);
  });

  test('expected keys include a long note under faster ones, and follow a loop back to its start', () {
    final h = Harness(
      buildScore((b) {
        for (final p in [60, 62, 64, 65]) {
          b.note(p, 1);
        }
        b.note(48, 4, staff: 1);
      }),
      played: const {'upper', 'lower'},
      loop: const TickRange(0, 1920),
    );
    h.start();
    h.runTo(600);
    expect(h.session.expectedPitches, {48, 62});
    h.runTo(2100);
    expect(h.session.expectedPitches, {48, 60});
  });
}
