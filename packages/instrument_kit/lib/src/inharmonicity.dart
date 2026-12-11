import 'dart:math' as math;

import 'package:score_model/score_model.dart';

/// Inharmonicity measured on one note, with its uncertainty in decades.
class BMeasurement {
  const BMeasurement(this.b, this.sigmaLog10, this.at);

  /// From a fit's coefficient and its one standard deviation.
  factory BMeasurement.fromFit(double b, double sigmaB, DateTime at) {
    if (!(b > 0 && b.isFinite)) throw ArgumentError.value(b, 'b', 'must be positive');
    if (!(sigmaB >= 0 && sigmaB.isFinite)) throw ArgumentError.value(sigmaB, 'sigmaB', 'must be finite');
    return BMeasurement(b, math.max(sigmaB / (b * math.ln10), 0.005), at);
  }

  final double b;

  /// One standard deviation of log10 [b].
  final double sigmaLog10;
  final DateTime at;

  double get log10B => math.log(b) / math.ln10;

  /// Both measurements as one, weighted by precision. A measurement far
  /// outside the other's error means the string changed: the newer wins.
  BMeasurement merge(BMeasurement newer) {
    final s2 = sigmaLog10 * sigmaLog10 + newer.sigmaLog10 * newer.sigmaLog10;
    if ((newer.log10B - log10B).abs() > 3 * math.sqrt(s2)) return newer;
    final w1 = 1 / (sigmaLog10 * sigmaLog10), w2 = 1 / (newer.sigmaLog10 * newer.sigmaLog10);
    final l = (w1 * log10B + w2 * newer.log10B) / (w1 + w2);
    return BMeasurement(math.pow(10, l).toDouble(), math.sqrt(1 / (w1 + w2)), newer.at);
  }

  Map<String, Object?> toJson() => {'b': b, 'sigma': sigmaLog10, 'at': at.toIso8601String()};

  factory BMeasurement.fromJson(Map<String, Object?> j) {
    final b = (j['b'] as num).toDouble();
    if (!(b > 0 && b.isFinite)) throw FormatException('b must be positive', b);
    final sigma = (j['sigma'] as num).toDouble();
    if (!(sigma > 0 && sigma.isFinite)) throw FormatException('sigma must be positive', sigma);
    return BMeasurement(b, sigma, DateTime.parse(j['at'] as String));
  }
}

/// Inharmonicity across the instrument: a typical curve, pulled towards the
/// notes measured on this instrument. Near a measured note the curve follows
/// it; between measurements it blends them; far away it falls back to the
/// typical curve (a Gaussian kernel posterior mean in log10 B).
class InharmonicityModel {
  const InharmonicityModel({
    this.typical = uprightCurve,
    this.measured = const {},
    this.typicalSigma = 0.2,
    this.reachSemitones = 5,
  });

  /// log10 B by pitch, fitted to the partials of a recorded upright (the same
  /// knots the mic detector uses): lowest around the bass break.
  static const uprightCurve = <(int, double)>[(21, -3.6), (44, -4.25), (60, -3.5), (84, -2.75), (108, -2.0)];

  final List<(int, double)> typical;
  final Map<int, BMeasurement> measured;

  /// How far, in decades, a real instrument may sit from [typical].
  final double typicalSigma;

  /// How far along the keyboard one measurement informs its neighbours.
  final double reachSemitones;

  double typicalLog10(num pitch) {
    if (pitch <= typical.first.$1) return typical.first.$2;
    for (var i = 1; i < typical.length; i++) {
      final (p1, l1) = typical[i];
      if (pitch <= p1) {
        final (p0, l0) = typical[i - 1];
        return l0 + (pitch - p0) / (p1 - p0) * (l1 - l0);
      }
    }
    return typical.last.$2;
  }

