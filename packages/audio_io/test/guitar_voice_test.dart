import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';

const _rate = 48000;

Float32List _render(AudioEngine e, int frames) {
  final out = Float32List(frames * 2);
  for (var at = 0; at < frames; at += 256) {
    final n = math.min(256, frames - at);
    out.setAll(at * 2, e.render(n));
  }
  return out;
}

Float64List _left(Float32List stereo) => Float64List.fromList([for (var i = 0; i < stereo.length; i += 2) stereo[i]]);

double _rms(Float64List x, int from, int len) {
  var s = 0.0;
  for (var i = from; i < from + len; i++) {
    s += x[i] * x[i];
  }
  return math.sqrt(s / len);
}

double _maxStep(Float64List x, int from, int to) {
  var m = 0.0;
  for (var i = math.max(1, from); i < to; i++) {
    m = math.max(m, (x[i] - x[i - 1]).abs());
  }
  return m;
}

double _cents(Float64List x, int midi) {
  final f0 = 440 * math.pow(2, (midi - 69) / 12);
  final lag0 = _rate / f0;
  const start = _rate ~/ 2, len = 8192;
  double corr(int lag) {
    var s = 0.0, a2 = 0.0, b2 = 0.0;
    for (var i = start; i < start + len; i++) {
      s += x[i] * x[i + lag];
      a2 += x[i] * x[i];
      b2 += x[i + lag] * x[i + lag];
    }
    return s / math.sqrt(a2 * b2);
  }

  var best = lag0.round();
  var bestR = -2.0;
  for (var lag = (lag0 * 0.97).floor(); lag <= (lag0 * 1.03).ceil(); lag++) {
    final r = corr(lag);
    if (r > bestR) {
      bestR = r;
      best = lag;
    }
  }
  final a = corr(best - 1), b = corr(best), c = corr(best + 1);
  final period = best + 0.5 * (a - c) / (a - 2 * b + c);
  return 1200 * math.log(_rate / period / f0) / math.ln2;
}

AudioEngine _guitar() {
  final e = AudioEngine.offline(sampleRate: _rate);
  addTearDown(e.dispose);
  e.synth.setVoice(SynthVoice.guitarSteel);
  e.synth.setReverb(0);
  return e;
}

void main() {
  test('the guitar voice sounds without a SoundFont, the SoundFont voice does not', () {
    final g = _guitar();
    g.synth.frames.scheduleNoteOn(64, 100, 0);
    expect(_rms(_left(_render(g, 4800)), 0, 4800), greaterThan(0.005));

    final s = AudioEngine.offline(sampleRate: _rate);
    addTearDown(s.dispose);
    s.synth.frames.scheduleNoteOn(64, 100, 0);
    expect(_rms(_left(_render(s, 4800)), 0, 4800), 0);
  });

  test('channel 9 stays on the SoundFont', () {
    final g = _guitar();
    g.synth.frames.scheduleNoteOn(38, 100, 0, channel: 9);
    expect(_rms(_left(_render(g, 4800)), 0, 4800), 0);
  });

  test('pitch is within 3 cents from E2 to E6', () {
    for (final p in [40, 45, 52, 59, 64, 76, 88]) {
      final e = _guitar();
      e.synth.frames.scheduleNoteOn(p, 100, 0);
      final x = _left(_render(e, _rate));
      expect(x.every((v) => v.isFinite), isTrue);
      expect(_cents(x, p).abs(), lessThan(3), reason: 'pitch $p');
    }
  });

  test('the bass rings longer than the treble', () {
    double fortyDb(int pitch) {
      final e = _guitar();
      e.synth.frames.scheduleNoteOn(pitch, 100, 0);
      final x = _left(_render(e, _rate * 6));
      final start = _rms(x, 2400, 2400);
      for (var at = 4800; at + 2400 < x.length; at += 2400) {
        if (_rms(x, at, 2400) < start * 0.01) return at / _rate;
      }
      return 6;
    }

    final bass = fortyDb(40), treble = fortyDb(76);
    expect(bass, greaterThan(treble * 2));
    expect(treble, greaterThan(0.5));
  });

  test('note-off and a re-strike do not click', () {
    final e = _guitar();
    e.synth.frames
      ..scheduleNoteOn(57, 110, 0)
      ..scheduleNoteOn(57, 110, 24000)
      ..scheduleNoteOff(57, 48000);
    final x = _left(_render(e, 72000));
    final attack = _maxStep(x, 0, 960);
    expect(_maxStep(x, 24000, 24960), lessThan(attack * 1.3), reason: 're-strike');
    expect(_maxStep(x, 48000, 52800), lessThan(_maxStep(x, 43200, 48000) * 1.2), reason: 'note-off');
    expect(_rms(x, 52800, 2400), lessThan(_rms(x, 45600, 2400) * 0.05), reason: 'the finger damps it');
  });

  test('all notes off silences every string within a few ms', () {
    final e = _guitar();
    for (final p in [48, 52, 55, 60, 64]) {
      e.synth.frames.scheduleNoteOn(p, 100, 0);
    }
    final before = _left(_render(e, 9600));
    e.synth.allNotesOff();
    final after = _left(_render(e, 4800));
    expect(_rms(after, 960, 960), lessThan(_rms(before, 8640, 960) * 0.01));
  });

  test('the sustain pedal holds a released note', () {
    double tail(bool pedal) {
      final e = _guitar();
      if (pedal) e.synth.frames.scheduleCc(64, 127, 0);
      e.synth.frames
        ..scheduleNoteOn(60, 100, 0)
        ..scheduleNoteOff(60, 4800);
      return _rms(_left(_render(e, 24000)), 19200, 2400);
    }

    expect(tail(true), greaterThan(tail(false) * 20));
  });
}
