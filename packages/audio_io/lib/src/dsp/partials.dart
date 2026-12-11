import 'dart:ffi';
import 'dart:math' as math;
import 'dart:typed_data';

import '../native/bindings.dart';
import 'native_buffer.dart';

/// One measured partial of a tone.
class Partial {
  const Partial(this.n, this.hz, this.snr, {this.power = 0});

  /// Partial number, 1 for the fundamental.
  final int n;
  final double hz;

  /// Peak power of the windowed spectrum.
  final double power;

  /// Peak power over the noise between partials.
  final double snr;

  @override
  String toString() => 'Partial($n ${hz.toStringAsFixed(3)} Hz, snr ${snr.toStringAsFixed(0)})';
}

/// A stiff string fitted to measured partials: partial n sits at
/// `n * f0 * sqrt(1 + b * n * n)`.
class PartialFit {
  const PartialFit({
    required this.f0,
    required this.b,
    required this.sigmaCents,
    required this.sigmaB,
    required this.partials,
    required this.seconds,
  });

  /// Fundamental of the same string without stiffness.
  final double f0;

  /// Inharmonicity coefficient.
  final double b;

  /// One standard deviation of [fundamentalHz], in cents.
  final double sigmaCents;

  /// One standard deviation of [b].
  final double sigmaB;
  final List<Partial> partials;

  /// Length of audio analysed.
  final double seconds;

  double partialHz(int n) => n * f0 * math.sqrt(1 + b * n * n);

  /// The first partial: what is heard as the pitch.
  double get fundamentalHz => partialHz(1);

  /// How far [p] sits above the harmonic series of [fundamentalHz].
  double centsFromHarmonic(Partial p) => 1200 * math.log(p.hz / (p.n * fundamentalHz)) / math.ln2;

  @override
  String toString() =>
      'PartialFit(f1 ${fundamentalHz.toStringAsFixed(3)} Hz +-${sigmaCents.toStringAsFixed(2)}c, '
      'B ${b.toStringAsExponential(3)} +-${sigmaB.toStringAsExponential(1)}, ${partials.length} partials)';
}

/// Finds the partials of a held tone and fits [PartialFit] to them by
/// weighted least squares: `(f_n / n)^2 = f0^2 + f0^2 * b * n^2` is a line in
/// `n^2`. Peaks are found on a zero padded FFT of a Hann window, placed
/// between bins through the window's own spectral shape, then polished on
/// the exact DTFT, all partials in one native pass. With [exact] every probe
/// is an exact DTFT instead: the slow reference the fast path is held to.
class PartialAnalyzer {
  PartialAnalyzer({
    this.sampleRate = 48000,
    this.maxPartials = 24,
    double? maxHz,
    this.minSnr = 20,
    this.exact = false,
  }) : maxHz = maxHz ?? math.min(0.42 * sampleRate, 18000);

  final bool exact;

  final int sampleRate;
  final int maxPartials;

  /// Partials above this are not searched.
  final double maxHz;

  /// Power ratio a peak needs over the noise between partials.
  final double minSnr;

  static const _widestCents = 20.0;
  static const _outlierZ = 4.0;

  /// Peaks further below the strongest partial are distortion, not the string.
  static const _dynamicRange = 1e-7;

  Float64List _x = Float64List(0);

  // Held windows keep one length, so the last window is the one reused.
  Float64List _hann = Float64List(0);
  int _len = 0;
  double _bin = 1;

  final _rawBuf = NativeDoubles();
  final _xBuf = NativeDoubles();

  /// Sample rate of the audio being analysed, after decimation.
  double _rate = 48000;
  double _top = 18000;
  final _specBuf = NativeDoubles();
  final _hzBuf = NativeDoubles();
  final _outBuf = NativeDoubles();
  final _plans = <int, Pointer<Void>>{};
  Float64List _spec = Float64List(0);

  /// Width of one zero padded FFT bin, in Hz.
  double _df = 1;

