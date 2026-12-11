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
}
