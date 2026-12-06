import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// Records the accuracy of every pass it is told about and goes up 10% each time.
class _Spy extends SpeedTrainer {
  _Spy() : super(start: 0.5, target: 1.5);
  final seen = <double>[];

  @override
  TrainerState next(TrainerState s, double accuracy) {
    seen.add(accuracy);
    return TrainerState(s.scale + 0.1);
  }
}

/// Four quarters C D E F at 120 bpm; looping bar one gives 2 s passes at 100%.
Score _bar() => buildScore((b) {
  for (final p in [60, 62, 64, 65]) {
    b.note(p, 1);
  }
  b.note(67, 4);
});

const _loop = TickRange(0, 1920);
const _autoplay = ResolvedConfig(autoplay: AutoplayMode.playedRoles);

void main() {
  group('the step rule', () {
    const t = SpeedTrainer(start: 0.6, target: 0.8, step: 0.1, cleanLoopsPerStep: 2, poorLoopsPerStep: 2);

    test('clean passes raise the tempo one step every cleanLoopsPerStep, up to the target', () {
      var s = const TrainerState(0.6);
      s = t.next(s, 1);
      expect(s, const TrainerState(0.6, clean: 1));
      s = t.next(s, 0.95);
      expect(s.scale, closeTo(0.7, 1e-9));
      expect(s.clean, 0);
      s = t.next(t.next(s, 1), 1);
      expect(s.scale, closeTo(0.8, 1e-9));
      s = t.next(t.next(s, 1), 1);
      expect(s.scale, closeTo(0.8, 1e-9));
    });

    test('a pass below cleanAccuracy does not raise the tempo and ends the clean streak', () {
      final s = t.next(t.next(const TrainerState(0.6), 1), 0.5);
      expect(s, const TrainerState(0.6, poor: 1));
    });

    test('poor passes in a row lower the tempo one step, never below the start', () {
      var s = const TrainerState(0.8);
      s = t.next(s, 0.2);
      expect(s.scale, closeTo(0.8, 1e-9));
      s = t.next(s, 0.2);
      expect(s.scale, closeTo(0.7, 1e-9));
      expect(s.poor, 0);
      for (var i = 0; i < 6; i++) {
        s = t.next(s, 0);
      }
      expect(s.scale, closeTo(0.6, 1e-9));
    });

    test('a clean pass ends a poor streak', () {
      final s = t.next(t.next(const TrainerState(0.7), 0.1), 1);
      expect(s, const TrainerState(0.7, clean: 1));
    });
  });

  group('in a session', () {
    test('setting a trainer jumps to its start tempo', () {
      final h = Harness(_bar(), loop: _loop);
      h.session.setSpeedTrainer(const SpeedTrainer(start: 0.7));
      expect(h.session.tempoScale, 0.7);
      expect(h.feedback<TempoChanged>().single.reason, TempoChangeReason.trainer);
      expect(h.session.trainerState, const TrainerState(0.7));
    });

    test('each finished loop pass reports its accuracy and the trainer sets the tempo', () {
      final spy = _Spy();
      final h = Harness(_bar(), loop: _loop, config: _autoplay);
      h.session.setSpeedTrainer(spy);
      h.start();
      h.runTo(4000 + 3636 + 1000);
      expect(spy.seen, [1.0, 1.0]);
      expect(h.session.tempoScale, closeTo(0.7, 1e-9));
      expect(h.feedback<TempoChanged>().map((e) => e.scale), [0.5, closeTo(0.6, 1e-9), closeTo(0.7, 1e-9)]);
    });

    test('a pass with nothing played counts as accuracy 0', () {
      final spy = _Spy();
      final h = Harness(_bar(), loop: _loop);
      h.session.setSpeedTrainer(spy);
      h.start();
      h.runTo(4400);
      expect(spy.seen, [0.0]);
    });

    test('wait mode passes count groups played on the first try', () {
      final spy = _Spy();
      final h = Harness(_bar(), mode: Mode.wait, loop: _loop);
      h.session.setSpeedTrainer(spy);
      h.start();
      for (final (i, p) in [60, 61, 64, 65].indexed) {
        h.play(p, 100 + i * 200, 150 + i * 200);
      }
      h.play(62, 350, 380);
      h.runTo(1000);
      expect(spy.seen, [0.75]);
    });

    test('a trainer set mid-run starts counting at the next pass', () {
      final spy = _Spy();
      final h = Harness(_bar(), loop: _loop, config: _autoplay);
      h.start();
      h.runTo(500);
      h.session.setSpeedTrainer(spy);
      h.runTo(4000 + 2000);
      expect(spy.seen, isEmpty);
      h.runTo(4000 + 4000 + 500);
      expect(spy.seen, [1.0]);
    });

    test('a tempo the user sets restarts the streaks from there', () {
      final h = Harness(_bar(), loop: _loop);
      h.session.setSpeedTrainer(const SpeedTrainer(start: 0.6));
      h.session.setTempoScale(0.8);
      expect(h.session.trainerState, const TrainerState(0.8));
    });

    test('without a loop the trainer never changes the tempo', () {
      final spy = _Spy();
      final h = Harness(_bar(), config: _autoplay);
      h.session.setSpeedTrainer(spy);
      h.start();
      h.runTo(12000);
      expect(spy.seen, isEmpty);
      expect(h.session.state, TransportState.finished);
    });

    test('with the real rule, clean autoplay passes climb to the target and stop there', () {
      final h = Harness(_bar(), loop: _loop, config: _autoplay);
      h.session.setSpeedTrainer(
        const SpeedTrainer(start: 0.5, target: 1.0, step: 0.25, cleanLoopsPerStep: 1, cleanAccuracy: 0.9),
      );
      h.start();
      h.runTo(20000);
      expect(h.feedback<TempoChanged>().map((e) => e.scale), [0.5, 0.75, 1.0]);
      expect(h.session.result().accuracy, 1);
    });
  });
}
