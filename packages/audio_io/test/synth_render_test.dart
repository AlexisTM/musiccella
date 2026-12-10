import 'dart:io';
import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score_model/score_model.dart';

import 'support/fonts.dart';
import 'support/signals.dart';

/// Renders [frames] in blocks of [block] so events fall inside blocks.
Float32List renderBlocks(AudioEngine e, int frames, {int block = 256}) {
  final out = Float32List(frames * 2);
  for (var at = 0; at < frames; at += block) {
    final n = at + block > frames ? frames - at : block;
    out.setAll(at * 2, e.render(n));
  }
  return out;
}

int firstNonZero(Float32List stereo) {
  for (var i = 0; i < stereo.length ~/ 2; i++) {
    if (stereo[2 * i] != 0 || stereo[2 * i + 1] != 0) return i;
  }
  return -1;
}

void main() {
  late AudioEngine e;
  setUp(() => e = AudioEngine.offline());
  tearDown(() => e.dispose());

  test('a note scheduled at frame N starts exactly at N', () async {
    await e.synth.loadSoundFontBytes(squareFont());
    e.synth.frames.scheduleNoteOn(60, 127, 1000);
    final out = renderBlocks(e, 3000);
    expect(firstNonZero(out), 1000);
  });

  test('a click scheduled at frame N starts exactly at N', () {
    e.synth.clickAtFrame(777, accent: true);
    final out = renderBlocks(e, 2000, block: 100);
    expect(firstNonZero(out), 777);
  });

  test('the click volume scales the metronome and 0 silences it', () {
    double peak(double volume) {
      final x = AudioEngine.offline();
      addTearDown(x.dispose);
      x.synth.setClickVolume(volume);
      x.synth.clickAtFrame(100);
      return renderBlocks(x, 2000).fold<double>(0, (m, v) => v.abs() > m ? v.abs() : m);
    }

    final full = peak(1);
    expect(full, greaterThan(0.1));
    expect(peak(0.5), closeTo(full / 2, full * 0.02));
    expect(peak(0), 0);
  });

  test('events posted out of order still land on their frames', () async {
    await e.synth.loadSoundFontBytes(squareFont(releaseSeconds: 0.001));
    e.synth.frames.scheduleNoteOff(60, 2000);
    e.synth.frames.scheduleNoteOn(60, 127, 1500);
    final out = renderBlocks(e, 6000);
    expect(firstNonZero(out), 1500);
    expect(rms(out, 1600, 1900, stride: 2), greaterThan(0.1));
    expect(rms(out, 3000, 6000, stride: 2), lessThan(1e-3));
  });

  test('the damper pedal defers releases until it lifts', () async {
    await e.synth.loadSoundFontBytes(squareFont());
    final s = e.synth.frames;
    s.scheduleNoteOn(60, 127, 0);
    s.scheduleCc(64, 127, 100);
    s.scheduleNoteOff(60, 4800);
    s.scheduleCc(64, 0, 24000);
    final out = renderBlocks(e, 36000);
    expect(rms(out, 10000, 23000, stride: 2), greaterThan(0.1), reason: 'held by the pedal');
    expect(rms(out, 30000, 36000, stride: 2), lessThan(1e-3), reason: 'released when the pedal lifts');
  });

  test('without the pedal the release follows the note off', () async {
    await e.synth.loadSoundFontBytes(squareFont());
    e.synth.frames
      ..scheduleNoteOn(60, 127, 0)
      ..scheduleNoteOff(60, 4800);
    final out = renderBlocks(e, 16000);
    expect(rms(out, 1000, 4000, stride: 2), greaterThan(0.1));
    expect(rms(out, 10000, 16000, stride: 2), lessThan(1e-3));
  });

  test('all notes off cancels what is scheduled and silences what sounds', () async {
    await e.synth.loadSoundFontBytes(squareFont());
    e.synth.frames
      ..scheduleNoteOn(60, 127, 0)
      ..scheduleNoteOn(64, 127, 9000);
    e.synth.clickAtFrame(9500);
    renderBlocks(e, 2000);
    e.synth.allNotesOff();
    final out = renderBlocks(e, 14000);
    expect(rms(out, 1000, 14000, stride: 2), lessThan(1e-3));
  });

  test('cancelling after a frame drops what is queued past it and keeps what sounds', () async {
    await e.synth.loadSoundFontBytes(squareFont());
    e.synth.frames
      ..scheduleNoteOn(60, 127, 0)
      ..scheduleNoteOff(60, 4800);
    e.synth.clickAtFrame(15000);
    final out = Float32List(20000 * 2)..setAll(0, renderBlocks(e, 1024));
    e.synth.cancelAfterFrame(2000);
    e.synth.frames.scheduleNoteOff(60, 6000);
    out.setAll(1024 * 2, renderBlocks(e, 20000 - 1024));
    expect(rms(out, 1000, 4000, stride: 2), greaterThan(0.1));
    expect(rms(out, 5000, 5900, stride: 2), greaterThan(0.1), reason: 'the cancelled note off did not land');
    expect(rms(out, 12000, 20000, stride: 2), lessThan(1e-3), reason: 'the later note off and no click');
  });

  test('Timestamps map to frames on the offline clock', () async {
    await e.synth.loadSoundFontBytes(squareFont());
    renderBlocks(e, 4800);
    expect(e.clock.now(), const Timestamp(100000));
    e.synth.scheduleNoteOn(60, 127, const Timestamp(150000));
    final out = renderBlocks(e, 4800);
    expect(firstNonZero(out), 2400);
  });

  test('an SF3 with Vorbis samples plays at the right pitch', () async {
    final ogg = File('test/fixtures/sine440.ogg').readAsBytesSync();
    final sf3 = Sf2Writer.write(
      name: 'sine',
      samples: [Sf2Sample.vorbis(name: 'sine', ogg: ogg, sampleRate: 44100, rootKey: 69)],
      zones: [const Sf2Zone(sample: 0)],
    );
    expect(Sf2Reader.read(sf3).compressed, isTrue);
    final presets = await e.synth.loadSoundFontBytes(sf3);
    expect(presets, hasLength(1));
    e.synth.frames.scheduleNoteOn(57, 120, 0);
    final out = renderBlocks(e, 12000);
    final mono = Float32List.fromList([for (var i = 0; i < 12000; i++) out[2 * i]]);
    final t = PitchTracker(minHz: 60, maxHz: 1000);
    addTearDown(t.dispose);
    final est = t.estimate(Float32List.sublistView(mono, 2000, 2000 + t.frameLength))!;
    expect(est.hz, closeTo(220, 2));
  });

  test('the bundled piano SoundFont loads and plays middle C', () async {
    final presets = await e.synth.loadSoundFontFile('../../app/assets/sounds/piano.sf3');
    expect(presets, isNotEmpty);
    expect(presets.first.bank, 0);
    e.synth.selectPreset(bank: presets.first.bank, program: presets.first.program);
    e.synth.frames.scheduleNoteOn(60, 100, 0);
    final out = renderBlocks(e, 24000);
    final mono = Float32List.fromList([for (var i = 0; i < 24000; i++) out[2 * i]]);
    final t = PitchTracker(minHz: 60, maxHz: 1000);
    addTearDown(t.dispose);
    final est = t.estimate(Float32List.sublistView(mono, 4800, 4800 + t.frameLength))!;
    expect(est.midi().round(), 60);
  });

  test('a missing or invalid SoundFont is a typed error', () async {
    expect(() => e.synth.loadSoundFontFile('/nonexistent.sf2'), throwsA(isA<SoundFontLoadException>()));
    expect(() => e.synth.loadSoundFontBytes(Uint8List(64)), throwsA(isA<SoundFontLoadException>()));
  });
}
