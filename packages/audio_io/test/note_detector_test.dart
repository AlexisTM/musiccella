import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score_model/score_model.dart';

import 'support/signals.dart';

const onset = 24000;

List<DetectedNote> detect(Float32List x, Set<int> expected, {OwnSoundModel? own}) {
  final d = NoteDetector(own: own)..setExpected(expected);
  addTearDown(d.dispose);
  final out = <DetectedNote>[];
  for (var i = 0; i < x.length; i += 960) {
    out.addAll(d.process(Float32List.sublistView(x, i, i + 960 > x.length ? x.length : i + 960)));
  }
  return out;
}

Float32List played(List<(int, double)> notes, {int seed = 0}) =>
    mix(1.2, [for (final (p, a) in notes) (pianoTone(p, 0.9, amplitude: a, seed: seed), onset)]);

Map<int?, InputCertainty> byPitch(List<DetectedNote> notes) => {for (final n in notes) n.pitch: n.certainty};

void main() {
  test('an expected note is verified, stamped within 3 ms of its onset', () {
    final notes = detect(played([(60, 0.3)]), {60});
    expect(notes, hasLength(1));
    expect(notes.single.pitch, 60);
    expect(notes.single.certainty, InputCertainty.certain);
    expect((notes.single.sample - onset).abs(), lessThan(sr * 0.003));
    expect(notes.single.on, isTrue);
  });

  test('every expected tone of a chord is verified', () {
    final notes = detect(played([(53, 0.3), (57, 0.3), (60, 0.3)]), {53, 57, 60});
    expect(byPitch(notes), {53: InputCertainty.certain, 57: InputCertainty.certain, 60: InputCertainty.certain});
  });

  test('an octave below the expected note is caught by its in-between partials', () {
    final notes = detect(played([(48, 0.3)]), {60});
    expect(byPitch(notes), {48: InputCertainty.guessed});
  });

  test('a twelfth below the expected note is caught too', () {
    final notes = detect(played([(48, 0.3)]), {67});
    expect(byPitch(notes), {48: InputCertainty.guessed});
  });

  test('an octave above the expected note lacks its odd partials', () {
    final notes = detect(played([(72, 0.3)]), {60});
    expect(byPitch(notes), {72: InputCertainty.guessed});
  });

  test('both notes of an expected octave are verified', () {
    final notes = detect(played([(48, 0.3), (60, 0.2)]), {48, 60});
    expect(byPitch(notes), {48: InputCertainty.certain, 60: InputCertainty.certain});
  });

  test('a wrong note gives a guess of what was played', () {
    expect(byPitch(detect(played([(62, 0.3)]), {60})), {62: InputCertainty.guessed});
    expect(byPitch(detect(played([(33, 0.3)]), {34})), {33: InputCertainty.guessed});
  });

  test('a noise strike is an unpitched onset', () {
    final notes = detect(mix(1.0, [(noiseBurst(0.4), onset)]), {60});
    expect(notes, hasLength(1));
    expect(notes.single.pitch, isNull);
  });

  group('own sound', () {
    OwnSoundModel ownAt(int pitch, int velocity, {double? level}) {
      final own = OwnSoundModel()..noteOn(onset, pitch, velocity);
      if (level != null) own.levelByBand = {pitch ~/ 12: level};
      return own;
    }

    // Comb rise of the app's C4 alone at amplitude 0.3, i.e. its calibrated level at velocity 100.
    double calibrate() {
      final s = SalienceDetector();
      addTearDown(s.dispose);
      final x = mix(1.2, [(pianoTone(60, 0.9, amplitude: 0.3, seed: 100), onset)]);
      final before = onset ~/ s.hop - 1;
      final after = s.frameEndingAfter(onset + (0.6 * s.window).round());
      s.push(Float32List.sublistView(x, 0, (after + 1) * s.hop));
      return s.rise(after: after, before: before).riseOf(60);
    }

    test('the user playing the same pitch louder than the app still counts', () {
      final level = calibrate();
      final x = mix(1.2, [
        (pianoTone(60, 0.9, amplitude: 0.1, seed: 100), onset),
        (pianoTone(60, 0.9, amplitude: 0.3, seed: 7), onset),
      ]);
      expect(byPitch(detect(x, {60}, own: ownAt(60, 33, level: level))), {60: InputCertainty.certain});
    });

    test('the app louder than the user on the same pitch is too close to call', () {
      final level = calibrate();
      final x = mix(1.2, [
        (pianoTone(60, 0.9, amplitude: 0.3, seed: 100), onset),
        (pianoTone(60, 0.9, amplitude: 0.05, seed: 7), onset),
      ]);
      expect(byPitch(detect(x, {60}, own: ownAt(60, 100, level: level))), {60: InputCertainty.ambiguous});
    });

    test('the app alone on an expected pitch is ambiguous, never a verdict', () {
      final x = mix(1.2, [(pianoTone(60, 0.9, amplitude: 0.3, seed: 100), onset)]);
      expect(byPitch(detect(x, {60}, own: ownAt(60, 100))), {60: InputCertainty.ambiguous});
    });

    test('the app alone with nothing expected produces nothing', () {
      final x = mix(1.2, [(pianoTone(60, 0.9, amplitude: 0.3, seed: 100), onset)]);
      expect(detect(x, {}, own: ownAt(60, 100)), isEmpty);
    });

    test('a user note over the app playing the octave below is verified', () {
      final x = mix(1.2, [
        (pianoTone(48, 0.9, amplitude: 0.3, seed: 100), onset),
        (pianoTone(60, 0.9, amplitude: 0.3, seed: 7), onset),
      ]);
      expect(byPitch(detect(x, {60}, own: ownAt(48, 100))), {60: InputCertainty.certain});
    });
  });

  test('instrument range limits the analysed pitches', () {
    final d = NoteDetector(range: const PitchRange(48, 72));
    addTearDown(d.dispose);
    expect(d.range.low, 48);
  });

  group('AI detection', () {
    test('forResponse(fast, ai) turns the network on where a chord is expected', () {
      final t = NoteDetectorTuning.forResponse(MicResponse.fast, detection: MicDetection.ai);
      expect(t.mpe, isTrue);
      expect(t.mpePolyphony, 2);
      expect(NoteDetectorTuning.forResponse(MicResponse.fast).mpe, isFalse);
    });

    test('the AI deadline sets the network deadline on the 20 ms grid within 20..140 ms', () {
      Duration at(int ms) =>
          NoteDetectorTuning.forResponse(MicResponse.fast, detection: MicDetection.ai, aiDeadlineMs: ms).mpeDeadline;
      expect(at(60), const Duration(milliseconds: 60));
      expect(at(70), anyOf(const Duration(milliseconds: 60), const Duration(milliseconds: 80)));
      expect(at(10), const Duration(milliseconds: 20));
      expect(at(200), const Duration(milliseconds: 140));
      expect(MicDetection.aiDeadlines, [20, 40, 60, 80, 100, 120, 140]);
    });

    test('the comb under AI takes the deadline as its budget, never under the fast budget', () {
      Duration budget(MicResponse r, int ms) =>
          NoteDetectorTuning.forResponse(r, detection: MicDetection.ai, aiDeadlineMs: ms).maxLatency;
      expect(budget(MicResponse.slow, 40), MicResponse.fast.maxLatency);
      expect(budget(MicResponse.fast, 140), const Duration(milliseconds: 140));
      expect(NoteDetectorTuning.forResponse(MicResponse.slow).maxLatency, MicResponse.slow.maxLatency);
    });
  });
}
