import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score_model/score_model.dart';

import 'support/fonts.dart';

Future<void> sleep(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  test('monotonic master clock follows the native monotonic time', () async {
    final c = MonotonicMasterClock();
    final a = c.now();
    await sleep(50);
    final b = c.now();
    expect(b.difference(a).inMilliseconds, inInclusiveRange(45, 200));
    final n = monotonicNanos();
    expect(c.toMonotonicNanos(c.fromMonotonicNanos(n)), closeTo(n, 1000));
  });

  test('the output clock runs at real time and maps to monotonic time both ways', () async {
    final e = await AudioEngine.start(testBackend: const AudioTestBackend());
    addTearDown(e.dispose);
    expect(e.backend, contains('Null'));
    await sleep(300);
    final t0 = e.clock.now();
    final m0 = monotonicNanos();
    await sleep(500);
    final t1 = e.clock.now();
    final m1 = monotonicNanos();
    final audio = t1.difference(t0).inMicroseconds;
    final wall = (m1 - m0) ~/ 1000;
    expect((audio - wall).abs(), lessThan(30000), reason: 'audio $audio us, wall $wall us');
    final n = monotonicNanos();
    final ts = e.clock.fromMonotonicNanos(n);
    expect((e.clock.toMonotonicNanos(ts) - n).abs(), lessThan(2000));
    expect(e.clock.fromMonotonicNanos(n + 1000000000).difference(ts).inMicroseconds, closeTo(1000000, 50));
    expect(e.outputLatency, greaterThanOrEqualTo(Duration.zero));
  });

  test('now never goes backwards', () async {
    final e = await AudioEngine.start(testBackend: const AudioTestBackend());
    addTearDown(e.dispose);
    var last = e.clock.now();
    final end = DateTime.now().add(const Duration(milliseconds: 400));
    while (DateTime.now().isBefore(end)) {
      final t = e.clock.now();
      expect(t >= last, isTrue);
      last = t;
      await sleep(1);
    }
  });

  test('a latency correction moves the clock back by the same amount', () async {
    final e = await AudioEngine.start(testBackend: const AudioTestBackend());
    addTearDown(e.dispose);
    await sleep(200);
    final n = monotonicNanos();
    final before = e.clock.fromMonotonicNanos(n);
    e.setLatencyCorrection(const Duration(milliseconds: 120));
    final after = e.clock.fromMonotonicNanos(n);
    expect(before.difference(after).inMicroseconds, closeTo(120000, 50));
    expect(e.outputLatency - e.platformOutputLatency, const Duration(milliseconds: 120));
  });

  test('scheduled events play through the device callback', () async {
    final e = await AudioEngine.start(testBackend: const AudioTestBackend());
    addTearDown(e.dispose);
    await e.synth.loadSoundFontBytes(squareFont());
    final at = e.clock.now() + const Duration(milliseconds: 100);
    e.synth.scheduleNoteOn(60, 100, at);
    e.synth.scheduleNoteOff(60, at + const Duration(milliseconds: 100));
    e.synth.scheduleClick(at, accent: true);
    await sleep(300);
    expect(e.synth.droppedEvents, 0);
    expect(e.gaps, 0);
  });

  test('loopback calibration measures the round trip and the own level per band', () async {
    const delay = Duration(milliseconds: 23);
    final e = await AudioEngine.start(testBackend: const AudioTestBackend(loopbackDelay: delay, loopbackGain: 0.8));
    addTearDown(e.dispose);
    await e.synth.loadSoundFontFile('../../app/assets/sounds/piano.sf3');
    final result = await const LoopbackCalibrator(clicks: 6, bands: [3, 5]).run(e);
    expect(result.clicksHeard, 6);
    expect(result.micLatency.inMicroseconds, closeTo(delay.inMicroseconds, 1000));
    expect(result.ownLevelByBand.keys, containsAll([3, 5]));
    expect(result.ownLevelByBand.values.every((v) => v > 0), isTrue);
    final mic = await e.openMic();
    expect(mic.micLatency, result.micLatency);
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('mic notes from the loopback are stamped on the master clock', () async {
    const delay = Duration(milliseconds: 15);
    final e = await AudioEngine.start(testBackend: const AudioTestBackend(loopbackDelay: delay));
    addTearDown(e.dispose);
    await e.synth.loadSoundFontFile('../../app/assets/sounds/piano.sf3');
    final mic = await e.openMic(micLatency: delay)
      ..subtractOwnSound = false;
    mic.setExpected({60});
    final notes = <NoteInput>[];
    final sub = mic.notes.listen(notes.add);
    await sleep(300);
    final at = e.clock.now() + const Duration(milliseconds: 200);
    e.synth.scheduleNoteOn(60, 100, at);
    e.synth.scheduleNoteOff(60, at + const Duration(milliseconds: 400));
    // The loopback stands in for the user's piano here, so it is not the app's own sound.
    e.synth.own.cancelAfter(-1);
    await sleep(900);
    await sub.cancel();
    final hit = notes.where((n) => n.pitch == 60).toList();
    expect(hit, hasLength(1));
    expect(hit.single.source, MicStream.source);
    expect(hit.single.at.difference(at).inMicroseconds.abs(), lessThan(5000));
  }, timeout: const Timeout(Duration(seconds: 30)));
}
