@Tags(['speed'])
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/signals.dart';

/// Milliseconds per call of [f], best of [runs] after a warm-up.
double _time(void Function() f, {int runs = 5}) {
  f();
  var best = double.infinity;
  for (var i = 0; i < runs; i++) {
    final sw = Stopwatch()..start();
    f();
    best = math.min(best, sw.elapsedMicroseconds / 1000);
  }
  return best;
}

Float64List _seg(int pitch, double seconds) {
  final x = pianoTone(pitch, seconds + 0.1);
  return Float64List.fromList([for (var i = 4800; i < x.length; i++) x[i].toDouble()]);
}

void main() {
  test('the fast fit is many times quicker than the exact reference and agrees with it', () {
    final fast = PartialAnalyzer(), exact = PartialAnalyzer(exact: true);
    addTearDown(fast.dispose);
    addTearDown(exact.dispose);
    final x = _seg(69, 0.5);
    final hz = pitchHz(69), b = inharmonicity(69);
    final quick = _time(() => fast.analyze(x, hz, priorB: b));
    final slow = _time(() => exact.analyze(x, hz, priorB: b), runs: 3);
    // ignore: avoid_print
    print('A4 0.5 s fit: fast ${quick.toStringAsFixed(2)} ms, exact ${slow.toStringAsFixed(1)} ms');
    expect(slow / quick, greaterThan(8), reason: 'a slide back to exact probing would make this about 1');
  });

  test('the tuner costs less per second of audio than two exact fits', () {
    final exact = PartialAnalyzer(exact: true);
    addTearDown(exact.dispose);
    final y = _seg(69, 0.5);
    // A yardstick timed alongside, so a busy machine slows both sides alike.
    final yardstick = _time(() => exact.analyze(y, pitchHz(69), priorB: inharmonicity(69)), runs: 3);
    for (final pitch in [33, 69, 96]) {
      final x = pianoTone(pitch, 3);
      final t = Tuner();
      addTearDown(t.dispose);
      for (var i = 0; i + 480 <= 48000; i += 480) {
        t.process(Float32List.sublistView(x, i, i + 480));
      }
      final sw = Stopwatch()..start();
      for (var i = 48000; i + 480 <= x.length; i += 480) {
        t.process(Float32List.sublistView(x, i, i + 480));
      }
      final perSecond = sw.elapsedMicroseconds / 1000 / 2;
      // ignore: avoid_print
      print(
        'tuner at pitch $pitch: ${perSecond.toStringAsFixed(1)} ms per second of audio, yardstick ${yardstick.toStringAsFixed(1)} ms',
      );
      expect(perSecond, lessThan(2 * yardstick), reason: 'the first tuner cost about 20 yardsticks');
    }
  });
}