  /// Fits the tone in [samples], which should start after the attack and hold
  /// at least ten periods. [roughHz] is the heard pitch within about 20 cents,
  /// [priorB] the expected inharmonicity.
  ///
  /// With [fixedB], the stiffness is taken as known and only the pitch is
  /// fitted: steadier on short stretches of audio.
  PartialFit? analyze(List<double> samples, double roughHz, {double priorB = 4e-4, double? fixedB}) {
    _load(samples, _factorFor(roughHz, fixedB ?? priorB));
    _fixedB = fixedB;
    final fit = _fit(roughHz, fixedB ?? priorB);
    if (fit == null || fixedB != null) return fit;
    final f1 = fit.fundamentalHz;
    if (_hasLowerOctave(fit)) return _fit(f1 / 2, priorB / 4) ?? fit;
    if (_missesOddPartials(fit)) return _fit(2 * f1, priorB * 4) ?? fit;
    return fit;
  }

  double? _fixedB;

  /// How far the audio can be decimated and still hold every partial searched.
  int _factorFor(double roughHz, double b) {
    if (exact) return 1;
    final f0 = roughHz / math.sqrt(1 + b);
    var n = 1;
    while (n < maxPartials && (n + 1) * f0 * math.sqrt(1 + b * (n + 1) * (n + 1)) < maxHz) {
      n++;
    }
    final highest = 1.08 * n * f0 * math.sqrt(1 + b * n * n);
    return (sampleRate / (2.5 * highest)).floor().clamp(1, 64);
  }

  void _load(List<double> samples, int factor) {
    final raw = _rawBuf.view(samples.length)..setAll(0, samples);
    if (factor > 1) {
      _len = aiDecimate(_rawBuf.ensure(samples.length), samples.length, factor, _xBuf.ensure(samples.length));
    } else {
      _len = samples.length;
      _xBuf.view(_len).setAll(0, raw);
    }
    _rate = sampleRate / factor;
    _top = factor > 1 ? math.min(maxHz, 0.4 * _rate) : maxHz;
    _x = _xBuf.view(_len);
    if (_hann.length != _len) {
      final m = _len - 1;
      _hann = Float64List.fromList([for (var i = 0; i < _len; i++) 0.5 - 0.5 * math.cos(2 * math.pi * i / m)]);
    }
    for (var i = 0; i < _len; i++) {
      _x[i] *= _hann[i];
    }
    _bin = _rate / _len;
    if (exact) return;
    var nfft = 4;
    while (nfft < _len) {
      nfft <<= 1;
    }
    // Four times padded keeps peaks within an eighth of a bin; the longest bass windows make do with two.
    nfft *= nfft <= 16384 ? 4 : 2;
    final plan = _plans[nfft] ??= aiSpecCreate(nfft);
    _spec = _specBuf.view(nfft ~/ 2 + 1);
    aiSpecPower(plan, _xBuf.ensure(_len), _len, _specBuf.ensure(nfft ~/ 2 + 1));
    _df = _rate / nfft;
  }

  /// Frees the native buffers and FFT plans.
  void dispose() {
    for (final p in _plans.values) {
      aiSpecDestroy(p);
    }
    _plans.clear();
    _rawBuf.free();
    _xBuf.free();
    _specBuf.free();
    _hzBuf.free();
    _outBuf.free();
  }

  PartialFit? _fit(double roughHz, double priorB) {
    var f0 = roughHz / math.sqrt(1 + priorB);
    var b = priorB;
    if (f0 < 4 * _bin) return null;
    final first = <Partial>[];
    PartialFit? fit;
    for (var n = 1; n <= math.min(8, _count(f0, b)); n++) {
      final centre = n * f0 * math.sqrt(1 + b * n * n);
      // Until two partials pin the stiffness down, allow for a prior several times off.
      final spread = _fixedB != null ? 0.2 * b : (first.length < 2 ? 4 * b : 4 * (fit?.sigmaB ?? b));
      final cents = _widestCents + 1731 * n * n * spread;
      final p = _peak(n, centre, centre * (math.pow(2, cents / 1200) - 1), f0);
      if (p == null) continue;
      first.add(p);
      fit = _solve(first, priorB);
      if (fit != null && first.length >= 2) {
        f0 = fit.f0;
        b = math.max(fit.b, 0);
      }
    }
    fit = _solve(first, priorB);
    if (fit == null) return null;
    final all = <Partial>[];
    for (var n = 1; n <= _count(fit.f0, fit.b); n++) {
      final centre = fit.partialHz(n);
      final p = _peak(n, centre, 4 * _sigmaHz(fit, n) + 0.75 * _bin, fit.f0);
      if (p != null) all.add(p);
    }
    fit = _solve(exact ? all : _polish(all), priorB) ?? fit;
    if ((math.log(fit.fundamentalHz / roughHz) / math.ln2).abs() * 1200 > 60) return null;
    return fit;
  }

