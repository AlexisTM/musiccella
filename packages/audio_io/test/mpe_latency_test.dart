import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final model = MultiPitchModel.fromDirectory('assets/mpe');

  for (final backend in model.backends) {
    test('a 20 ms hop from 48 kHz costs under 10 ms on ${backend.name}', () {
      const rate = 48000, hop = 960, warmup = 50, timed = 500;
      final e = MultiPitchEstimator(model, sampleRate: rate, backend: backend);
      addTearDown(e.dispose);
      final block = Float32List(hop);
      final costs = <int>[];
      final clock = Stopwatch();
      for (var n = 0; n < warmup + timed; n++) {
        for (var i = 0; i < hop; i++) {
          final t = (n * hop + i) / rate;
          block[i] = 0.1 * math.sin(2 * math.pi * 220 * t) + 0.07 * math.sin(2 * math.pi * 329.63 * t);
        }
        clock
          ..reset()
          ..start();
        e.push(block);
        e.read(const Duration(milliseconds: 50));
        clock.stop();
        if (n >= warmup) costs.add(clock.elapsedMicroseconds);
      }
      costs.sort();
      final median = costs[costs.length ~/ 2] / 1000, p95 = costs[costs.length * 95 ~/ 100] / 1000;
      stdout.writeln(
        'mpe hop on ${e.backend.name}: median ${median.toStringAsFixed(2)} ms, p95 ${p95.toStringAsFixed(2)} ms',
      );
      expect(e.backend, backend);
      expect(p95, lessThan(10));
    });
  }
}
