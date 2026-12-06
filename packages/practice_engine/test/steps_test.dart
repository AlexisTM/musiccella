import 'package:practice_engine/practice_engine.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('rhythm step (anyPitch)', () {
    test('any onset from any source counts and only the onset is judged', () {
      final h = Harness(
        buildScore((b) {
          b.note(60, 1);
          b.chord([60, 64, 67], 1);
          b.note(60, 1);
        }),
        step: const StepOptions(countInBars: 0, anyPitch: true),
      );
      h.start();
      h.press(null, 0, source: 'touch');
      h.play(40, 500, 600);
      h.play(41, 505, 600);
      h.play(42, 508, 600);
      h.press(null, 250, source: 'touch');
      h.press(null, 1100, source: 'mic');
      h.runTo(2500);
      final verdicts = h.session.result().verdicts;
      expect(verdicts.map((v) => v.pitch).toSet(), {PitchVerdict.notJudged});
      expect(verdicts.map((v) => v.hold).toSet(), {HoldVerdict.notJudged});
      expect(verdicts.map((v) => v.onset), [
        OnsetVerdict.perfect,
        OnsetVerdict.perfect,
        OnsetVerdict.perfect,
        OnsetVerdict.perfect,
        OnsetVerdict.late,
      ]);
      expect(h.session.result().extras, 1);
      expect(h.session.result().accuracy, closeTo(5 / 6, 1e-9));
    });

    test('in wait mode any onset satisfies the group, a chord counts once', () {
      final h = Harness(
        buildScore((b) {
          b.chord([60, 64], 1);
          b.note(62, 1);
        }),
        mode: Mode.wait,
        step: const StepOptions(anyPitch: true),
      );
      h.start();
      h.play(30, 100, 200);
      h.play(31, 110, 200);
      h.runTo(300);
      expect(h.feedback<GroupSatisfied>(), hasLength(1));
      h.press(null, 700, source: 'mic');
      h.runTo(800);
      expect(h.feedback<GroupSatisfied>().map((e) => e.firstTry), [true, true]);
    });
  });

  group('ear step (hideNotes)', () {
    test('notes stay hidden until revealed after failed tries, then score not first try', () {
      final h = Harness(
        buildScore((b) {
          b.note(60, 1);
          b.note(62, 1);
        }),
        mode: Mode.wait,
        step: const StepOptions(hideNotes: true, revealAfterFailures: 3),
        config: const ResolvedConfig(highlightPhysical: HighlightPhysical.expected),
      );
      h.start();
      h.runTo(100);
      expect(h.session.expectedPitches, isEmpty);
      expect(h.lights.events, isEmpty);
      h.play(65, 200, 250);
      h.play(65, 300, 350);
      h.runTo(400);
      expect(h.feedback<GroupRevealed>(), isEmpty);
      h.play(65, 500, 550);
      h.runTo(600);
      expect(h.feedback<GroupRevealed>().single.groupIndex, 0);
      expect(h.session.revealedGroups, {0});
      expect(h.session.expectedPitches, {60});
      expect(h.lights.events.single.on, isTrue);
      expect(h.lights.events.single.pitch, 60);
      h.play(60, 700, 1100);
      h.runTo(1300);
      expect(h.feedback<GroupSatisfied>().single.firstTry, isFalse);
      expect(h.session.expectedPitches, isEmpty);
      expect(h.lights.events.where((e) => e.pitch == 62), isEmpty);
    });
  });
}
