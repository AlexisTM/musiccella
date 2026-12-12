import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:score_model/score_model.dart';

import 'dsp/onset.dart';
import 'dsp/salience.dart';
import 'engine.dart';
import 'mic/mic_stream.dart';

class CalibrationException implements Exception {
  CalibrationException(this.message);
  final String message;
  @override
  String toString() => 'CalibrationException: $message';
}

class LoopbackResult {
  const LoopbackResult({
    required this.micLatency,
    required this.ownLevelByBand,
    required this.roundTrip,
    required this.outputLatency,
    required this.clicksHeard,
    required this.clicksPlayed,
  });

  /// Mic input latency: [roundTrip] minus [outputLatency].
  final Duration micLatency;

  /// Comb rise of the app's own notes at the mic per pitch band
  /// (`pitch ~/ 12`), normalised to velocity 100.
  final Map<int, double> ownLevelByBand;

  /// From a click entering the output buffer to its capture reaching the app.
  final Duration roundTrip;

  /// Output latency included in the presented frame, correction included.
  final Duration outputLatency;
  final int clicksHeard;
  final int clicksPlayed;

  Map<String, Object?> toJson() => {
    'micLatencyUs': micLatency.inMicroseconds,
    'roundTripUs': roundTrip.inMicroseconds,
    'outputLatencyUs': outputLatency.inMicroseconds,
    'ownLevelByBand': {for (final e in ownLevelByBand.entries) '${e.key}': e.value},
  };
}

/// Plays clicks and notes through the speaker, records them, and measures the
/// mic latency and the app's own level at the mic per pitch band (7.6, 10.1).
/// The speaker must be audible to the mic: headphones make it fail.
class LoopbackCalibrator {
  const LoopbackCalibrator({
    this.clicks = 8,
    this.clickInterval = const Duration(milliseconds: 300),
    this.bands = const [2, 3, 4, 5, 6, 7, 8],
    this.noteVelocity = 100,
    this.noteLength = const Duration(milliseconds: 350),
    this.noteGap = const Duration(milliseconds: 650),
  });

  final int clicks;
  final Duration clickInterval;

  /// Pitch bands (`pitch ~/ 12`) whose level is measured with the A of the band.
  final List<int> bands;
  final int noteVelocity;
  final Duration noteLength;
  final Duration noteGap;

  Future<LoopbackResult> run(AudioEngine e) async {
    final mic = await e.openMic();
    // One gain for the whole measurement, taken out of the levels at the end.
    final held = mic.inputGain.hold;
    mic.inputGain.hold = true;
    final sr = e.sampleRate;
    final captured = <MicBlock>[];
    final sub = mic.blocks.listen(captured.add);
    int frames(Duration d) => (d.inMicroseconds * sr / 1e6).round();

    final start = e.synth.presentedFrame + frames(const Duration(milliseconds: 400));
    final clickFrames = [for (var i = 0; i < clicks; i++) start + i * frames(clickInterval)];
    for (final f in clickFrames) {
      e.synth.clickAtFrame(f, accent: true);
    }
    final notesStart = clickFrames.last + frames(const Duration(milliseconds: 500));
    final notes = <(int pitch, int frame)>[];
    for (var i = 0; i < bands.length; i++) {
      final pitch = bands[i] * 12 + 9;
      if (pitch < 21 || pitch > 108) continue;
      final f = notesStart + i * frames(noteGap);
      notes.add((pitch, f));
      e.synth.noteOnAtFrame(pitch, noteVelocity, f);
      e.synth.noteOffAtFrame(pitch, f + frames(noteLength));
    }
    final end = (notes.isEmpty ? clickFrames.last : notes.last.$2) + frames(const Duration(milliseconds: 700));
    final deadline = DateTime.now().add(
      Duration(microseconds: ((end - e.synth.presentedFrame) * 1e6 / sr).round()) + const Duration(seconds: 3),
    );
    try {
      while (e.synth.presentedFrame < end) {
        if (DateTime.now().isAfter(deadline)) {
          throw CalibrationException('audio output stopped advancing');
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    } finally {
      await sub.cancel();
      mic.inputGain.hold = held;
    }
    final gain = mic.inputGain.linear;

    if (captured.isEmpty) throw CalibrationException('no audio captured');
    final first = captured.first.firstIndex;
    final total = captured.last.firstIndex + captured.last.samples.length - first;
    final audio = Float32List(total);
    for (final b in captured) {
      audio.setAll(b.firstIndex - first, b.samples);
    }
    final offset = captured.last.firstTimelineFrame - captured.last.firstIndex;
    double timelineOf(int i) => first + i + offset;
    int indexOf(num frame) => (frame - offset - first).round();

    final onsets = OnsetDetector(sampleRate: sr, thresholdDb: 6);
    final found = onsets.push(audio);
    onsets.dispose();
    final delays = <double>[];
    for (final f in clickFrames) {
      Onset? hit;
      for (final o in found) {
        final d = timelineOf(o.sample) - f;
        if (d >= -frames(const Duration(milliseconds: 5)) && d < frames(const Duration(milliseconds: 250))) {
          hit = o;
          break;
        }
      }
      if (hit == null) continue;
      delays.add(timelineOf(_refine(audio, hit.sample, sr)) - f);
    }
    if (delays.length < (clicks + 1) ~/ 2) {
      throw CalibrationException('heard ${delays.length} of $clicks clicks: is the speaker on and audible?');
    }
    delays.sort();
    final delayFrames = delays[delays.length ~/ 2];

    final levels = <int, double>{};
    final probe = SalienceDetector(sampleRate: sr);
    final window = probe.window;
    probe.dispose();
    for (final (pitch, f) in notes) {
      final at = indexOf(f + delayFrames);
      final from = math.max(0, at - 4 * window);
      final to = math.min(audio.length, at + window * 2);
      if (to <= at || at - from < 1024) continue;
      final s = SalienceDetector(sampleRate: sr, range: const PitchRange(21, 108));
      s.push(Float32List.sublistView(audio, from, to));
      final local = at - from;
      final before = local ~/ s.hop - 1;
      final after = s.frameEndingAfter(local + (0.6 * s.window).round());
      if (s.hasFrame(before) && s.hasFrame(after)) {
        levels[pitch ~/ 12] = s.rise(after: after, before: before).riseOf(pitch) * 100 / noteVelocity / gain;
      }
      s.dispose();
    }

    final platformOut = e.platformOutputLatency;
    final platformIn = mic.platformInputLatency;
    final delay = Duration(microseconds: (delayFrames * 1e6 / sr).round());
    final roundTrip = delay + platformOut + platformIn;
    final outputLatency = e.outputLatency;
    final result = LoopbackResult(
      micLatency: roundTrip - outputLatency,
      ownLevelByBand: Map.unmodifiable(levels),
      roundTrip: roundTrip,
      outputLatency: outputLatency,
      clicksHeard: delays.length,
      clicksPlayed: clicks,
    );
    mic.setMicLatency(result.micLatency);
    mic.setOwnLevels(result.ownLevelByBand);
    return result;
  }

  /// First sample near an onset reaching a quarter of the local peak.
  static int _refine(Float32List audio, int around, int sr) {
    final from = math.max(0, around - sr ~/ 200);
    final to = math.min(audio.length, around + sr ~/ 50);
    var peak = 0.0;
    for (var i = from; i < to; i++) {
      peak = math.max(peak, audio[i].abs());
    }
    for (var i = from; i < to; i++) {
      if (audio[i].abs() >= 0.25 * peak) return i;
    }
    return around;
  }
}
