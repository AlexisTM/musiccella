import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score_model/score_model.dart';

import 'support/signals.dart';

void main() {
  for (final algorithm in PitchAlgorithm.values) {
    group(algorithm.name, () {
      late PitchTracker t;
      setUp(() => t = PitchTracker(minHz: 60, maxHz: 1500, algorithm: algorithm));
      tearDown(() => t.dispose());

      Float32List frame(Float32List x) => Float32List.sublistView(x, 1000, 1000 + t.frameLength);

      test('sine', () {
        for (final hz in [82.4, 220.0, 440.0, 987.8]) {
          final e = t.estimate(frame(sine(hz, 0.5)))!;
          expect(e.hz, closeTo(hz, hz * 0.003), reason: '$hz Hz');
          expect(e.confidence, greaterThan(0.9));
        }
      });

      test('sawtooth, without octave errors', () {
        for (final hz in [110.0, 261.63, 523.25]) {
          final e = t.estimate(frame(sawtooth(hz, 0.5)))!;
          expect(e.hz, closeTo(hz, hz * 0.003), reason: '$hz Hz');
          expect(e.midi().round(), (69 + 12 * math.log(hz / 440) / math.ln2).round());
        }
      });

      test('noise has no pitch', () {
        final rng = math.Random(1);
        final x = Float32List.fromList([for (var i = 0; i < t.frameLength; i++) rng.nextDouble() * 2 - 1]);
        final e = t.estimate(x);
        expect(e == null || e.confidence < 0.8, isTrue);
      });
    });
  }

  test('monophonic tracker emits on and off for a melody, with a repeated note re-struck', () {
    final tracker = MonophonicNoteTracker(range: const PitchRange(60, 96));
    addTearDown(tracker.dispose);
    Float32List tone(int pitch, double seconds) {
      final hz = pitchHz(pitch);
      final n = (seconds * sr).round();
      return Float32List.fromList([
        for (var i = 0; i < n; i++)
          0.3 *
              math.min(1.0, i / 200) *
              math.min(1.0, (n - i) / 200) *
              (math.sin(2 * math.pi * hz * i / sr) + 0.3 * math.sin(4 * math.pi * hz * i / sr)),
      ]);
    }

    final x = mix(2.2, [
      (tone(72, 0.4), 4800),
      (tone(74, 0.4), 4800 + 21600),
      (tone(74, 0.3), 4800 + 43200),
      (tone(79, 0.4), 4800 + 62400),
    ]);
    final out = <DetectedNote>[];
    for (var i = 0; i < x.length; i += 1024) {
      out.addAll(tracker.process(Float32List.sublistView(x, i, i + 1024 > x.length ? x.length : i + 1024)));
    }
    final ons = out.where((n) => n.on).toList();
    final offs = out.where((n) => !n.on).toList();
    expect(ons.map((n) => n.pitch), [72, 74, 74, 79]);
    expect(offs.map((n) => n.pitch), [72, 74, 74, 79]);
    final starts = [4800, 26400, 48000, 67200];
    for (var i = 0; i < 4; i++) {
      expect((ons[i].sample - starts[i]).abs(), lessThan(sr * 0.02), reason: 'note $i at ${ons[i].sample}');
    }
  });
}