  /// One parabolic step on the exact DTFT around every partial at once.
  List<Partial> _polish(List<Partial> ps) {
    if (ps.isEmpty) return ps;
    final h = 0.05 * _bin;
    final k = 3 * ps.length;
    final hz = _hzBuf.view(k);
    for (var i = 0; i < ps.length; i++) {
      hz[3 * i] = ps[i].hz - h;
      hz[3 * i + 1] = ps[i].hz;
      hz[3 * i + 2] = ps[i].hz + h;
    }
    aiDtftPower(_xBuf.ensure(_len), _len, _hzBuf.ensure(k), k, _rate, _outBuf.ensure(k));
    final p = _outBuf.view(k);
    return [
      for (var i = 0; i < ps.length; i++) _step(ps[i], p[3 * i], p[3 * i + 1], p[3 * i + 2], h),
    ];
  }

  static Partial _step(Partial p, double lo, double mid, double hi, double h) {
    final a = math.log(lo + 1e-300), b = math.log(mid + 1e-300), c = math.log(hi + 1e-300);
    final den = a - 2 * b + c;
    if (den >= 0) return p;
    final move = (0.5 * (a - c) / den).clamp(-1.0, 1.0) * h;
    return Partial(p.n, p.hz + move, p.snr, power: mid);
  }

  int _count(double f0, double b) {
    var n = 0;
    while (n < maxPartials && (n + 1) * f0 * math.sqrt(1 + b * (n + 1) * (n + 1)) < _top) {
      n++;
    }
    return n;
  }

  /// One standard deviation of partial [n] as [fit] predicts it.
  double _sigmaHz(PartialFit fit, int n) {
    final f = fit.partialHz(n);
    final dFdF0 = f / fit.f0;
    final dFdB = n * fit.f0 * n * n / (2 * math.sqrt(1 + fit.b * n * n));
    final sf0 = fit.fundamentalHz * fit.sigmaCents * math.ln2 / 1200;
    return math.sqrt(math.pow(dFdF0 * sf0, 2) + math.pow(dFdB * fit.sigmaB, 2));
  }

