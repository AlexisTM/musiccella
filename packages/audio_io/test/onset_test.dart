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
}
