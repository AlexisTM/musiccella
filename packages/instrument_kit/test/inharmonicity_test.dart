import 'dart:math' as math;

import 'package:instrument_kit/instrument_kit.dart';
import 'package:test/test.dart';

void main() {
  final t = DateTime.utc(2026, 12, 6);

  group('InharmonicityModel', () {
    test('without measurements it is the typical upright curve', () {
      const m = InharmonicityModel();
      expect(m.log10B(21), closeTo(-3.6, 1e-9));
      expect(m.log10B(44), closeTo(-4.25, 1e-9));
      expect(m.log10B(72), closeTo(-3.125, 1e-9));
    });

    test('a measured note is followed there, felt nearby and forgotten far away', () {
      final m = const InharmonicityModel().withMeasurement(84, BMeasurement(0.006, 0.02, t));
      expect(m.b(84), closeTo(0.006, 0.0002));
      final typical = const InharmonicityModel();
      expect(m.b(86), greaterThan(typical.b(86) * 1.5));
      expect((m.b(60) / typical.b(60) - 1).abs(), lessThan(0.01));
    });

    test('measurements merge by precision, and a far-off one replaces the old', () {
      final a = BMeasurement(4e-4, 0.04, t);
      final close = a.merge(BMeasurement(4.4e-4, 0.04, t));
      expect(close.b, closeTo(math.sqrt(4e-4 * 4.4e-4), 1e-7));
      expect(close.sigmaLog10, closeTo(0.04 / math.sqrt2, 1e-9));
      final replaced = a.merge(BMeasurement(1.2e-3, 0.02, t));
      expect(replaced.b, 1.2e-3);
    });

    test('measurements survive JSON', () {
      final m = const InharmonicityModel().withMeasurement(60, BMeasurement(3.5e-4, 0.03, t));
      final back = const InharmonicityModel().withMeasuredJson(m.measuredToJson());
      expect(back.measured[60]!.b, 3.5e-4);
      expect(back.measured[60]!.at, t);
    });
  });

  group('TuningCurve', () {
    final curve = TuningCurve.solve(const InharmonicityModel().b);

    test('A4 sounds at the reference', () {
      expect(curve.fundamentalHz(69), closeTo(440, 1e-6));
      expect(curve.centsFromEqual(69), closeTo(0, 1e-6));
    });

    test('a typical upright gets the stretched curve: flat bass, sharp treble, rising all the way', () {
      expect(curve.centsFromEqual(21), inInclusiveRange(-40, -5));
      expect(curve.centsFromEqual(108), inInclusiveRange(15, 40));
      for (var p = 22; p <= 108; p++) {
        expect(curve.centsFromEqual(p), greaterThan(curve.centsFromEqual(p - 1)), reason: '$p');
      }
    });

    test('the middle octave is beatless at 4:2 and the bass leans on 6:3', () {
      expect(curve.beatHz(57, 4, 69, 2), lessThan(0.1));
      expect(curve.mismatchCents(33, 6, 45, 3).abs(), lessThan(curve.mismatchCents(33, 2, 45, 1).abs()));
    });

    test('a stiffer treble string stretches the treble more', () {
      final stiff = const InharmonicityModel().withMeasurement(96, BMeasurement(0.02, 0.02, t));
      final c = TuningCurve.solve(stiff.b);
      expect(c.centsFromEqual(108), greaterThan(curve.centsFromEqual(108) + 2));
      expect(c.centsFromEqual(69), closeTo(0, 1e-6));
    });

    test('with no inharmonicity it stays within 2 cents of equal temperament', () {
      final flat = TuningCurve.solve((_) => 0);
      for (var p = 21; p <= 108; p++) {
        expect(flat.centsFromEqual(p).abs(), lessThan(2), reason: '$p');
      }
    });
  });
}
