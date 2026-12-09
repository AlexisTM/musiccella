import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  test('the transport waits at each group and moves on once it is satisfied', () {
    final h = Harness(
      buildScore((b) {
        b.note(60, 1);
        b.note(62, 1);
      }),
      mode: Mode.wait,
    );
    h.start();
    h.runTo(100);
    expect(h.session.state, TransportState.waiting);
    expect(h.session.positionTicks, 0);
    expect(h.session.expectedPitches, {60});
    h.play(60, 200, 600);
    h.runTo(450);
    expect(h.feedback<GroupSatisfied>().single.firstTry, isTrue);
    expect(h.session.state, TransportState.running);
    expect(h.session.positionTicks, closeTo(240, 1e-6));
    h.runTo(800);
    expect(h.session.state, TransportState.waiting);
    expect(h.session.positionTicks, closeTo(480, 1e-6));
    expect(h.session.expectedPitches, {62});
    h.play(62, 900, 1300);
    h.runTo(2000);
    expect(h.session.state, TransportState.finished);
    final v = h.verdictAt(0);
    expect((v.pitch, v.onset, v.hold), (PitchVerdict.ok, OnsetVerdict.perfect, HoldVerdict.ok));
    expect(h.session.result().accuracy, 1);
  });

  test('a repeated note needs a new onset; a key held from the previous group does not count', () {
    final h = Harness(
      buildScore((b) {
        b.note(60, 1);
        b.note(60, 1);
      }),
      mode: Mode.wait,
    );
    h.start();
    h.press(60, 100);
    h.runTo(1500);
    expect(h.feedback<GroupSatisfied>(), hasLength(1));
    expect(h.session.state, TransportState.waiting);
    h.release(60, 1600);
    h.press(60, 1700);
    h.runTo(1750);
    expect(h.feedback<GroupSatisfied>().map((e) => e.firstTry), [true, true]);
    expect(h.feedback<WrongNote>(), isEmpty);
  });

  test('a tied note held into the next group does not block it and holds over the wait', () {
    final h = Harness(
      buildScore((b) {
        b.note(60, 6);
        b.rest(4, staff: 1);
        b.note(52, 2, staff: 1);
      }),
      mode: Mode.wait,
      played: const {'upper', 'lower'},
    );
    expect(notesOf(h.score, 'upper').single.duration, 2880);
    h.start();
    h.press(60, 50);
    h.runTo(5000);
    expect(h.session.state, TransportState.waiting);
    expect(h.session.positionTicks, closeTo(1920, 1e-6));
    h.press(52, 5000, source: 'midi');
    h.runTo(5050);
    expect(h.feedback<GroupSatisfied>().map((e) => e.groupIndex), [0, 1]);
    expect(h.feedback<WrongNote>(), isEmpty);
    expect(h.verdictAt(0).holdPending, isTrue);
    h.runTo(5150);
    expect(h.verdictAt(0).hold, HoldVerdict.ok);
  });

  test('every pitch must be down at the same moment', () {
    final h = Harness(buildScore((b) => b.chord([60, 64, 67], 2)), mode: Mode.wait);
    h.start();
    h.play(60, 100, 150);
    h.play(64, 200, 250);
    h.press(67, 300);
    h.runTo(390);
    expect(h.feedback<GroupSatisfied>(), isEmpty);
    h.press(60, 400);
    h.press(64, 420);
    h.runTo(430);
    expect(h.feedback<GroupSatisfied>().single.firstTry, isTrue);
  });

  test('a wrong key does not advance, flashes and marks the group not first try', () {
    final h = Harness(
      buildScore((b) {
        b.note(60, 1);
        b.note(62, 1);
      }),
      mode: Mode.wait,
    );
    h.start();
    h.play(65, 100, 200);
    h.runTo(300);
    expect(h.feedback<WrongNote>().single.pitch, 65);
    expect(h.session.state, TransportState.waiting);
    h.play(60, 400, 600);
    h.play(62, 1200, 1400);
    h.runTo(1500);
    expect(h.feedback<GroupSatisfied>().map((e) => e.firstTry), [false, true]);
    expect(h.session.result().accuracy, 0.5);
  });

  test('mic chords count onsets within 300 ms as together', () {
    final h = Harness(
      buildScore((b) {
        b.chord([60, 64], 1);
        b.chord([62, 65], 1);
      }),
      mode: Mode.wait,
    );
    h.start();
    h.press(60, 100, source: 'mic');
    h.press(64, 350, source: 'mic');
    h.runTo(360);
    expect(h.feedback<GroupSatisfied>(), hasLength(1));
    h.press(62, 1000, source: 'mic');
    h.press(65, 1400, source: 'mic');
    h.runTo(1410);
    expect(h.feedback<GroupSatisfied>(), hasLength(1));
    h.press(62, 1500, source: 'mic');
    h.runTo(1510);
    expect(h.feedback<GroupSatisfied>(), hasLength(2));
    expect(h.verdictAt(0).hold, HoldVerdict.notJudged);
  });

  test('notes of roles not played and ungraded ornaments are never wrong', () {
    final h = Harness(
      buildScore((b) {
        b.note(60, 1);
        b.chord([62], 0.5, ornament: true);
        b.chord([64], 0.5, ornament: true);
        b.note(65, 1);
        b.note(43, 3, staff: 1);
      }),
      mode: Mode.wait,
    );
    expect(h.session.groups.map((g) => g.pitches), [
      {60},
      {65},
    ]);
    h.start();
    h.play(43, 100, 200);
    h.play(60, 300, 400);
    h.play(62, 600, 700);
    h.play(64, 800, 900);
    h.play(65, 1400, 1500);
    h.runTo(1600);
    expect(h.feedback<WrongNote>(), isEmpty);
    expect(h.feedback<GroupSatisfied>().map((e) => e.firstTry), [true, true]);
  });

  test('ambiguous mic onsets advance on the onset alone and are never held against the user', () {
    final h = Harness(
      buildScore((b) {
        b.note(60, 1);
        b.note(62, 1);
      }),
      mode: Mode.wait,
    );
    h.start();
    h.press(70, 100, source: 'mic', certainty: InputCertainty.ambiguous);
    h.runTo(200);
    expect(h.feedback<WrongNote>(), isEmpty);
    expect(h.feedback<GroupSatisfied>(), isEmpty);
    h.press(60, 300, source: 'mic', certainty: InputCertainty.ambiguous);
    h.runTo(400);
    expect(h.feedback<GroupSatisfied>().single.firstTry, isTrue);
    expect(h.verdictAt(0).pitch, PitchVerdict.notJudged);
    expect(h.session.result().recording.single.verdict.pitch, PitchVerdict.notJudged);
  });

  test('repeated notes played faster than tempo all count first try, the transport jumps', () {
    final h = Harness(
      buildScore((b) {
        for (var i = 0; i < 4; i++) {
          b.note(60, 1);
        }
      }, bpm: 72),
      mode: Mode.wait,
    );
    h.start();
    for (final t in [0, 600, 1200, 1800]) {
      h.play(60, t, t + 100, source: 'touch');
    }
    h.runTo(600);
    expect(h.session.positionTicks, closeTo(480, 1e-6));
    h.runTo(1200);
    expect(h.session.positionTicks, closeTo(960, 1e-6));
    h.runTo(3000);
    expect(h.feedback<GroupSatisfied>().map((e) => e.firstTry), [true, true, true, true]);
    expect(h.feedback<WrongNote>(), isEmpty);
    expect(h.session.state, TransportState.finished);
    expect(h.session.result().accuracy, 1);
  });

  test('a chord whose first note comes before the transport reaches it still satisfies it', () {
    final h = Harness(
      buildScore((b) {
        b.note(60, 1);
        b.chord([64, 67], 1);
      }),
      mode: Mode.wait,
    );
    h.start();
    h.play(60, 100, 200);
    h.press(64, 480);
    h.runTo(490);
    expect(h.session.state, TransportState.waiting);
    expect(h.session.positionTicks, closeTo(480, 1e-6));
    h.press(67, 510);
    h.runTo(520);
    expect(h.feedback<GroupSatisfied>().map((e) => e.firstTry), [true, true]);
  });

  test('an early wrong key is still wrong and does not move the transport', () {
    final h = Harness(
      buildScore((b) {
        b.note(60, 1);
        b.note(62, 1);
      }),
      mode: Mode.wait,
    );
    h.start();
    h.play(60, 100, 200);
    h.play(65, 300, 350);
    h.runTo(300);
    expect(h.feedback<WrongNote>().single.pitch, 65);
    expect(h.session.positionTicks, closeTo(192, 1e-6));
    h.play(62, 500, 550);
    h.runTo(500);
    expect(h.session.positionTicks, closeTo(480, 1e-6));
    expect(h.feedback<GroupSatisfied>().map((e) => e.firstTry), [true, false]);
  });

  test('listeners may call back into the session', () {
    final h = Harness(
      buildScore((b) {
        b.note(60, 1);
        b.note(62, 1);
      }),
      mode: Mode.wait,
    );
    h.session.feedback.listen((e) {
      if (e is GroupSatisfied && e.groupIndex == 0) {
        h.session.input(NoteInput(pitch: 70, at: h.at(150), on: true, source: 'midi'));
      }
    });
    h.start();
    h.press(60, 100);
    h.runTo(200);
    expect(h.events.map((e) => e.runtimeType), [NoteJudged, GroupSatisfied, WrongNote]);
  });

  test('guessed mic pitches never match, even the expected one', () {
    final h = Harness(buildScore((b) => b.note(60, 1)), mode: Mode.wait);
    h.start();
    h.press(60, 100, source: 'mic', certainty: InputCertainty.guessed);
    h.runTo(200);
    expect(h.feedback<WrongNote>().single.certainty, InputCertainty.guessed);
    expect(h.feedback<GroupSatisfied>(), isEmpty);
  });

  test('a right note played far ahead of the transport is a miss and does not jump', () {
    final h = Harness(
      buildScore((b) {
        b.note(60, 1);
        b.note(62, 1);
      }),
      mode: Mode.wait,
    );
    h.start();
    h.play(60, 100, 150);
    h.play(62, 200, 250);
    h.runTo(200);
    expect(h.feedback<WrongNote>().single.pitch, 62);
    expect(h.session.positionTicks, closeTo(96, 1e-6));
    h.play(62, 550, 600);
    h.runTo(550);
    expect(h.session.positionTicks, closeTo(480, 1e-6));
    expect(h.feedback<GroupSatisfied>().map((e) => e.firstTry), [true, false]);
  });
}
