import 'dart:io';
import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/maps.dart';
import 'support/mic_bench.dart';

/// Mic detection on the bundled upright (real piano samples) in the cases
/// players hit: chords, fast repeats, notes over a ringing sound.
void main() {
  Future<Float32List> render(List<LabelNote> notes, double seconds, {int velocity = 90, bool clicks = false}) async {
    final engine = AudioEngine.offline();
    addTearDown(engine.dispose);
    await engine.synth.loadSoundFontFile('../../app/assets/sounds/piano.sf3');
    final rate = engine.sampleRate;
    for (final n in notes) {
      engine.synth.frames
        ..scheduleNoteOn(n.pitch, velocity, (n.onset * rate).round())
        ..scheduleNoteOff(n.pitch, (n.offset * rate).round());
    }
    if (clicks) {
      for (var t = 0.5; t < seconds; t += 0.5) {
        engine.synth.clickAtFrame((t * rate).round());
      }
    }
    final stereo = engine.render((seconds * rate).round());
    return Float32List.fromList([
      for (var i = 0; i < stereo.length ~/ 2; i++) 0.5 * (stereo[2 * i] + stereo[2 * i + 1]),
    ]);
  }

  Future<BenchCounts> run(
    List<LabelNote> notes, {
    int velocity = 90,
    List<LabelNote>? app,
    bool subtract = true,
  }) async {
    const rate = 48000;
    final end = [...notes, ...?app].map((n) => n.offset).reduce((a, b) => a > b ? a : b) + 1.0;
    final mono = await render(notes, end, velocity: velocity);
    Float32List? reference;
    if (app != null) {
      final played = await render(app, end, velocity: 80, clicks: true);
      final heard = phoneSpeaker(played, rate);
      for (var i = 0; i < mono.length; i++) {
        mono[i] += heard[i];
      }
      if (subtract) reference = played;
    }
    final c = benchAudio(mono, rate, notes, reference: reference, log: (m) => stdout.writeln('    $m'));
    stdout.writeln(
      '  recall ${(100 * c.recall).toStringAsFixed(0)}% extras ${c.extras} noOnset ${c.noOnset}'
      ' noVerify ${c.notVerified} wrongs ${c.wrongs} unjudged ${c.unjudged} falseAccept ${c.decoysAccepted}/${c.decoys}',
    );
    return c;
  }

  List<LabelNote> chords(List<List<int>> list, {double every = 1.0, double hold = 0.8}) => [
    for (var i = 0; i < list.length; i++)
      for (final p in list[i]) LabelNote(0.5 + i * every, 0.5 + i * every + hold, p),
  ];

  test('chords', () async {
    final c = await run(
      chords([
        [60, 64, 67],
        [48, 55, 64],
        [57, 60, 64, 69],
        [60, 72],
        [43, 59, 62, 67],
        [53, 57, 60, 65],
        [62, 66, 69, 74],
        [36, 48, 55, 64, 67],
      ]),
    );
    expect(c.notes, greaterThan(0));
  });

  test('repeated notes', () async {
    final notes = <LabelNote>[];
    var t = 0.5;
    for (final gap in [0.25, 0.18, 0.14]) {
      for (final p in [60, 67, 52]) {
        for (var k = 0; k < 4; k++) {
          notes.add(LabelNote(t, t + gap * 0.8, p));
          t += gap;
        }
        t += 0.3;
      }
    }
    await run(notes);
  });

  test('melody over a held chord', () async {
    final notes = <LabelNote>[
      const LabelNote(0.5, 4.5, 48),
      const LabelNote(0.5, 4.5, 55),
      const LabelNote(0.5, 4.5, 64),
      for (final (i, p) in [72, 71, 67, 64, 72, 76, 79, 67, 60, 55].indexed)
        LabelNote(1.0 + i * 0.3, 1.0 + i * 0.3 + 0.28, p),
    ];
    await run(notes);
  });

  // A bar of left-hand accompaniment from the app under a right-hand melody.
  final accompaniment = <LabelNote>[
    for (var bar = 0; bar < 4; bar++)
      for (final (i, p) in [
        [48, 55, 52, 55],
        [45, 52, 48, 52],
        [41, 48, 45, 48],
        [43, 50, 47, 50],
      ][bar].indexed)
        LabelNote(0.5 + bar * 1.2 + i * 0.3, 0.5 + bar * 1.2 + i * 0.3 + 0.5, p),
  ];
  final melody = <LabelNote>[
    for (final (i, p) in [72, 74, 76, 79, 76, 72, 69, 72, 77, 76, 74, 72, 71, 74, 79, 77].indexed)
      LabelNote(0.5 + i * 0.3, 0.5 + i * 0.3 + 0.28, p),
  ];

  test('app accompaniment through the speaker, not subtracted', () async {
    final c = await run(melody, app: accompaniment, subtract: false);
    expect(c.notes, melody.length);
  });

  test('app accompaniment through the speaker, subtracted', () async {
    final c = await run(melody, app: accompaniment);
    expect(c.wrongs, 0);
    expect((c.hits + c.unjudged) / c.notes, greaterThanOrEqualTo(0.9));
  });

  test('app plays the expected notes too', () async {
    final c = await run(melody, app: [for (final n in melody) LabelNote(n.onset, n.offset, n.pitch - 12)]);
    expect(c.wrongs, 0);
  });

  test('legato scale', () async {
    final notes = <LabelNote>[
      for (final (i, p) in [60, 62, 64, 65, 67, 69, 71, 72, 71, 69, 67, 65, 64, 62, 60].indexed)
        LabelNote(0.5 + i * 0.15, 0.5 + i * 0.15 + 0.2, p),
    ];
    await run(notes);
  });
}