  double log10B(int pitch) {
    var num = 0.0, den = 1 / (typicalSigma * typicalSigma);
    for (final e in measured.entries) {
      final d = (pitch - e.key) / reachSemitones;
      final k = math.exp(-0.5 * d * d);
      final w = k / (e.value.sigmaLog10 * e.value.sigmaLog10);
      num += w * (e.value.log10B - typicalLog10(e.key));
      den += w;
    }
    return typicalLog10(pitch) + num / den;
  }

  double b(int pitch) => math.pow(10, log10B(pitch)).toDouble();

  InharmonicityModel withMeasurement(int pitch, BMeasurement m) {
    final old = measured[pitch];
    return InharmonicityModel(
      typical: typical,
      measured: {...measured, pitch: old == null ? m : old.merge(m)},
      typicalSigma: typicalSigma,
      reachSemitones: reachSemitones,
    );
  }

  InharmonicityModel withoutMeasurements() =>
      InharmonicityModel(typical: typical, typicalSigma: typicalSigma, reachSemitones: reachSemitones);

  Map<String, Object?> measuredToJson() => {for (final e in measured.entries) '${e.key}': e.value.toJson()};

  /// Skips malformed entries so one bad note doesn't lose the rest.
  InharmonicityModel withMeasuredJson(Map<String, Object?> j) {
    final measured = <int, BMeasurement>{};
    for (final e in j.entries) {
      try {
        measured[int.parse(e.key)] = BMeasurement.fromJson((e.value! as Map).cast<String, Object?>());
      } catch (_) {}
    }
    return InharmonicityModel(
      typical: typical,
      measured: measured,
      typicalSigma: typicalSigma,
      reachSemitones: reachSemitones,
    );
  }
}

/// Where each note should be tuned on an instrument with stiff strings.
///
/// Notes are unknowns `x = log2(f0)` of their flexible-string fundamental.
/// Every octave (2:1, 4:2, 6:3, 8:4), twelfth (3:1, 6:2) and double octave
/// (4:1, 8:2) asks two partials to coincide, which is linear in `x` once the
/// inharmonicity of both notes is known. Each request is weighted by how
/// audible its partials are, so the bass leans on 6:3 octaves and the treble
/// on 2:1. A light curvature penalty keeps the curve smooth, and A4's first
/// partial is held at the reference. One linear least squares solve, over
/// the whole keyboard and [range] so every key and A4 get a real target.
class TuningCurve {
  TuningCurve._(this.range, this.a4, this._x, this._b);

  factory TuningCurve.solve(
    double Function(int pitch) b, {
    PitchRange range = const PitchRange(21, 108),
    double a4 = 440,
    double smoothness = 0.05,
  }) {
    range = PitchRange(math.min(range.low, 21), math.max(range.high, 108));
    final lo = range.low, n = range.high - range.low + 1;
    final bs = [for (var i = 0; i < n; i++) b(lo + i)];
    final m = List.generate(n, (_) => List<double>.filled(n, 0));
    final r = List<double>.filled(n, 0);
    double et(int i) => _log2(a4) + (lo + i - 69) / 12;

    void pair(int i, int j, double c, double w) {
      m[i][i] += w;
      m[j][j] += w;
      m[i][j] -= w;
      m[j][i] -= w;
      r[j] += w * c;
      r[i] -= w * c;
    }

    for (final (d, weight, ratios) in _intervals) {
      for (var i = 0; i + d < n; i++) {
        final j = i + d;
        final fi = math.pow(2, et(i)).toDouble(), fj = math.pow(2, et(j)).toDouble();
        for (final (p, q) in ratios) {
          final w = weight * _audible(p * fi) * _audible(q * fj) / (p * q);
          if (w < 1e-9) continue;
          final c = _log2(p / q) + 0.5 * _log2(1 + bs[i] * p * p) - 0.5 * _log2(1 + bs[j] * q * q);
          pair(i, j, c, w);
        }
      }
    }
    for (var i = 1; i + 1 < n; i++) {
      final k = [i - 1, i, i + 1];
      const a = [1.0, -2.0, 1.0];
      for (var u = 0; u < 3; u++) {
        for (var v = 0; v < 3; v++) {
          m[k[u]][k[v]] += smoothness * a[u] * a[v];
        }
      }
    }
    for (var i = 0; i < n; i++) {
      m[i][i] += 1e-9;
      r[i] += 1e-9 * et(i);
    }
    final anchor = 69 - lo;
    const pin = 1e6;
    m[anchor][anchor] += pin;
    r[anchor] += pin * (et(anchor) - 0.5 * _log2(1 + bs[anchor]));
    return TuningCurve._(range, a4, _cholesky(m, r), bs);
  }

