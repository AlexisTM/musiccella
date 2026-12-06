import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('Transport', () {
    final map = TempoMap(480, [TempoChange.bpm(0, 120), TempoChange.bpm(1920, 60)]);

    test('ticks follow the tempo map with the session scale on top', () {
      final t = Transport(map)..start(0, ms(0));
      expect(t.positionAt(ms(1000)), closeTo(960, 1e-6));
      expect(t.positionAt(ms(3000)), closeTo(1920 + 480, 1e-6));
      final slow = Transport(map, scale: 0.5)..start(0, ms(0));
      expect(slow.positionAt(ms(1000)), closeTo(480, 1e-6));
    });

    test('scale is clamped to 0.25..1.5', () {
      expect(Transport(map, scale: 0.1).scale, 0.25);
      expect(Transport(map, scale: 3).scale, 1.5);
    });

    test('changing the scale keeps the position continuous', () {
      final t = Transport(map)..start(0, ms(0));
      t.setScale(0.5, ms(500));
      expect(t.positionAt(ms(500)), closeTo(480, 1e-6));
      expect(t.positionAt(ms(1500)), closeTo(960, 1e-6));
    });

    test('future ticks map to timestamps', () {
      final t = Transport(map, scale: 0.5)..start(0, ms(100));
      expect(t.timeOfTick(960), ms(2100));
      expect(t.timeOfTick(2400), ms(100 + 2 * (2000 + 1000)));
    });

    test('count-in runs below the start tick at the start tempo', () {
      final t = Transport(map)..start(960, ms(0), lead: 1920);
      expect(t.positionAt(ms(0)), closeTo(-960, 1e-6));
      expect(t.positionAt(ms(2000)), closeTo(960, 1e-6));
    });

    test('a hold stops the transport until released, then it moves on from there', () {
      final t = Transport(map)..start(0, ms(0));
      t.hold(t.uOf(480, 0));
      expect(t.positionAt(ms(2000)), closeTo(480, 1e-6));
      t.releaseHold(ms(3000));
      expect(t.positionAt(ms(3500)), closeTo(960, 1e-6));
    });

    test('loop wraps the position and counts passes', () {
      final t = Transport(map)..setLoop(const TickRange(480, 1440));
      t.start(480, ms(0));
      expect(t.positionAt(ms(900)), closeTo(480 + 864, 1e-6));
      expect(t.positionAt(ms(1100)), closeTo(480 + 96, 1e-6));
      expect(t.passAt(ms(1100)), 1);
      expect(t.timeOfTick(480, pass: 2), ms(2000));
    });

    test('pause freezes and resume continues', () {
      final t = Transport(map)..start(0, ms(0));
      t.pause(ms(500));
      expect(t.positionAt(ms(5000)), closeTo(480, 1e-6));
      t.resume(ms(5000));
      expect(t.positionAt(ms(5500)), closeTo(960, 1e-6));
    });
  });

  group('session transport', () {
    final score = buildScore((b) {
      for (var i = 0; i < 8; i++) {
        b.note(60 + i, 1);
      }
    });

    test('count-in state then running, with position from the master clock', () {
      final h = Harness(score, step: const StepOptions(countInBars: 1));
      h.start();
      expect(h.session.state, TransportState.countIn);
      expect(h.session.positionTicks, closeTo(-1920, 1e-6));
      h.runTo(1000);
      expect(h.session.positionTicks, closeTo(-960, 1e-6));
      h.runTo(2500);
      expect(h.session.state, TransportState.running);
      expect(h.session.positionTicks, closeTo(480, 1e-6));
    });

    test('tempo scale, pause, resume and seek', () {
      final h = Harness(score, tempoScale: 0.5);
      h.start();
      h.runTo(1000);
      expect(h.session.positionTicks, closeTo(480, 1e-6));
      h.session.pause();
      expect(h.session.state, TransportState.paused);
      h.runTo(3000);
      expect(h.session.positionTicks, closeTo(480, 1e-6));
      h.session.resume();
      h.session.setTempoScale(1);
      h.runTo(3500);
      expect(h.session.positionTicks, closeTo(960, 1e-6));
      h.session.seek(2880);
      expect(h.session.positionTicks, closeTo(2880, 1e-6));
      expect(h.session.timeOfTick(3360), h.at(4000));
    });

    test('A-B loop wraps in the session', () {
      final h = Harness(score, loop: const TickRange(960, 1920));
      h.start();
      expect(h.session.positionTicks, 960);
      h.runTo(1200);
      expect(h.session.positionTicks, closeTo(960 + 192, 1e-6));
      h.session.setLoop(null);
      h.runTo(1700);
      expect(h.session.positionTicks, closeTo(960 + 192 + 480, 1e-6));
    });

    test('finishes at the end of the last note', () {
      final h = Harness(score);
      h.start();
      h.runTo(4300);
      expect(h.session.state, TransportState.finished);
      expect(h.feedback<Finished>(), hasLength(1));
    });
  });
}