  /// Weighted least squares over [ps], dropping outliers. With one partial
  /// the stiffness stays at [priorB].
  PartialFit? _solve(List<Partial> ps, double priorB) {
    final loudest = ps.fold<double>(0, (a, p) => math.max(a, p.power));
    var use = [
      for (final p in ps)
        if (p.power >= _dynamicRange * loudest) p,
    ];
    for (var round = 0; round < 3; round++) {
      if (use.isEmpty) return null;
      final fixed = _fixedB;
      if (use.length == 1 || fixed != null) {
        final b = fixed ?? priorB;
        var sw = 0.0, swf = 0.0;
        for (final p in use) {
          final g = p.n * math.sqrt(1 + b * p.n * p.n);
          final w = 1 / math.pow(_sigmaOf(p), 2);
          sw += w * g * g;
          swf += w * g * p.hz;
        }
        final f0 = swf / sw;
        final z = [for (final p in use) (p.hz - p.n * f0 * math.sqrt(1 + b * p.n * p.n)) / _sigmaOf(p)];
        if (use.length > 2) {
          final spread = math.max(1.0, _median([for (final v in z) v.abs()]) * 1.4826);
          final keep = [
            for (var i = 0; i < use.length; i++)
              if (z[i].abs() <= _outlierZ * spread) use[i],
          ];
          if (round < 2 && keep.length < use.length && keep.isNotEmpty) {
            use = keep;
            continue;
          }
        }
        final dof = use.length - 1;
        final chi2 = z.fold<double>(0, (a, v) => a + v * v);
        final scale = dof > 0 ? math.max(1.0, chi2 / dof) : 1.0;
        final sigmaF0 = math.sqrt(scale / sw);
        use.sort((a, b) => a.n - b.n);
        return PartialFit(
          f0: f0,
          b: b,
          sigmaCents: 1200 / math.ln2 * sigmaF0 / f0,
          sigmaB: fixed == null ? b : 0,
          partials: use,
          seconds: _len / _rate,
        );
      }
      var sw = 0.0, sx = 0.0, sxx = 0.0, sy = 0.0, sxy = 0.0;
      for (final p in use) {
        final n2 = (p.n * p.n).toDouble();
        final y = math.pow(p.hz / p.n, 2).toDouble();
        final sy0 = 2 * p.hz / n2 * _sigmaOf(p);
        final w = 1 / (sy0 * sy0);
        sw += w;
        sx += w * n2;
        sxx += w * n2 * n2;
        sy += w * y;
        sxy += w * n2 * y;
      }
      final det = sw * sxx - sx * sx;
      if (det <= 0) return null;
      final alpha = (sxx * sy - sx * sxy) / det;
      final beta = (sw * sxy - sx * sy) / det;
      if (alpha <= 0) return null;
      final f0 = math.sqrt(alpha);
      final b = beta / alpha;
      final z = [for (final p in use) (p.hz - p.n * f0 * math.sqrt(1 + b * p.n * p.n)) / _sigmaOf(p)];
      final dof = use.length - 2;
      final chi2 = z.fold<double>(0, (a, v) => a + v * v);
      final scale = dof > 0 ? math.max(1.0, chi2 / dof) : 1.0;
      if (dof > 1) {
        final spread = math.max(1.0, _median([for (final v in z) v.abs()]) * 1.4826);
        final keep = [
          for (var i = 0; i < use.length; i++)
            if (z[i].abs() <= _outlierZ * spread) use[i],
        ];
        if (round < 2 && keep.length < use.length && keep.length >= 2) {
          use = keep;
          continue;
        }
      }
      final vAlpha = scale * sxx / det, vBeta = scale * sw / det, cov = -scale * sx / det;
      final f1sq = alpha + beta;
      final vF1sq = vAlpha + vBeta + 2 * cov;
      final sigmaF1 = math.sqrt(math.max(vF1sq, 0)) / (2 * math.sqrt(f1sq));
      final vB = vBeta / (alpha * alpha) + beta * beta * vAlpha / math.pow(alpha, 4) - 2 * beta * cov / math.pow(alpha, 3);
      use.sort((a, b) => a.n - b.n);
      return PartialFit(
        f0: f0,
        b: b,
        sigmaCents: 1200 / math.ln2 * sigmaF1 / math.sqrt(f1sq),
        sigmaB: math.sqrt(math.max(vB, 0)),
        partials: use,
        seconds: _len / _rate,
      );
    }
    return null;
  }

  /// Frequency precision of a Hann-window peak at this signal to noise ratio.
  double _sigmaOf(Partial p) => 0.4 * _bin / math.sqrt(math.min(p.snr, 1e6));

  static double _median(List<double> v) {
    v.sort();
    final m = v.length ~/ 2;
    return v.length.isOdd ? v[m] : 0.5 * (v[m - 1] + v[m]);
  }

  /// The strongest peak within [half] of [centre], if it stands clear of the
  /// noise between partials and is not at the edge of the search.
  Partial? _peak(int n, double centre, double half, double f0) {
    final nyquist = _rate / 2;
    half = half.clamp(0.75 * _bin, 0.3 * f0).toDouble();
    if (centre + half >= nyquist || centre - half <= 0) return null;
    if (!exact) return _peakOnSpectrum(n, centre, half, f0);
    final steps = math.max(2, (2 * half / (0.5 * _bin)).ceil());
    final step = 2 * half / steps;
    var best = -1.0, at = centre;
    var bestK = 0;
    for (var k = 0; k <= steps; k++) {
      final f = centre - half + k * step;
      final p = _power(f);
      if (p > best) {
        best = p;
        at = f;
        bestK = k;
      }
    }
    if (bestK == 0 || bestK == steps) return null;
    var f = at, top = best;
    var h = step;
    for (var k = 0; k < 8; k++) {
      final a = math.log(_power(f - h) + 1e-300);
      final b = math.log(top + 1e-300);
      final c = math.log(_power(f + h) + 1e-300);
      final den = a - 2 * b + c;
      if (den >= 0) break;
      final move = (0.5 * (a - c) / den).clamp(-1.0, 1.0) * h;
      final g = f + move;
      final pg = _power(g);
      if (pg >= top) {
        f = g;
        top = pg;
      }
      h /= 2;
      if (h < 1e-4 * _bin) break;
    }
    if ((f - centre).abs() > half) return null;
    final noise = _noise(f, f0);
    final snr = noise <= 0 ? 1e6 : top / noise;
    if (snr < minSnr) return null;
    return Partial(n, f, snr, power: top);
  }

