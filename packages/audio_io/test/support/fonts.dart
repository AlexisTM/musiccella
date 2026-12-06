import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';

/// A one-sample SoundFont: a looped square wave at full level from its first
/// sample, so a note's first output frame is never zero. Root key 60 at 48 kHz
/// plays the sample unresampled.
Uint8List squareFont({double releaseSeconds = 0.05}) {
  const period = 96;
  final pcm = Int16List(period * 50);
  for (var i = 0; i < pcm.length; i++) {
    pcm[i] = (i % period) < period ~/ 2 ? 16000 : -16000;
  }
  return Sf2Writer.write(
    name: 'square',
    samples: [
      Sf2Sample.pcm(name: 'square', pcm: pcm, sampleRate: 48000, rootKey: 60, loopStart: 0, loopEnd: pcm.length),
    ],
    zones: [Sf2Zone(sample: 0, loop: true, releaseSeconds: releaseSeconds)],
  );
}
