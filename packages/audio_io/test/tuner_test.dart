import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score_model/score_model.dart';

import 'support/maps.dart';
import 'support/signals.dart';

/// Feeds [x] in 10 ms blocks like the mic does; returns every reading after a block.
List<TunerReading?> listen(Tuner t, Float32List x) => [
  for (var i = 0; i < x.length; i += 480) t.process(Float32List.sublistView(x, i, math.min(i + 480, x.length))),
];

Tuner tuner({
  double stretch = 0,
  double reference = 440,
  PitchRange range = const PitchRange(21, 108),
  bool followStrikes = true,
}) {
  final t = Tuner(range: range, stretchCentsPerOctave: stretch, referenceHz: reference, followStrikes: followStrikes);
  addTearDown(t.dispose);
  return t;
}

double centsBetween(double hz, double ref) => 1200 * math.log(hz / ref) / math.ln2;

/// The synth's steel string plucked half a second in, with a quiet room behind it.
Float32List pluck(int pitch, double seconds) {
  final e = AudioEngine.offline(sampleRate: 48000);
  e.synth.setVoice(SynthVoice.guitarSteel);
  e.synth.setReverb(0);
  e.synth.frames.scheduleNoteOn(pitch, 100, 24000);
  final out = Float32List((seconds * 48000).round());
  for (var at = 0; at < out.length; at += 256) {
    final n = math.min(256, out.length - at);
    final stereo = e.render(n);
    for (var i = 0; i < n; i++) {
      out[at + i] = stereo[2 * i];
    }
  }
  e.dispose();
  return mix(seconds, [(out, 0)]);
}

