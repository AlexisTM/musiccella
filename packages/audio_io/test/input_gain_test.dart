import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score_model/score_model.dart';

Future<void> sleep(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

const sr = 48000;

Float32List noise(double seconds, double db, {int seed = 1}) {
  final rng = math.Random(seed);
  final a = math.pow(10, db / 20) * math.sqrt(3);
  return Float32List.fromList([for (var i = 0; i < (seconds * sr).round(); i++) (rng.nextDouble() * 2 - 1) * a]);
}

/// Feeds [x] in 10 ms blocks, as the mic does, and returns the gain after.
double feed(InputGain g, Float32List x) {
  for (var i = 0; i < x.length; i += 480) {
    g.process(Float32List.sublistView(x, i, math.min(i + 480, x.length)));
  }
  return g.db;
}

void main() {
  group('InputGain', () {
    test('a quiet room is lifted to the target floor within the settle time', () {
      final g = InputGain(sampleRate: sr);
      expect(feed(g, noise(0.4, -86)), closeTo(20, 1));
    });

    test('a loud room or a loud mic gets no gain, and the gain never passes its cap', () {
      expect(feed(InputGain(sampleRate: sr), noise(0.4, -45)), 0);
      expect(feed(InputGain(sampleRate: sr), Float32List(sr)), 30);
    });

    test('after settling it climbs no faster than its slew, so no strike is faked', () {
      final g = InputGain(sampleRate: sr);
      feed(g, noise(0.4, -76));
      expect(g.db, closeTo(10, 1));
      feed(g, noise(2, -96, seed: 2));
      expect(g.db, inInclusiveRange(11, 13), reason: 'about 1 dB a second towards 30');
    });

    test('a loud strike brings it down at once to stay under the ceiling', () {
      final g = InputGain(sampleRate: sr);
      feed(g, noise(0.4, -86));
      final strike = Float32List.fromList([for (var i = 0; i < sr ~/ 10; i++) 0.2 * math.sin(2 * math.pi * 440 * i / sr)]);
      feed(g, strike);
      expect(g.db, lessThanOrEqualTo(20 * math.log(0.9 / 0.2) / math.ln10 + 0.01));
    });

    test('hold keeps the gain while the room changes', () {
      final g = InputGain(sampleRate: sr);
      feed(g, noise(0.4, -86));
      g.hold = true;
      expect(feed(g, noise(1, -40)), closeTo(20, 1));
    });

    test('a manual gain stays put until set back to automatic', () {
      final g = InputGain(sampleRate: sr)..manualDb = 12;
      expect(feed(g, noise(1, -96)), 12);
      g.manualDb = 99;
      expect(g.db, 30, reason: 'capped');
      g.manualDb = 0;
      g.manualDb = null;
      expect(feed(g, noise(2, -96, seed: 3)), inInclusiveRange(1.5, 2.5), reason: 'follows the room again, at its slew');
    });

    test('samples come out scaled by the gain in effect', () {
      final g = InputGain(sampleRate: sr);
      feed(g, Float32List(sr ~/ 2));
      final x = Float32List.fromList([0.001, -0.002]);
      g.process(x);
      expect(x[0], closeTo(0.001 * math.pow(10, 1.5), 1e-6));
      expect(x[1], closeTo(-0.002 * math.pow(10, 1.5), 1e-6));
    });
  });

  group('a quiet microphone', () {
    // Gain 0.004 puts the synth's mezzo-forte piano about 48 dB down: a phone mic on its unprocessed input across a room.
    Future<(AudioEngine, MicStream)> quietMic() async {
      final e = await AudioEngine.start(
        testBackend: const AudioTestBackend(loopbackDelay: Duration(milliseconds: 15), loopbackGain: 0.004),
      );
      addTearDown(e.dispose);
      await e.synth.loadSoundFontFile('../../app/assets/sounds/piano.sf3');
      final mic = await e.openMic()
        ..subtractOwnSound = false;
      return (e, mic);
    }

    test('still names a note played with nothing expected, as in free play', () async {
      final (e, mic) = await quietMic();
      mic.setInstrument(const PitchRange(21, 108), polyphonic: true);
      mic.setExpected(const {});
      final notes = <NoteInput>[];
      final sub = mic.notes.listen(notes.add);
      await sleep(500);
      final at = e.clock.now() + const Duration(milliseconds: 100);
      e.synth.scheduleNoteOn(60, 80, at);
      e.synth.scheduleNoteOff(60, at + const Duration(milliseconds: 500));
      // The loopback stands in for the player's instrument here, so it is not the app's own sound.
      e.synth.own.cancelAfter(-1);
      await sleep(900);
      await sub.cancel();
      expect(notes.where((n) => n.on).map((n) => n.pitch), contains(60));
      expect(mic.inputGain.db, greaterThan(10));
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('calibration stores own levels as captured, whatever the gain was', () async {
      final loud = await AudioEngine.start(
        testBackend: const AudioTestBackend(loopbackDelay: Duration(milliseconds: 15), loopbackGain: 0.4),
      );
      addTearDown(loud.dispose);
      await loud.synth.loadSoundFontFile('../../app/assets/sounds/piano.sf3');
      final (quiet, _) = await quietMic();
      final a = await const LoopbackCalibrator(clicks: 4, bands: [5]).run(loud);
      final b = await const LoopbackCalibrator(clicks: 4, bands: [5]).run(quiet);
      expect(b.ownLevelByBand[5]! / a.ownLevelByBand[5]!, closeTo(0.01, 0.003), reason: '0.004 / 0.4');
    }, timeout: const Timeout(Duration(seconds: 60)));
  });
}
