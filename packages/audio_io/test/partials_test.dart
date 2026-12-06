import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';

const _sr = 48000;

/// A stiff string with fundamental [f1] (first partial) and inharmonicity [b]:
/// partials fall off as 1/n and decay faster the higher they are. [amp]
/// overrides single partial amplitudes; [noise] is white noise RMS.
Float64List _string(
  double f1,
  double b,
  double seconds, {
  Map<int, double> amp = const {},
  double noise = 0,
  int seed = 1,
  int partials = 40,
}) {
  final rng = math.Random(seed);
  final n = (seconds * _sr).round();
  final out = Float64List(n);
  final f0 = f1 / math.sqrt(1 + b);
  for (var k = 1; k <= partials; k++) {
    final fk = k * f0 * math.sqrt(1 + b * k * k);
    if (fk > 0.45 * _sr) break;
    final a = amp[k] ?? 1.0 / k;
    final decay = 0.8 + 0.3 * fk / 1000;
    final w = 2 * math.pi * fk / _sr;
    final phase = rng.nextDouble() * 2 * math.pi;
    for (var i = 0; i < n; i++) {
      out[i] += 0.1 * a * math.exp(-decay * i / _sr) * math.sin(w * i + phase);
    }
  }
  if (noise > 0) {
    for (var i = 0; i < n; i++) {
      final g = math.sqrt(-2 * math.log(1 - rng.nextDouble())) * math.cos(2 * math.pi * rng.nextDouble());
      out[i] += noise * g;
    }
  }
  return out;
}

double _cents(double a, double b) => 1200 * math.log(a / b) / math.ln2;

void main() {
  final analyzer = PartialAnalyzer();

  group('a clean stiff string', () {
    for (final (name, f1, b, seconds) in [
      ('A4', 440.0, 4e-4, 0.3),
      ('C2', 65.406, 1.5e-4, 0.8),
      ('C6', 1046.5, 2.5e-3, 0.25),
    ]) {
      test('$name: pitch within 0.02 cents and B within 0.5%', () {
        final fit = analyzer.analyze(_string(f1, b, seconds), f1 * 1.004)!;
        expect(_cents(fit.fundamentalHz, f1).abs(), lessThan(0.02), reason: '$fit');
        expect((fit.b - b).abs() / b, lessThan(0.005), reason: '$fit');
        expect(fit.partials.length, greaterThanOrEqualTo(8));
      });
    }
  });

  test('C8 has three partials below the top of the band, and they are enough', () {
    final fit = analyzer.analyze(_string(4186.0, 0.02, 0.2), 4186.0 * 0.995, priorB: 0.005)!;
    expect(fit.partials.map((p) => p.n), [1, 2, 3]);
    expect(_cents(fit.fundamentalHz, 4186.0).abs(), lessThan(0.05));
    expect((fit.b - 0.02).abs() / 0.02, lessThan(0.01));
  });

  test('A0 with almost no fundamental, measured from its upper partials', () {
    final fit = analyzer.analyze(_string(27.5, 2.5e-4, 1.2, amp: {1: 0, 2: 0.05}, noise: 2e-5), 27.5 * 1.006)!;
    expect(_cents(fit.fundamentalHz, 27.5).abs(), lessThan(0.05), reason: '$fit');
    expect((fit.b - 2.5e-4).abs() / 2.5e-4, lessThan(0.02), reason: '$fit');
    expect(fit.partials.first.n, greaterThan(1));
  });

  test('noise at 20 dB below the tone: still within 0.3 cents and 5%', () {
    final clean = _string(440.0, 4e-4, 0.4);
    var power = 0.0;
    for (final v in clean) {
      power += v * v;
    }
    final rmsTone = math.sqrt(power / clean.length);
    final fit = analyzer.analyze(_string(440.0, 4e-4, 0.4, noise: 0.1 * rmsTone, seed: 7), 441.0)!;
    expect(_cents(fit.fundamentalHz, 440.0).abs(), lessThan(0.3), reason: '$fit');
    expect((fit.b - 4e-4).abs() / 4e-4, lessThan(0.05), reason: '$fit');
    expect(fit.sigmaCents, greaterThan(0));
  });

  test('a partial the hammer missed is skipped, not mistaken for a neighbour', () {
    final fit = analyzer.analyze(_string(220.0, 3e-4, 0.4, amp: {7: 0}), 220.0)!;
    expect(fit.partials.map((p) => p.n), isNot(contains(7)));
    expect((fit.b - 3e-4).abs() / 3e-4, lessThan(0.01));
  });

  test('a harmonic tone reads B near zero', () {
    final fit = analyzer.analyze(_string(523.25, 0, 0.3), 523.25)!;
    expect(fit.b.abs(), lessThan(5e-6));
    expect(_cents(fit.fundamentalHz, 523.25).abs(), lessThan(0.02));
  });

  test('a pitch tracker an octave too high or too low is corrected', () {
    final x = _string(65.406, 1.5e-4, 0.8, amp: {1: 0.01});
    expect(_cents(analyzer.analyze(x, 2 * 65.406)!.fundamentalHz, 65.406).abs(), lessThan(0.05));
    final y = _string(196.0, 2e-4, 0.4);
    expect(_cents(analyzer.analyze(y, 98.0)!.fundamentalHz, 196.0).abs(), lessThan(0.05));
  });

  test('the uncertainty shrinks as the note is held longer', () {
    final short = analyzer.analyze(_string(110.0, 2e-4, 0.25, noise: 2e-4), 110.0)!;
    final long = analyzer.analyze(_string(110.0, 2e-4, 1.0, noise: 2e-4), 110.0)!;
    expect(long.sigmaCents, lessThan(short.sigmaCents / 3));
    expect(long.sigmaB, lessThan(short.sigmaB / 3));
  });

  test('noise alone has no partials', () {
    final rng = math.Random(3);
    final x = Float64List.fromList([for (var i = 0; i < 24000; i++) 0.01 * (rng.nextDouble() - 0.5)]);
    expect(analyzer.analyze(x, 440.0), isNull);
  });

  test('the fast path agrees with the exact reference', () {
    final reference = PartialAnalyzer(exact: true);
    addTearDown(reference.dispose);
    for (final (f1, b, seconds, noise) in [
      (27.5, 2.5e-4, 1.5, 0.0),
      (65.406, 1.5e-4, 0.8, 1e-4),
      (220.0, 3e-4, 0.5, 0.0),
      (440.0, 4e-4, 0.12, 2e-4),
      (1046.5, 2.5e-3, 0.3, 0.0),
      (4186.0, 0.02, 0.2, 0.0),
    ]) {
      final x = _string(f1, b, seconds, noise: noise, seed: 5);
      final fast = analyzer.analyze(x, f1 * 1.003, priorB: b)!;
      final slow = reference.analyze(x, f1 * 1.003, priorB: b)!;
      expect(_cents(fast.fundamentalHz, slow.fundamentalHz).abs(), lessThan(0.01), reason: '$f1: $fast vs $slow');
      expect((fast.b - slow.b).abs() / slow.b, lessThan(0.003), reason: '$f1: $fast vs $slow');
    }
  });
}