  final PitchRange range;
  final double a4;
  final List<double> _x;
  final List<double> _b;

  static const _intervals = <(int, double, List<(int, int)>)>[
    (12, 1.0, [(2, 1), (4, 2), (6, 3), (8, 4)]),
    (19, 0.7, [(3, 1), (6, 2)]),
    (24, 0.5, [(4, 1), (8, 2)]),
  ];

  int _i(int pitch) => (pitch - range.low).clamp(0, _x.length - 1);

  /// Inharmonicity this curve was solved for.
  double b(int pitch) => _b[_i(pitch)];

  /// Frequency of partial [n] of [pitch] when it is in tune.
  double partialHz(int pitch, int n) => n * math.pow(2, _x[_i(pitch)]) * math.sqrt(1 + b(pitch) * n * n);

  /// Target of the first partial, the frequency a tuner compares.
  double fundamentalHz(int pitch) => partialHz(pitch, 1);

  double centsFromEqual(int pitch) => 1200 * _log2(fundamentalHz(pitch) / (a4 * math.pow(2, (pitch - 69) / 12)));

  /// Beats per second between partial [p] of [lower] and partial [q] of [upper].
  double beatHz(int lower, int p, int upper, int q) => (partialHz(lower, p) - partialHz(upper, q)).abs();

  /// How far partial [q] of [upper] sits above partial [p] of [lower], in cents.
  double mismatchCents(int lower, int p, int upper, int q) =>
      1200 * _log2(partialHz(upper, q) / partialHz(lower, p));

  static double _log2(double v) => math.log(v) / math.ln2;

  /// How much a beat between partials at [hz] is heard: little below 60 Hz or
  /// above 8 kHz, fully between 250 Hz and 2.5 kHz.
  static double _audible(double hz) {
    double ramp(double from, double to) {
      final t = ((_log2(hz) - _log2(from)) / (_log2(to) - _log2(from))).clamp(0.0, 1.0);
      return t * t * (3 - 2 * t);
    }

    return ramp(60, 250) * (1 - ramp(2500, 8000));
  }

  /// Solves the symmetric positive definite system [a] x = [b], whose
  /// entries vanish more than [band] off the diagonal, by banded Cholesky.
  static List<double> _cholesky(List<List<double>> a, List<double> b, {int band = 24}) {
    final n = b.length;
    final l = List.generate(n, (_) => List<double>.filled(band + 1, 0));
    double at(int i, int j) => l[i][i - j];
    for (var i = 0; i < n; i++) {
      for (var j = math.max(0, i - band); j <= i; j++) {
        var s = a[i][j];
        for (var k = math.max(0, i - band); k < j; k++) {
          if (j - k <= band) s -= at(i, k) * at(j, k);
        }
        l[i][i - j] = i == j ? math.sqrt(s) : s / at(j, j);
      }
    }
    final y = List<double>.filled(n, 0);
    for (var i = 0; i < n; i++) {
      var s = b[i];
      for (var k = math.max(0, i - band); k < i; k++) {
        s -= at(i, k) * y[k];
      }
      y[i] = s / at(i, i);
    }
    final x = List<double>.filled(n, 0);
    for (var i = n - 1; i >= 0; i--) {
      var s = y[i];
      for (var k = i + 1; k <= math.min(n - 1, i + band); k++) {
        s -= at(k, i) * x[k];
      }
      x[i] = s / at(i, i);
    }
    return x;
  }
}
