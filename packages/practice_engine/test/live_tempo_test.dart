import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// Upper C4 D4, lower C3 E3, quarters at 120 bpm.
Score _duet() => buildScore((b) {
  b.note(60, 1);
  b.note(62, 1);
  b.note(48, 1, staff: 1);
  b.note(52, 1, staff: 1);
});

List<String> _notes(Harness h) => [
  for (final e in h.sink.effective)
    if (e.kind == 'on' || e.kind == 'off') '${e.kind} ${e.pitch} @${(e.at.micros ~/ 1000) - h.t0}',
];

List<String> _lights(Harness h) => [
  for (final e in h.lights.effective) '${e.on ? 'on' : 'off'} ${e.pitch} @${(e.at!.micros ~/ 1000) - h.t0}',
];

void main() {
  test('a tempo change mid-run keeps the position and changes the rate from then on', () {
    final h = Harness(
      buildScore((b) {
        for (var i = 0; i < 8; i++) {
          b.note(60 + i, 1);
        }
      }),
    );
    h.start();
    h.runTo(1000);
    expect(h.session.positionTicks, closeTo(960, 1e-6));
    h.session.setTempoScale(0.5);
    expect(h.session.positionTicks, closeTo(960, 1e-6));
    h.runTo(2000);
    expect(h.session.positionTicks, closeTo(1440, 1e-6));
    expect(h.feedback<TempoChanged>().map((e) => (e.scale, e.reason)), [(0.5, TempoChangeReason.user)]);
  });

  test('output already scheduled is taken back and sent again at the new times', () {
    final h = Harness(_duet(), accompanied: const {'lower'});
    h.start();
    h.runTo(400);
    expect(_notes(h), ['on 48 @0', 'off 48 @500', 'on 52 @500']);
    h.session.setTempoScale(0.5);
    expect(h.sink.cancels, [h.at(400)]);
    h.runTo(2500);
    expect(_notes(h), ['on 48 @0', 'off 48 @600', 'on 52 @600', 'off 52 @1600']);
  });

  test('a held accompaniment note ends at the new-tempo time', () {
    final h = Harness(
      buildScore((b) {
        b.note(60, 4);
        b.note(48, 4, staff: 1);
      }),
      accompanied: const {'lower'},
    );
    h.start();
    h.runTo(1900);
    expect(_notes(h), ['on 48 @0', 'off 48 @2000']);
    h.session.setTempoScale(0.5);
    h.runTo(3000);
    expect(_notes(h), ['on 48 @0', 'off 48 @2100']);
  });

  test('count-in clicks already scheduled follow the new tempo', () {
    final h = Harness(
      _duet(),
      step: const StepOptions(countInBars: 1),
      config: const ResolvedConfig(sounding: {Sounding.metronome}),
    );
    h.start();
    h.runTo(400);
    h.session.setTempoScale(0.5);
    h.runTo(2000);
    final clicks = [
      for (final e in h.sink.effective)
        if (e.kind == 'click' || e.kind == 'accent') (e.at.micros ~/ 1000) - h.t0,
    ];
    expect(clicks.take(3), [0, 600, 1600]);
  });

  test('wait mode moves on to the next group at the new tempo', () {
    final h = Harness(_duet(), mode: Mode.wait, accompanied: const {'lower'});
    h.start();
    h.play(60, 0, 50);
    h.runTo(100);
    h.session.setTempoScale(0.5);
    h.runTo(850);
    expect(h.session.state, TransportState.running);
    h.runTo(950);
    expect(h.session.state, TransportState.waiting);
    expect(h.session.timeOfTick(480), h.at(900));
  });

  test('listen mode plays on at the new tempo', () {
    final h = Harness(_duet(), mode: Mode.listen);
    h.start();
    h.runTo(400);
    h.session.setTempoScale(1.5);
    h.runTo(1500);
    expect(_notes(h), ['on 60 @0', 'off 60 @466', 'on 62 @466', 'off 62 @800']);
  });

  test('scheduled key lights are taken back and stretched with the music', () {
    final h = Harness(
      buildScore((b) {
        b.rest(2);
        b.note(64, 1);
        b.note(67, 1);
      }),
      config: const ResolvedConfig(highlightPhysical: HighlightPhysical.expected),
    );
    h.start();
    h.runTo(400);
    expect(_lights(h), ['on 64 @500']);
    h.session.setTempoScale(0.5);
    h.runTo(5000);
    expect(_lights(h), containsAllInOrder(['on 64 @600', 'off 64 @2600']));
    expect(_lights(h), isNot(contains('on 64 @500')));
  });

  test('a tempo change while paused only takes effect from resume', () {
    final h = Harness(_duet(), accompanied: const {'lower'});
    h.start();
    h.runTo(200);
    h.session.pause();
    h.session.setTempoScale(0.5);
    h.runTo(1000);
    h.session.resume();
    h.runTo(3000);
    expect(_notes(h), ['on 48 @0', 'off 48 @200', 'on 52 @1600', 'off 52 @2600']);
    expect(h.feedback<TempoChanged>(), hasLength(1));
  });

  test('setting the same tempo again is not a change', () {
    final h = Harness(_duet(), accompanied: const {'lower'});
    h.start();
    h.runTo(400);
    h.session.setTempoScale(1);
    expect(h.sink.cancels, isEmpty);
    expect(h.feedback<TempoChanged>(), isEmpty);
  });
}
