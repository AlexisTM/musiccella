import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// Upper C4 D4, lower C3 E3, quarters.
Score _duet() => buildScore((b) {
  b.note(60, 1);
  b.note(62, 1);
  b.note(48, 1, staff: 1);
  b.note(52, 1, staff: 1);
});

List<String> _notes(Harness h) => [
  for (final e in h.sink.events)
    if (e.kind == 'on' || e.kind == 'off') '${e.kind} ${e.pitch} @${(e.at.micros ~/ 1000) - h.t0}',
];

List<String> _effectiveNotes(Harness h) => [
  for (final e in h.sink.effective)
    if (e.kind == 'on' || e.kind == 'off') '${e.kind} ${e.pitch} @${(e.at.micros ~/ 1000) - h.t0}',
];

List<String> _clicks(Harness h) => [
  for (final e in h.sink.events)
    if (e.kind == 'click' || e.kind == 'accent') '${e.kind} @${(e.at.micros ~/ 1000) - h.t0}',
];

List<String> _lights(Harness h) => [
  for (final e in h.lights.events) '${e.on ? 'on' : 'off'} ${e.pitch} @${(e.at!.micros ~/ 1000) - h.t0}',
];

void main() {
  group('sound', () {
    test('accompaniment is scheduled a short lookahead ahead of the clock', () {
      final h = Harness(_duet(), accompanied: const {'lower'});
      h.start();
      expect(_notes(h), ['on 48 @0']);
      h.runTo(340);
      expect(_notes(h), ['on 48 @0']);
      h.runTo(400);
      expect(_notes(h), ['on 48 @0', 'off 48 @500', 'on 52 @500']);
      h.runTo(1500);
      expect(_notes(h), ['on 48 @0', 'off 48 @500', 'on 52 @500', 'off 52 @1000']);
    });

    test('a sink that renders ahead pushes the schedule past its render head', () {
      final sink = _AheadSink(const Duration(milliseconds: 400));
      final h = Harness(_duet(), accompanied: const {'lower'}, sink: sink);
      sink.clock = h.clock;
      h.start();
      h.runTo(90);
      expect(_notes(h), ['on 48 @0']);
      h.runTo(110);
      expect(_notes(h), ['on 48 @0', 'off 48 @500', 'on 52 @500']);
    });

    test('sounding and sound output are honoured', () {
      final noAccompaniment = Harness(
        _duet(),
        accompanied: const {'lower'},
        config: const ResolvedConfig(sounding: {Sounding.metronome}),
      );
      noAccompaniment.start();
      noAccompaniment.runTo(1500);
      expect(_notes(noAccompaniment), isEmpty);

      final silent = Harness(
        _duet(),
        accompanied: const {'lower'},
        config: const ResolvedConfig(sound: SoundOutput.none),
      );
      silent.start();
      silent.runTo(1500);
      expect(silent.sink.events, isEmpty);
    });

    test('metronome and count-in clicks, accented on the downbeat', () {
      final h = Harness(
        _duet(),
        step: const StepOptions(countInBars: 1),
        config: const ResolvedConfig(sounding: {Sounding.metronome}),
      );
      h.start();
      h.runTo(2700);
      expect(_clicks(h).take(6), [
        'accent @0',
        'click @500',
        'click @1000',
        'click @1500',
        'accent @2000',
        'click @2500',
      ]);

      final quiet = Harness(
        _duet(),
        step: const StepOptions(countInBars: 1),
        config: const ResolvedConfig(sounding: {Sounding.accompaniment}),
      );
      quiet.start();
      quiet.runTo(2700);
      expect(_clicks(quiet), isEmpty);
    });

    test('tempo scale stretches the schedule', () {
      final h = Harness(_duet(), accompanied: const {'lower'}, tempoScale: 0.5);
      h.start();
      h.runTo(2500);
      expect(_notes(h), ['on 48 @0', 'off 48 @1000', 'on 52 @1000', 'off 52 @2000']);
    });

    test('wait mode never schedules past the current unsatisfied group', () {
      final h = Harness(_duet(), mode: Mode.wait, accompanied: const {'lower'});
      h.start();
      h.play(60, 0, 300);
      h.runTo(3000);
      expect(_notes(h), ['on 48 @0']);
      expect(h.session.state, TransportState.waiting);
      h.play(62, 3000, 3400);
      h.runTo(3010);
      expect(_notes(h), ['on 48 @0', 'off 48 @3000', 'on 52 @3000']);
    });

    test('autoplay sounds the played roles when its sounding is on', () {
      final heard = Harness(_duet(), config: const ResolvedConfig(autoplay: AutoplayMode.playedRoles));
      heard.start();
      heard.runTo(1500);
      expect(_notes(heard), ['on 60 @0', 'off 60 @500', 'on 62 @500', 'off 62 @1000']);

      final all = Harness(_duet(), config: const ResolvedConfig(autoplay: AutoplayMode.all));
      all.start();
      all.runTo(1500);
      expect(_notes(all), containsAll(['on 48 @0', 'on 60 @0', 'on 52 @500', 'on 62 @500']));

      final mute = Harness(
        _duet(),
        config: const ResolvedConfig(autoplay: AutoplayMode.playedRoles, sounding: {Sounding.accompaniment}),
      );
      mute.start();
      mute.runTo(1500);
      expect(_notes(mute), isEmpty);
      expect(mute.session.result().accuracy, 1);
    });

    test('a loop restarts the accompaniment and ends notes held over the loop end', () {
      final h = Harness(
        buildScore((b) {
          b.note(60, 4);
          b.note(48, 4, staff: 1);
        }),
        accompanied: const {'lower'},
        loop: const TickRange(0, 960),
      );
      h.start();
      h.runTo(2100);
      expect(_notes(h), ['on 48 @0', 'off 48 @1000', 'on 48 @1000', 'off 48 @2000', 'on 48 @2000']);
    });

    test('playing the next group early still ends accompaniment notes whose off was queued', () {
      final h = Harness(
        buildScore((b) {
          b.note(60, 1);
          b.note(62, 1);
          b.note(48, 0.75, staff: 1);
        }, bpm: 60),
        mode: Mode.wait,
        accompanied: const {'lower'},
      );
      h.start();
      h.play(60, 0, 100);
      h.play(62, 720, 900);
      h.runTo(1500);
      expect(_effectiveNotes(h).where((e) => e.contains(' 48 ')), ['on 48 @0', 'off 48 @720']);
    });

    test('playing the next group early takes back accompaniment queued up to the hold', () {
      final h = Harness(
        buildScore((b) {
          b.note(60, 1);
          b.note(62, 1);
          b.rest(0.875, staff: 1);
          b.note(48, 0.125, staff: 1);
        }),
        mode: Mode.wait,
        accompanied: const {'lower'},
      );
      h.start();
      h.play(60, 0, 100);
      h.play(62, 400, 450);
      h.runTo(1200);
      expect(_effectiveNotes(h).where((e) => e.contains(' 48 ')), isEmpty);
    });

    test('loop passes after a count-in keep the accompaniment on the loop when the tempo changes before it', () {
      final s = buildScore((b) {
        b.note(60, 8);
        b.note(48, 4, staff: 1);
        b.note(50, 4, staff: 1);
      });
      final ppq = s.ticksPerQuarter;
      final h = Harness(
        s.copyWith(tempoMap: TempoMap(ppq, [TempoChange.bpm(0, 100), TempoChange.bpm(2 * ppq, 140)])),
        accompanied: const {'lower'},
        loop: TickRange(4 * ppq, 8 * ppq),
        step: const StepOptions(countInBars: 1),
      );
      h.start();
      h.runTo(5000);
      final ons = [
        for (final e in h.sink.events)
          if (e.kind == 'on' && e.pitch == 50) e.at.micros / 1000 - h.t0,
      ];
      expect(ons, hasLength(greaterThanOrEqualTo(2)));
      expect(ons[0], closeTo(4 * 60000 / 140, 1));
      expect(ons[1] - ons[0], closeTo(4 * 60000 / 140, 1));
    });

    test('pause silences what the session started', () {
      final h = Harness(_duet(), accompanied: const {'lower'});
      h.start();
      h.runTo(200);
      h.session.pause();
      expect(_notes(h), ['on 48 @0', 'off 48 @200']);
      expect(h.sink.allOffs, 1);
    });
  });

  group('key lights', () {
    const lit = ResolvedConfig(highlightPhysical: HighlightPhysical.expected);

    test('wait mode lights a key when its group becomes current, with a gap for repeats', () {
      final h = Harness(
        buildScore((b) {
          b.note(60, 1);
          b.note(60, 1);
          b.note(64, 1);
        }),
        mode: Mode.wait,
        config: lit,
      );
      h.start();
      h.play(60, 100, 200);
      h.play(60, 700, 800);
      h.runTo(900);
      expect(_lights(h), ['on 60 @0', 'off 60 @100', 'on 60 @180', 'off 60 @700', 'on 64 @700']);
    });

    test('tempo mode lights one beat ahead, off when played or when the note ends', () {
      final h = Harness(
        buildScore((b) {
          b.rest(2);
          b.note(64, 1);
          b.note(67, 1);
          b.note(67, 1);
        }),
        config: lit,
      );
      h.start();
      h.play(64, 1000, 1300);
      h.runTo(3000);
      expect(
        _lights(h),
        unorderedEquals(['on 64 @500', 'off 64 @1000', 'on 67 @1000', 'off 67 @1920', 'on 67 @2000', 'off 67 @2500']),
      );
    });

    test('the lead is clamped between 150 ms and 1 s', () {
      List<String> run(double bpm, double restQuarters) {
        final h = Harness(
          buildScore((b) {
            b.rest(restQuarters);
            b.note(60, 1);
          }, bpm: bpm),
          config: lit,
        );
        h.start();
        h.runTo(3500);
        return _lights(h);
      }

      expect(run(30, 1).first, 'on 60 @1000');
      expect(run(480, 4).first, 'on 60 @350');
    });

    test('no lights unless the physical highlight is on', () {
      final h = Harness(buildScore((b) => b.note(60, 1)), mode: Mode.wait);
      h.start();
      h.play(60, 100, 300);
      h.runTo(500);
      expect(h.lights.events, isEmpty);
    });
  });
}

class _AheadSink extends RecordingSink implements RenderHorizon {
  _AheadSink(this.ahead);
  final Duration ahead;
  late MasterClock clock;

  @override
  Timestamp get earliestOnTime => clock.now() + ahead;
}