void main() {
  test('440 Hz reads A4 in tune', () {
    final r = listen(tuner(), sine(440, 1)).last!;
    expect(r.pitch, 69);
    expect(r.cents, closeTo(0, 0.5));
    expect(r.hz, closeTo(440, 0.2));
    expect(r.confidence, greaterThan(0.85));
  });

  test('a sharp harmonic tone reads positive cents', () {
    final r = listen(tuner(), sawtooth(446, 1)).last!;
    expect(r.pitch, 69);
    expect(r.cents, closeTo(centsBetween(446, 440), 0.5));
  });

  test('a flat tone reads negative cents', () {
    final r = listen(tuner(), sine(435, 1)).last!;
    expect(r.pitch, 69);
    expect(r.cents, closeTo(centsBetween(435, 440), 0.5));
  });

  test('a stiff string reads its fundamental, not its sharp upper partials', () {
    for (final p in [45, 57, 69, 81]) {
      final r = listen(tuner(), mix(1, [(pianoTone(p, 1), 0)])).last!;
      expect(r.pitch, p);
      expect(r.cents.abs(), lessThan(1), reason: 'pitch $p read $r');
    }
  });

  test('a plucked string is followed as it fades, well under the level a note needs to start', () {
    final heard = listen(tuner(range: const PitchRange(40, 88)), pluck(59, 6));
    // 10 ms blocks: one second after the pluck to five seconds after it.
    for (final r in heard.sublist(150, 550)) {
      expect(r?.pitch, 59);
      expect(r!.cents.abs(), lessThan(3));
    }
  });

  test('a real guitar string is held through the tracker slipping to its octave', () {
    final wav = readWavMono('test/fixtures/guitar_fsharp2.wav');
    final t = Tuner(sampleRate: wav.sampleRate, range: const PitchRange(40, 88));
    addTearDown(t.dispose);
    final block = wav.sampleRate ~/ 100;
    final heard = [
      for (var i = 0; i + block <= wav.samples.length; i += block)
        t.process(Float32List.sublistView(wav.samples, i, i + block)),
    ];
    // Plucked 0.45 s in; this guitar sits a third of a semitone flat.
    for (final r in heard.sublist(80, 500)) {
      expect(r?.pitch, 42);
    }
  });

  test('silence and noise give no reading', () {
    expect(listen(tuner(), Float32List(48000)).whereType<TunerReading>(), isEmpty);
    expect(listen(tuner(), mix(1, const [])).whereType<TunerReading>(), isEmpty);
    final rng = math.Random(5);
    final noise = Float32List.fromList([for (var i = 0; i < 48000; i++) 0.3 * (rng.nextDouble() * 2 - 1)]);
    expect(listen(tuner(), noise).whereType<TunerReading>(), isEmpty);
  });

  test('stretch moves the targets away from A4', () {
    final t = tuner(stretch: 12);
    final a5 = listen(t, sine(880, 1)).last!;
    expect(a5.pitch, 81);
    expect(a5.cents, closeTo(-12, 0.5));
    t.reset();
    final a4 = listen(t, sine(440, 1)).last!;
    expect(a4.pitch, 69);
    expect(a4.cents, closeTo(0, 0.5));
  });

  test('the A4 reference sets the targets', () {
    final r = listen(tuner(reference: 442), sine(440, 1)).last!;
    expect(r.pitch, 69);
    expect(r.cents, closeTo(centsBetween(440, 442), 0.5));
  });

  test('follows a new note quickly and clears when the sound stops', () {
    for (final strikes in [true, false]) {
      final x = mix(1.2, [(sine(440, 0.5), 0), (sine(493.88, 0.4), 24000)]);
      final readings = listen(tuner(range: const PitchRange(60, 96), followStrikes: strikes), x);
      final why = strikes ? 'following strikes' : 'tracker alone';
      expect(readings[45]?.pitch, 69, reason: 'A4 at 450 ms, $why');
      expect(readings[45 + 15]?.pitch, 71, reason: 'B4 150 ms after it starts, $why');
      expect(readings[85]?.pitch, 71, reason: 'B4 at 850 ms, $why');
      expect(readings.last, isNull, reason: 'cleared 300 ms after the end, $why');
    }
  });

  test('a struck note that stops hands back to the note still ringing', () {
    for (final next in [74, 67, 62, 72]) {
      final x = mix(3, [(pianoTone(60, 3), 0), (pianoTone(next, 0.6, seed: 3, amplitude: 0.15), 48000)]);
      final readings = listen(tuner(), x);
      final why = 'C4 ringing, $next from 1.0 to 1.6 s';
      expect(readings[140]?.pitch, next, reason: why);
      expect([for (var i = 200; i <= 260; i += 10) readings[i]?.pitch], everyElement(60), reason: why);
    }
  });

  test('a new strike reads the new note while the last one still rings', () {
    for (final amp in [0.3, 0.15, 0.08]) {
      for (final next in [62, 74, 72, 67]) {
        final x = mix(3, [(pianoTone(60, 3), 0), (pianoTone(next, 1.5, seed: 3, amplitude: amp), 48000)]);
        final readings = listen(tuner(), x);
        final why = 'C4 ringing, then $next at $amp';
        expect(readings[90]?.pitch, 60, reason: why);
        expect([for (var i = 130; i <= 240; i += 10) readings[i]?.pitch], everyElement(next), reason: why);
        // An octave shares its partials with the note under it, so only the others read clean.
        if (next != 72) expect(readings[240]!.cents.abs(), lessThan(2), reason: why);
      }
    }
  });

  group('partials of a held note', () {
    test('a held piano note gives its inharmonicity and a precise pitch', () {
      final r = listen(tuner(), pianoTone(57, 1.5)).last!;
      expect(r.pitch, 57);
      expect(r.fit, isNotNull);
      expect((r.b! - inharmonicity(57)).abs() / inharmonicity(57), lessThan(0.02), reason: '${r.fit}');
      expect(centsBetween(r.hz, pitchHz(57)).abs(), lessThan(0.1));
      expect(r.fit!.partials.length, greaterThan(10));
    });

    test('the reading sharpens the longer the note rings', () {
      final readings = listen(tuner(), pianoTone(45, 1.6));
      final early = readings[40]!.fit!, late = readings.last!.fit!;
      expect(late.seconds, greaterThan(early.seconds * 2));
      expect(late.sigmaCents, lessThan(early.sigmaCents));
    });

    test('targets come from the tuning curve when one is given', () {
      final t = Tuner(target: (p) => p == 69 ? 441.0 : pitchHz(p));
      final r = listen(t, pianoTone(69, 1)).last!;
      expect(r.targetHz, 441.0);
      expect(r.cents, closeTo(centsBetween(440, 441), 0.1));
    });

    test('a new strike starts a new fit', () {
      final x = mix(2.0, [(pianoTone(60, 1.0), 0), (pianoTone(60, 1.0, seed: 2), 48000)]);
      final readings = listen(tuner(), x);
      expect(readings[95]!.fit!.seconds, greaterThan(0.45));
      expect(readings[105]!.fit, isNull);
      expect(readings[125]!.fit!.seconds, lessThan(0.2));
    });

    test('the reading follows a pin turned steadily, a fraction of a second behind', () {
      double centsAt(double t) => t < 0.3 ? -20 : (t > 1.3 ? 20 : -20 + 40 * (t - 0.3));
      final x = Float32List(72000);
      var phase = 0.0;
      for (var i = 0; i < x.length; i++) {
        phase += 2 * math.pi * 440 * math.pow(2, centsAt(i / sr) / 1200) / sr;
        x[i] = 0.2 * (math.sin(phase) + 0.5 * math.sin(2 * phase) + 0.3 * math.sin(3 * phase));
      }
      final readings = listen(tuner(), x);
      for (final t in [0.6, 0.8, 1.0, 1.2]) {
        final c = readings[(t * 100).round()]!.cents;
        expect(c, inInclusiveRange(centsAt(t - 0.25), centsAt(t) + 0.5), reason: 'at $t s');
      }
    });

    test('turning the pin restarts the window, so the reading follows the new pitch', () {
      final x = Float32List(96000);
      var phase = 0.0;
      for (var i = 0; i < x.length; i++) {
        final hz = i < 48000 ? 440.0 : 440.0 * math.pow(2, 10 / 1200);
        phase += 2 * math.pi * hz / sr;
        x[i] = 0.2 * (math.sin(phase) + 0.5 * math.sin(2 * phase) + 0.3 * math.sin(3 * phase));
      }
      final readings = listen(tuner(), x);
      expect(readings[95]!.cents, closeTo(0, 0.2));
      expect(readings[175]!.cents, closeTo(10, 0.5), reason: 'not an average of old and new');
    });
  });
}
