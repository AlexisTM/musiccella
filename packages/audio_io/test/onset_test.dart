import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/signals.dart';

void main() {
  test('each strike is found once, within 4 ms, with no onsets in the decays', () {
    final starts = [12000, 40000, 70000, 95000];
    final x = mix(2.5, [
      (pianoTone(48, 1.0, amplitude: 0.3), starts[0]),
      (pianoTone(64, 1.0, amplitude: 0.12), starts[1]),
      (pianoTone(33, 1.0, amplitude: 0.3), starts[2]),
      (pianoTone(84, 1.0, amplitude: 0.2), starts[3]),
    ]);
    final d = OnsetDetector();
    addTearDown(d.dispose);
    final found = <Onset>[];
    for (var i = 0; i < x.length; i += 1000) {
      found.addAll(d.push(x.sublist(i, i + 1000 > x.length ? x.length : i + 1000)));
    }
    expect(found.map((o) => o.sample).toList(), hasLength(starts.length));
    for (var i = 0; i < starts.length; i++) {
      expect((found[i].sample - starts[i]).abs(), lessThan(sr * 0.004), reason: 'strike $i at ${found[i].sample}');
    }
  });

  test('a soft note struck over a sustained one is still an onset', () {
    final x = mix(2.0, [(pianoTone(48, 1.9, amplitude: 0.3), 4800), (pianoTone(67, 1.0, amplitude: 0.08), 48000)]);
    final d = OnsetDetector();
    addTearDown(d.dispose);
    final found = d.push(x);
    expect(found, hasLength(2));
    expect((found[1].sample - 48000).abs(), lessThan(sr * 0.004));
    expect(found[1].levelDb, lessThan(0));
  });

  test('silence and steady noise give nothing', () {
    final d = OnsetDetector();
    addTearDown(d.dispose);
    expect(d.push(mix(1.0, [], noise: 1e-3)), isEmpty);
  });

  test('a second tier finds exactly what a detector of its own would, from one analysis', () {
    final x = mix(3, [
      for (final (p, at, a) in [(60, 4800, 0.3), (64, 30000, 0.05), (67, 52000, 0.3), (72, 60000, 0.02)])
        (pianoTone(p, 1.5, amplitude: a), at),
    ]);
    final strong = OnsetDetector(), weak = OnsetDetector(thresholdDb: 4);
    final tiers = OnsetDetector()..addTier(4);
    addTearDown(strong.dispose);
    addTearDown(weak.dispose);
    addTearDown(tiers.dispose);
    final s = <int>[], w = <int>[], t0 = <int>[], t1 = <int>[];
    for (var i = 0; i < x.length; i += 480) {
      final block = Float32List.sublistView(x, i, i + 480 > x.length ? x.length : i + 480);
      s.addAll(strong.push(block).map((o) => o.sample));
      w.addAll(weak.push(block).map((o) => o.sample));
      for (final (o, tier) in tiers.pushTiers(block)) {
        (tier == 0 ? t0 : t1).add(o.sample);
      }
    }
    expect(t0, s);
    expect(t1, w);
    expect(w.length, greaterThan(s.length));
  });
}
