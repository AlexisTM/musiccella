import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/maps.dart';

/// test/fixtures/mpe is made by tool/export_mpe.py --fixture: a synthetic
/// chord and every fifth row of what PyTorch computes from it.
const _every = 5;

Float32List _floats(String path) => File(path).readAsBytesSync().buffer.asFloat32List();

void _parity(MultiPitchBackend backend) {
  final wav = readWavMono('test/fixtures/mpe/chord.wav');
  final features = _floats('test/fixtures/mpe/features.f32');
  final presence = _floats('test/fixtures/mpe/presence.f32');
  final model = MultiPitchModel.fromDirectory('assets/mpe');
  final zero = model.withBias(Float32List(model.bias.length));
  final e = MultiPitchEstimator(zero, sampleRate: wav.sampleRate, backend: backend);
  addTearDown(e.dispose);
  const hop = 882, heads = 5;
  final rows = wav.samples.length ~/ hop;
  expect(features.length, ((rows + _every - 1) ~/ _every) * 2 * MultiPitchEstimator.bands);
  var worstFeature = 0.0;
  final worstLogit = Float64List(rows);
  for (var r = 0; r < rows; r++) {
    expect(e.push(Float32List.sublistView(wav.samples, r * hop, (r + 1) * hop)), 1);
    if (r % _every != 0) continue;
    final k = r ~/ _every;
    final f = e.features();
    for (var i = 0; i < f.length; i++) {
      worstFeature = math.max(worstFeature, (f[i] - features[k * f.length + i]).abs());
    }
    for (var h = 0; h < heads; h++) {
      if (r - MultiPitchEstimator.delays[h] < 0) continue;
      final m = e.readRow(r - MultiPitchEstimator.delays[h], delay: MultiPitchEstimator.delays[h])!;
      for (var p = 0; p < m.length; p++) {
        worstLogit[r] = math.max(worstLogit[r], (m[p] - presence[(k * m.length + p) * heads + h]).abs());
      }
    }
  }
  final worst = worstLogit.reduce(math.max);
  printOnFailure('features $worstFeature logits $worst');
  stdout.writeln(
    'mpe parity on ${backend.name}: features max abs diff ${worstFeature.toStringAsExponential(2)}, '
    'logits ${worst.toStringAsExponential(2)}',
  );
  expect(e.backend, backend);
  expect(worstFeature, lessThan(1e-4));
  expect(worst, lessThan(1e-3));
}

void main() {
  final gles = MultiPitchModel.fromDirectory('assets/mpe').backends.contains(MultiPitchBackend.gles);
  for (final backend in [MultiPitchBackend.cpu, MultiPitchBackend.gles]) {
    test(
      'front-end and network on ${backend.name} match PyTorch on the fixture chord',
      () => _parity(backend),
      skip: backend == MultiPitchBackend.gles && !gles ? 'no OpenGL ES 3.1 here' : false,
    );
  }

  test('the chord is heard, and the same at 48 kHz', () {
    final wav = readWavMono('test/fixtures/mpe/chord.wav');
    final model = MultiPitchModel.fromDirectory('assets/mpe');
    Set<int> sounding(Float32List x, int rate) {
      final e = MultiPitchEstimator(model, sampleRate: rate);
      addTearDown(e.dispose);
      // Rows ending by 0.7 s, half a second into the chord.
      e.push(Float32List.sublistView(x, 0, (0.7 * rate).round()));
      final m = e.read(Duration.zero)!.margins;
      return {
        for (var p = 0; p < m.length; p++)
          if (m[p] >= 0) p + MultiPitchEstimator.lowPitch,
      };
    }

    expect(sounding(wav.samples, wav.sampleRate), {48, 55, 64});
    final up = Float32List(wav.samples.length * 48000 ~/ 44100);
    for (var i = 0; i < up.length; i++) {
      final x = i * 44100 / 48000, k = x.floor();
      up[i] = k + 1 < wav.samples.length ? wav.samples[k] + (x - k) * (wav.samples[k + 1] - wav.samples[k]) : 0;
    }
    expect(sounding(up, 48000), {48, 55, 64});
  });
}