  Partial? _peakOnSpectrum(int n, double centre, double half, double f0) {
    final top = _spec.length - 2;
    final lo = math.max(1, ((centre - half) / _df).ceil());
    final hi = math.min(top, ((centre + half) / _df).floor());
    if (hi - lo < 2) return null;
    var k = lo;
    for (var j = lo + 1; j <= hi; j++) {
      if (_spec[j] > _spec[k]) k = j;
    }
    if (k == lo || k == hi) return null;
    final f = (k + _hannOffset(_spec[k - 1], _spec[k + 1])) * _df;
    final noise = _noise(f, f0);
    final snr = noise <= 0 ? 1e6 : _spec[k] / noise;
    if (snr < minSnr) return null;
    return Partial(n, f, snr, power: _spec[k]);
  }

  /// Where the peak sits between bins, from the two neighbours of the top bin
  /// and the Hann window's spectral shape, in padded bins.
  double _hannOffset(double left, double right) {
    final r = _bin / _df;
    final ml = math.sqrt(left), mr = math.sqrt(right);
    double g(double v) => _hannKernel(-1 / r - v) * mr - _hannKernel(1 / r - v) * ml;
    var a = -1 / r, b = 1 / r;
    var ga = g(a);
    for (var i = 0; i < 40; i++) {
      final m = 0.5 * (a + b);
      final gm = g(m);
      if ((gm < 0) == (ga < 0)) {
        a = m;
        ga = gm;
      } else {
        b = m;
      }
    }
    return 0.5 * (a + b) * r;
  }

  /// Hann window spectrum magnitude [v] bins from its centre, peak 1.
  static double _hannKernel(double v) {
    final a = v.abs();
    if (a < 1e-9) return 1;
    if ((a - 1).abs() < 1e-9) return 0.5;
    return (math.sin(math.pi * a) / (math.pi * a * (1 - a * a))).abs();
  }

  /// Mean power between this partial and its neighbours. Noise power is
  /// exponentially distributed, so the median over ln 2 estimates its mean.
  double _noise(double f, double f0) {
    final v = <double>[];
    for (final d in const [-0.5, -0.44, -0.38, -0.32, 0.32, 0.38, 0.44, 0.5]) {
      final g = f + d * f0;
      if (g > _bin && g < _rate / 2 - _bin) v.add(exact ? _power(g) : _spec[(g / _df).round()]);
    }
    if (v.isEmpty) return 0;
    return _median(v) / math.ln2;
  }

  /// Exact DTFT power of the windowed audio at [hz] (Goertzel).
  double _power(double hz) {
    final c = 2 * math.cos(2 * math.pi * hz / _rate);
    final x = _x;
    var s1 = 0.0, s2 = 0.0;
    for (var i = 0; i < _len; i++) {
      final s0 = x[i] + c * s1 - s2;
      s2 = s1;
      s1 = s0;
    }
    return s1 * s1 + s2 * s2 - c * s1 * s2;
  }

  /// Odd partials of half the fitted pitch, about as strong as the fitted
  /// ones: the tracker took the octave above.
  bool _hasLowerOctave(PartialFit fit) {
    final f0 = fit.f0 / 2, b = fit.b / 4;
    if (f0 < 4 * _bin) return false;
    final loudest = fit.partials.fold<double>(0, (a, p) => math.max(a, p.power));
    var found = 0, tried = 0;
    for (var q = 1; q <= 7; q += 2) {
      final centre = q * f0 * math.sqrt(1 + b * q * q);
      if (centre >= _top) break;
      tried++;
      final p = _peak(q, centre, centre * (math.pow(2, 15 / 1200) - 1), f0);
      if (p != null && p.power >= 1e-3 * loudest) found++;
    }
    return tried >= 2 && found * 2 >= tried;
  }

  /// Only even partials found: the tracker took the octave below.
  bool _missesOddPartials(PartialFit fit) {
    final odd = fit.partials.where((p) => p.n.isOdd).length;
    final even = fit.partials.length - odd;
    return odd == 0 && even >= 3;
  }
}
