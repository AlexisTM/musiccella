import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score_model/score_model.dart';

/// The bundled SoundFont is a recording of a real upright, so rendering it
/// gives real piano spectra (stretch, inharmonicity, uneven partials) without
/// a microphone.
void main() {
  const notes = [48, 52, 56, 60, 64, 68, 72, 76, 80, 84];
  const spacing = 48000;
  late Float32List audio;

  setUpAll(() async {
    final e = AudioEngine.offline();
    await e.synth.loadSoundFontFile('../../app/assets/sounds/piano.sf2');
    for (var i = 0; i < notes.length; i++) {
      e.synth.frames
        ..scheduleNoteOn(notes[i], 90, spacing ~/ 2 + i * spacing)
        ..scheduleNoteOff(notes[i], spacing ~/ 2 + i * spacing + 30000);
    }
    final stereo = e.render(spacing ~/ 2 + notes.length * spacing);
    audio = Float32List.fromList([for (var i = 0; i < stereo.length ~/ 2; i++) stereo[2 * i]]);
    await e.dispose();
  });

  List<DetectedNote> run(int index, Set<int> expected) {
    final d = NoteDetector()..setExpected(expected);
    addTearDown(d.dispose);
    final from = index * spacing;
    final x = Float32List.sublistView(audio, from, from + spacing);
    final out = <DetectedNote>[];
    for (var i = 0; i < x.length; i += 1024) {
      out.addAll(d.process(Float32List.sublistView(x, i, i + 1024 > x.length ? x.length : i + 1024)));
    }
    return out;
  }

  test('each played note is verified when expected', () {
    for (var i = 0; i < notes.length; i++) {
      final found = run(i, {notes[i]});
      expect(found.map((n) => (n.pitch, n.certainty)), [
        (notes[i], InputCertainty.certain),
      ], reason: 'note ${notes[i]}');
    }
  });

  test('octave and semitone neighbours of the played note are not verified', () {
    for (var i = 0; i < notes.length; i++) {
      for (final wrong in [notes[i] - 12, notes[i] + 12, notes[i] - 1, notes[i] + 1]) {
        final found = run(i, {wrong});
        expect(
          found.where((n) => n.certainty == InputCertainty.certain),
          isEmpty,
          reason: 'played ${notes[i]}, expected $wrong',
        );
      }
    }
  });

  test('with nothing expected the guess is the played note', () {
    for (var i = 0; i < notes.length; i++) {
      final found = run(i, {});
      expect(found.map((n) => (n.pitch, n.certainty)), [
        (notes[i], InputCertainty.guessed),
      ], reason: 'note ${notes[i]}');
    }
  });
}
