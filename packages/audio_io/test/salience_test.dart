import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/signals.dart';

/// Rise analysis around a tone struck at [onset] in [x].
RiseAnalysis analyse(Float32List x, int onset, SalienceDetector s) {
  final before = onset ~/ s.hop - 1;
  final after = s.frameEndingAfter(onset + (0.6 * s.window).round());
  s.push(Float32List.sublistView(x, 0, (after + 1) * s.hop));
  return s.rise(after: after, before: before);
}

const onset = 24000;

RiseAnalysis struck(List<(int, double)> notes, {double lowCut = 0, double stretch = 0}) {
  final x = mix(1.5, [
    for (final (p, a) in notes) (pianoTone(p, 1.2, amplitude: a, lowCut: lowCut, stretch: stretch), onset),
  ]);
  final s = SalienceDetector(stretchCentsPerOctave: stretch);
  addTearDown(s.dispose);
  return analyse(x, onset, s);
}

int topPitch(RiseAnalysis ra, {int low = 21, int high = 108}) {
  var best = low;
  for (var p = low; p <= high; p++) {
    if (ra.riseOf(p) > ra.riseOf(best)) best = p;
  }
  return best;
}

/// Partials of [pitch] as [pianoTone] lays them out, but on one clock: sample
/// i of the result is time [from] + i, so two calls continue each other in
/// phase, [shift] radians apart, with [gain] on the amplitude at [from].
Float32List coherentTone(int pitch, int from, int length, {double shift = 0, double gain = 1}) {
  final out = Float32List(length);
  final f0 = pitchHz(pitch), b = inharmonicity(pitch);
  final rng = math.Random(pitch);
  for (var k = 1; k <= 20; k++) {
    final fk = k * f0 * math.sqrt((1 + b * k * k) / (1 + b));
    if (fk > 0.45 * sr) break;
    final a = 0.1 / k, decay = 1.5 + 0.4 * k * f0 / 1000, phase = rng.nextDouble() * 2 * math.pi;
    final level = gain * math.exp(-decay * from / sr);
    for (var i = 0; i < length; i++) {
      final attack = math.min(1.0, i / (0.003 * sr));
      out[i] +=
          attack * a * level * math.exp(-decay * i / sr) * math.sin(2 * math.pi * fk * (from + i) / sr + phase + shift);
    }
  }
  return out;
}

