import 'dart:math' as math;
import 'dart:typed_data';

const sr = 48000;

double pitchHz(num pitch, {double stretch = 0}) => 440.0 * math.pow(2, (pitch - 69) / 12 * (1200 + stretch) / 1200);

/// Piano string inharmonicity of the synthetic tones: 1.2 times the detector's
/// own model, so the tests do not grade the detector on its exact assumption.
double inharmonicity(num pitch) {
  const px = [21, 40, 60, 84, 108];
  const py = [-3.3, -3.9, -3.4, -2.9, -2.1];
  double logB;
  if (pitch <= px.first) {
    logB = py.first;
  } else if (pitch >= px.last) {
    logB = py.last;
  } else {
    var i = 1;
    while (pitch > px[i]) {
      i++;
    }
    final t = (pitch - px[i - 1]) / (px[i] - px[i - 1]);
    logB = py[i - 1] + t * (py[i] - py[i - 1]);
  }
  return 1.2 * math.pow(10, logB).toDouble();
}

/// A piano-like tone: inharmonic partials with 1/n amplitudes, a hammer notch
/// at the 8th partial, faster decay for higher partials, a 3 ms attack.
/// [lowCut] attenuates partials below it like a phone microphone.
Float32List pianoTone(
  int pitch,
  double seconds, {
  double amplitude = 0.3,
  int seed = 0,
  double stretch = 0,
  double lowCut = 0,
  int partials = 30,
}) {
  final rng = math.Random(seed * 131 + pitch);
  final n = (seconds * sr).round();
  final out = Float64List(n);
  final f0 = pitchHz(pitch, stretch: stretch);
  final b = inharmonicity(pitch);
  for (var k = 1; k <= partials; k++) {
    final fk = k * f0 * math.sqrt((1 + b * k * k) / (1 + b));
    if (fk > 0.45 * sr) break;
    var a = 1.0 / k;
    if (k % 8 == 0) a *= 0.2;
    if (lowCut > 0 && fk < lowCut) a *= (fk / lowCut) * (fk / lowCut);
    final decay = 1.5 + 0.4 * k * f0 / 1000;
    final phase = rng.nextDouble() * 2 * math.pi;
    final w = 2 * math.pi * fk / sr;
    for (var i = 0; i < n; i++) {
      out[i] += a * math.exp(-decay * i / sr) * math.sin(w * i + phase);
    }
  }
  var peak = 1e-9;
  for (var i = 0; i < n; i++) {
    final attack = math.min(1.0, i / (0.003 * sr));
    out[i] *= attack;
    peak = math.max(peak, out[i].abs());
  }
  return Float32List.fromList([for (final v in out) v / peak * amplitude]);
}

/// Mixes tones into a buffer of [seconds], each starting at its sample offset,
/// plus a little noise.
Float32List mix(double seconds, List<(Float32List, int)> parts, {double noise = 1e-4}) {
  final n = (seconds * sr).round();
  final out = Float32List(n);
  for (final (tone, at) in parts) {
    for (var i = 0; i < tone.length && at + i < n; i++) {
      out[at + i] += tone[i];
    }
  }
  final rng = math.Random(7);
  for (var i = 0; i < n; i++) {
    out[i] += (rng.nextDouble() * 2 - 1) * noise * 1.7;
  }
  return out;
}

Float32List sine(double hz, double seconds, {double amplitude = 0.5}) {
  final n = (seconds * sr).round();
  return Float32List.fromList([for (var i = 0; i < n; i++) amplitude * math.sin(2 * math.pi * hz * i / sr)]);
}

Float32List sawtooth(double hz, double seconds, {double amplitude = 0.5}) {
  final n = (seconds * sr).round();
  return Float32List.fromList([for (var i = 0; i < n; i++) amplitude * (2 * ((hz * i / sr) % 1.0) - 1)]);
}

Float32List noiseBurst(double seconds, {double amplitude = 0.3, int seed = 3}) {
  final rng = math.Random(seed);
  final n = (seconds * sr).round();
  return Float32List.fromList([
    for (var i = 0; i < n; i++) amplitude * (rng.nextDouble() * 2 - 1) * math.exp(-i / (0.05 * sr)),
  ]);
}

double rms(Float32List x, int from, int to, {int stride = 1, int offset = 0}) {
  var e = 0.0;
  var c = 0;
  for (var i = from; i < to; i++) {
    final v = x[i * stride + offset];
    e += v * v;
    c++;
  }
  return c == 0 ? 0 : math.sqrt(e / c);
}
