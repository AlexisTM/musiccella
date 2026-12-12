import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score_model/score_model.dart';

import 'support/maps.dart';

void main() {
  /// Certain pitches found on the fixture chord (48, 55, 64 struck at 0.2 s) with the comb's own verdicts vetoed.
  Set<int> heard(Set<int> expected) {
    final wav = readWavMono('test/fixtures/mpe/chord.wav');
    final d = NoteDetector(
      sampleRate: wav.sampleRate,
      tuning: const NoteDetectorTuning(
        mpe: true,
        mpeDeadline: Duration(milliseconds: 160),
        mpeMargin: 0,
        mpeVeto: double.infinity,
      ),
      mpeModel: MultiPitchModel.fromDirectory('assets/mpe'),
    );
    addTearDown(d.dispose);
    final out = <int>{};
    final block = wav.sampleRate ~/ 100;
    for (var i = 0; i < (0.7 * wav.sampleRate).round(); i += block) {
      d.setExpected(expected);
      final notes = d.process(Float32List.sublistView(wav.samples, i, math.min(wav.samples.length, i + block)));
      out.addAll([
        for (final n in notes)
          if (n.pitch != null && n.certainty == InputCertainty.certain) n.pitch!,
      ]);
    }
    return out;
  }

  /// Certain notes with the sample fed when each came out, per detector, from
  /// [tuning] on the fixture chord; the detectors take each block in turn.
  List<List<(DetectedNote, int)>> run(NoteDetectorTuning tuning, MultiPitchModel model, {int detectors = 1}) {
    final wav = readWavMono('test/fixtures/mpe/chord.wav');
    final ds = [
      for (var k = 0; k < detectors; k++) NoteDetector(sampleRate: wav.sampleRate, tuning: tuning, mpeModel: model),
    ];
    for (final d in ds) {
      addTearDown(d.dispose);
    }
    final out = [for (final _ in ds) <(DetectedNote, int)>[]];
    final block = wav.sampleRate ~/ 100;
    for (var i = 0; i < (0.7 * wav.sampleRate).round(); i += block) {
      final end = math.min(wav.samples.length, i + block);
      for (var k = 0; k < ds.length; k++) {
        ds[k].setExpected({48, 55, 64});
        for (final n in ds[k].process(Float32List.sublistView(wav.samples, i, end))) {
          if (n.pitch != null && n.certainty == InputCertainty.certain) out[k].add((n, end));
        }
      }
    }
    return out;
  }

  /// Every file of the asset directory, the way the app hands them over.
  MultiPitchModel fromAssets() => MultiPitchModel.fromFiles({
    for (final f in Directory('assets/mpe').listSync().whereType<File>()) f.uri.pathSegments.last: f.readAsBytesSync(),
  });

  test('with a 40 ms deadline every chord tone heard comes out within 40 ms and one hop of its onset', () {
    final tuning = NoteDetectorTuning.forResponse(MicResponse.fast, detection: MicDetection.ai, aiDeadlineMs: 40);
    final notes = run(tuning, fromAssets()).single;
    expect(notes, isNotEmpty);
    for (final (n, at) in notes) {
      expect(at - n.sample, lessThanOrEqualTo((0.04 + 0.02) * 44100), reason: 'pitch ${n.pitch}');
    }
  });

  test('one model serves two detectors with identical outputs', () {
    final tuning = NoteDetectorTuning.forResponse(MicResponse.fast, detection: MicDetection.ai);
    final [a, b] = [
      for (final x in run(tuning, fromAssets(), detectors: 2))
        [for (final (n, at) in x) (n.sample, n.pitch, n.certainty, at)],
    ];
    expect(a, isNotEmpty);
    expect(b, a);
  });

  test('the network alone verifies an expected chord', () {
    expect(heard({48, 55, 64}), {48, 55, 64});
  });

  test('the network alone accepts no semitone neighbour of the chord', () {
    expect(heard({49, 56, 65}), isEmpty);
  });
}