void main() {
  test('frames come every hop and scores cover the analysed pitches', () {
    final s = SalienceDetector();
    addTearDown(s.dispose);
    expect(s.lowPitch, 2);
    expect(s.push(Float32List(512 * 10)), 10);
    expect(s.scores(9).length, s.pitchCount);
  });

  test('a single piano tone peaks at its own pitch', () {
    for (final p in [33, 48, 60, 72, 96]) {
      final ra = struck([(p, 0.3)]);
      expect(topPitch(ra), p, reason: 'pitch $p');
    }
  });

  test('stretched tuning is followed when the detector knows the stretch', () {
    final ra = struck([(76, 0.3)], stretch: 8);
    expect(topPitch(ra), 76);
  });

  test('a low note without its fundamental is still found by its harmonics', () {
    final ra = struck([(36, 0.3)], lowCut: 250);
    expect(topPitch(ra, low: 30, high: 60), 36);
  });

  test('the octave below shares only the even partials of a sounding note', () {
    final ra = struck([(60, 0.3)]);
    expect(ra.evenOf(48), greaterThan(5 * ra.oddOf(48)));
    expect(ra.thirdOf(41), greaterThan(5 * ra.otherOf(41)));
  });

  test('a real lower note lights its in-between partials', () {
    final ra = struck([(48, 0.3)]);
    expect(ra.evenOf(48) / ra.oddOf(48), lessThan(1.6));
  });

  test('a chord keeps each tone among the strongest rises', () {
    final ra = struck([(60, 0.3), (64, 0.3), (67, 0.3)]);
    final top = ra.maxRise;
    for (final p in [60, 64, 67]) {
      expect(ra.riseOf(p), greaterThan(0.6 * top), reason: 'pitch $p');
    }
  });

  test('a template spreads mostly onto its own pitch and its harmonic relatives', () {
    final s = SalienceDetector();
    addTearDown(s.dispose);
    final t = s.template(60);
    final self = t[60 - s.lowPitch];
    expect(t[61 - s.lowPitch], lessThan(0.5 * self));
    expect(t[48 - s.lowPitch], greaterThan(0.3 * self));
  });

  test('a short absolute tail hears a tone within two hops of its start', () {
    const start = 24000;
    final x = mix(1.0, [(sine(440, 0.5, amplitude: 0.3), start)]);
    final s = SalienceDetector(tailMs: 10);
    final hann = SalienceDetector();
    addTearDown(s.dispose);
    addTearDown(hann.dispose);
    for (var r = 0; r < s.resolutions; r++) {
      expect(s.delayOf(r), 480);
      expect(hann.delayOf(r), hann.windowOf(r) ~/ 2);
    }
    final frame = s.frameEndingAfter(start + s.delayOf(2) + 2 * s.hop);
    s.push(Float32List.sublistView(x, 0, s.frameEnd(frame)));
    hann.push(Float32List.sublistView(x, 0, s.frameEnd(frame)));
    final scores = s.scores(frame);
    var top = 0;
    for (var i = 1; i < scores.length; i++) {
      if (scores[i] > scores[top]) top = i;
    }
    expect(top + s.lowPitch, 69);
    expect(scores[top], greaterThan(5 * hann.scores(frame)[top]));
  });

  test('symmetric and asymmetric windows agree on a chord once they are full', () {
    final x = mix(1.5, [
      for (final p in [57, 64]) (pianoTone(p, 1.2, amplitude: 0.3), onset),
    ]);
    for (final tailMs in [0.0, 10.0, 30.0]) {
      final s = SalienceDetector(tailMs: tailMs);
      addTearDown(s.dispose);
      final after = s.frameEndingAfter(onset + s.window + s.hop);
      s.push(Float32List.sublistView(x, 0, s.frameEnd(after)));
      s.rise(after: after, before: onset ~/ s.hop - 1);
      final top = s.estimate(maxVoices: 2).pitches.map((e) => e.$1).toSet();
      expect(top, {57, 64}, reason: 'tail $tailMs ms');
    }
  });

  group('rise modes', () {
    SalienceDetector make({bool complex = false, bool reassign = false}) {
      final s = SalienceDetector(tailMs: 10)..setRiseMode(complex: complex, reassign: reassign);
      addTearDown(s.dispose);
      return s;
    }

    RiseAnalysis look(SalienceDetector s, Float32List x, int after, {bool since = false}) {
      s.push(Float32List.sublistView(x, 0, s.frameEnd(after)));
      return s.rise(after: after, before: onset ~/ s.hop - 1, since: since ? onset : null);
    }

    test('a re-struck A4 out of phase with its ringing self shows in the complex rise only', () {
      final x = mix(1.2, [
        (coherentTone(69, 0, 57600), 0),
        (coherentTone(69, onset, 33600, shift: math.pi / 2), onset),
      ]);
      final plain = make(), complex = make(complex: true);
      final after = plain.frameEndingAfter(onset + 2400);
      final m = look(plain, x, after).riseOf(69), c = look(complex, x, after).riseOf(69);
      expect(c, greaterThan(2 * m));
      expect(topPitch(look(make(complex: true), x, after)), 69);
    });

    test('E4 added to a held C4 and G4: the complex rise tops E4, nothing at C4 or G4', () {
      final x = mix(1.2, [
        (coherentTone(60, 0, 57600), 0),
        (coherentTone(67, 0, 57600), 0),
        (coherentTone(64, onset, 33600, gain: 3), onset),
      ]);
      final s = make(complex: true);
      final ra = look(s, x, s.frameEndingAfter(onset + 4800));
      expect(topPitch(ra), 64);
      expect(ra.riseOf(60), lessThan(0.2 * ra.riseOf(64)));
      expect(ra.riseOf(67), lessThan(0.2 * ra.riseOf(64)));
    });

    test('the onset window over a held C3 tops the new A4, as a full window over new sound does', () {
      final x = mix(1.5, [(coherentTone(48, 0, 72000), 0), (coherentTone(69, onset, 48000, gain: 2), onset)]);
      final since = make(complex: true);
      final ra = look(since, x, since.frameEndingAfter(onset + 2880), since: true);
      final full = make();
      final later = look(full, x, full.frameEndingAfter(onset + full.window + full.hop));
      expect(topPitch(ra), topPitch(later));
      expect(topPitch(ra), 69);
      expect(ra.riseOf(48), lessThan(0.3 * ra.riseOf(69)));
    });

    test('A0 against A#0 60 ms after the strike: the reassigned comb tells them apart, the plain one does not', () {
      for (final pitch in [21, 22]) {
        final x = mix(1.2, [(pianoTone(pitch, 0.8, amplitude: 0.4), onset)]);
        final plain = make(), sharp = make(complex: true, reassign: true);
        final after = plain.frameEndingAfter(onset + 2880);
        expect(topPitch(look(plain, x, after), low: 21, high: 46), isNot(pitch), reason: 'plain $pitch');
        expect(topPitch(look(sharp, x, after), low: 21, high: 46), pitch, reason: 'reassigned $pitch');
      }
    });

    test('the optimal window keeps its fall and concentrates more energy than sin² over it', () {
      final opt = SalienceDetector(tailMs: 10, optimalWindow: true);
      addTearDown(opt.dispose);
      for (var r = 0; r < opt.resolutions; r++) {
        expect(opt.delayOf(r), 480);
      }
      final x = mix(1.0, [(sine(440, 0.6, amplitude: 0.3), 0)]);
      final plain = make();
      final frame = opt.frameEndingAfter(30000);
      opt.push(Float32List.sublistView(x, 0, opt.frameEnd(frame)));
      plain.push(Float32List.sublistView(x, 0, plain.frameEnd(frame)));
      final a = opt.scores(frame), b = plain.scores(frame);
      double share(Float32List v) => v[69 - opt.lowPitch] / v.fold(0.0, (t, e) => t + e);
      expect(share(a), greaterThanOrEqualTo(share(b)));
    });
  });
}
