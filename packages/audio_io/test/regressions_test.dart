import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score_model/score_model.dart';

import 'support/signals.dart';

void main() {
  test('clock reads after dispose throw StateError, synth calls are ignored', () async {
    final e = AudioEngine.offline();
    final synth = e.synth;
    await e.dispose();
    expect(() => e.clock.now(), throwsStateError);
    expect(() => e.platformOutputLatency, throwsStateError);
    expect(() => e.gaps, throwsStateError);
    synth
      ..setGain(1)
      ..setReverb(0)
      ..setClickVolume(1)
      ..collect()
      ..allNotesOff();
  });

  test('mic calls after close throw StateError', () async {
    final e = AudioEngine.offline();
    addTearDown(e.dispose);
    final mic = await e.openMic();
    await mic.close();
    expect(() => mic.droppedSamples, throwsStateError);
    expect(() => mic.platformInputLatency, throwsStateError);
  });

  test('a tuner fed one block longer than its ring reads the same as 480-sample blocks', () {
    final x = Float32List.fromList([...sawtooth(440, 3), ...sawtooth(446, 1)]);
    final small = Tuner(range: const PitchRange(21, 108));
    final big = Tuner(range: const PitchRange(21, 108));
    addTearDown(small.dispose);
    addTearDown(big.dispose);
    TunerReading? last;
    for (var i = 0; i < x.length; i += 480) {
      last = small.process(Float32List.sublistView(x, i, math.min(i + 480, x.length))) ?? last;
    }
    final whole = big.process(x);
    expect(last, isNotNull);
    expect(whole, isNotNull);
    expect(whole!.pitch, last!.pitch);
    expect(whole.cents, closeTo(last.cents, 0.5));
  });

  test('a mic stream switches response and keeps working', () async {
    final e = AudioEngine.offline();
    addTearDown(e.dispose);
    final mic = await e.openMic();
    addTearDown(mic.close);
    mic.setResponse(MicResponse.fast);
    expect(mic.response, MicResponse.fast);
    mic.setExpected({60});
    mic.setResponse(MicResponse.slow);
    expect(mic.response, MicResponse.slow);
  });

  test('calibration throws CalibrationException when output stalls', () async {
    final e = AudioEngine.offline();
    addTearDown(e.dispose);
    await expectLater(const LoopbackCalibrator(clicks: 1, bands: []).run(e), throwsA(isA<CalibrationException>()));
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('an SF2 LIST chunk shorter than its kind tag is rejected', () {
    final b = Uint8List(22);
    final d = ByteData.sublistView(b);
    b.setAll(0, 'RIFF'.codeUnits);
    d.setUint32(4, 14, Endian.little);
    b.setAll(8, 'sfbkLIST'.codeUnits);
    d.setUint32(16, 2, Endian.little);
    expect(() => Sf2Reader.read(b), throwsA(isA<Sf2FormatException>()));
  });
}
