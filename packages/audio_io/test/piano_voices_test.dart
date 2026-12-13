import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';

const _rate = 48000;
const _pianos = [SynthVoice.pianoElectric, SynthVoice.pianoFelt, SynthVoice.pianoBright];

AudioEngine _engine(SynthVoice voice) {
  final e = AudioEngine.offline(sampleRate: _rate);
  addTearDown(e.dispose);
  e.synth.setVoice(voice);
  e.synth.setReverb(0);
  return e;
}

Float64List _left(AudioEngine e, int frames) {
  final out = Float64List(frames);
  for (var at = 0; at < frames; at += 256) {
    final n = math.min(256, frames - at);
    final block = e.render(n);
    for (var i = 0; i < n; i++) {
      out[at + i] = block[2 * i];
    }
  }
  return out;
}

double _rms(Float64List x, int from, int len) {
  var s = 0.0;
  for (var i = from; i < from + len; i++) {
    s += x[i] * x[i];
  }
  return math.sqrt(s / len);
}

double _peak(Float64List x) => x.fold(0.0, (m, s) => math.max(m, s.abs()));

/// Share of the signal in its sample-to-sample changes: higher means brighter.
double _brightness(Float64List x, int from, int len) {
  var d = 0.0;
  for (var i = from + 1; i < from + len; i++) {
    d += (x[i] - x[i - 1]) * (x[i] - x[i - 1]);
  }
  return math.sqrt(d / len) / _rms(x, from, len);
}

double _level(Float64List x, int from, int len, double hz) {
  final c = 2 * math.cos(2 * math.pi * hz / _rate);
  var s1 = 0.0, s2 = 0.0;
  for (var i = 0; i < len; i++) {
    final s = x[from + i] * (0.5 - 0.5 * math.cos(2 * math.pi * i / (len - 1))) + c * s1 - s2;
    s2 = s1;
    s1 = s;
  }
  return math.sqrt(math.max(0, s1 * s1 + s2 * s2 - c * s1 * s2));
}

/// Cents from [hz] to the strongest line within 30 cents of it.
double _centsFrom(Float64List x, double hz, {int from = 9600, int len = 32768}) {
  double at(double cents) => _level(x, from, len, hz * math.pow(2, cents / 1200));
  var best = 0.0, top = -1.0;
  for (var c = -30.0; c <= 30.0; c += 0.5) {
    final l = at(c);
    if (l > top) {
      top = l;
      best = c;
    }
  }
  final a = at(best - 0.5), c = at(best + 0.5);
  return best + 0.25 * (a - c) / (a - 2 * top + c);
}

double _hz(int midi) => 440 * math.pow(2, (midi - 69) / 12).toDouble();

void main() {
  test('the piano voices follow the others in the native order', () {
    expect(SynthVoice.values.where((v) => v.instrument == 'piano'), _pianos);
    expect(_pianos.map((v) => v.index), [6, 7, 8]);
  });

  test('each piano voice sounds middle C within 2 cents', () {
    for (final v in _pianos) {
      final e = _engine(v);
      e.synth.frames.scheduleNoteOn(60, 100, 0);
      final x = _left(e, 5 * _rate);
      expect(x.every((s) => s.isFinite), isTrue, reason: v.name);
      expect(_rms(x, 0, 9600), greaterThan(0.01), reason: v.name);
      // Four seconds, so the beating strings of the bright piano show as separate lines.
      expect(_centsFrom(x, _hz(60), len: 4 * _rate).abs(), lessThan(2), reason: v.name);
    }
  });

  test('every key from A0 to C8 sounds at its own pitch without clipping', () {
    for (final v in _pianos) {
      for (final p in [21, 28, 36, 48, 72, 84, 96, 108]) {
        final e = _engine(v);
        e.synth.frames.scheduleNoteOn(p, 127, 0);
        final x = _left(e, 24000);
        expect(x.every((s) => s.isFinite), isTrue, reason: '${v.name} $p');
        expect(_rms(x, 0, 9600), greaterThan(0.004), reason: '${v.name} $p');
        // The engine's ceiling is 0.7; one key alone stays well clear of it.
        expect(_peak(x), lessThan(0.5), reason: '${v.name} $p');
        expect(_centsFrom(x, _hz(p), from: 2400, len: 19200).abs(), lessThan(10), reason: '${v.name} $p');
      }
    }
  });

  test('a released key falls silent, and the pedal holds it until it lifts', () {
    for (final v in _pianos) {
      Float64List play({required bool pedal}) {
        final e = _engine(v);
        if (pedal) {
          e.synth.frames
            ..scheduleCc(64, 127, 0)
            ..scheduleCc(64, 0, 48000);
        }
        e.synth.frames
          ..scheduleNoteOn(60, 100, 0)
          ..scheduleNoteOff(60, 9600);
        return _left(e, 72000);
      }

      final dry = play(pedal: false), held = play(pedal: true);
      final sounding = _rms(dry, 4800, 2400);
      expect(_rms(dry, 33600, 2400), lessThan(sounding * 0.002), reason: '${v.name} released');
      expect(_rms(held, 33600, 2400), greaterThan(sounding * 0.1), reason: '${v.name} pedal down');
      expect(_rms(held, 69600, 2400), lessThan(sounding * 0.002), reason: '${v.name} pedal up');
    }
  });

  test('a release does not click', () {
    for (final v in _pianos) {
      final e = _engine(v);
      e.synth.frames
        ..scheduleNoteOn(60, 100, 0)
        ..scheduleNoteOff(60, 24000);
      final x = _left(e, 28800);
      double step(int from, int to) {
        var m = 0.0;
        for (var i = from + 1; i < to; i++) {
          m = math.max(m, (x[i] - x[i - 1]).abs());
        }
        return m;
      }

      expect(step(24000, 25920), lessThan(step(19200, 24000) * 1.2), reason: v.name);
    }
  });

  test('the felt piano is the darkest and the bright one the brightest', () {
    double tone(SynthVoice v) {
      final e = _engine(v);
      e.synth.frames.scheduleNoteOn(48, 100, 0);
      return _brightness(_left(e, 24000), 2400, 19200);
    }

    final felt = tone(SynthVoice.pianoFelt), bright = tone(SynthVoice.pianoBright);
    expect(felt, lessThan(bright * 0.6));
    expect(felt, lessThan(tone(SynthVoice.pianoElectric)));
  });

  test('a harder strike is louder and brighter', () {
    for (final v in _pianos) {
      Float64List strike(int velocity) {
        final e = _engine(v);
        e.synth.frames.scheduleNoteOn(55, velocity, 0);
        return _left(e, 14400);
      }

      final soft = strike(40), hard = strike(120);
      expect(_rms(hard, 0, 9600), greaterThan(_rms(soft, 0, 9600) * 2), reason: v.name);
      expect(_brightness(hard, 480, 9600), greaterThan(_brightness(soft, 480, 9600) * 1.25), reason: v.name);
    }
  });

  test('the upper partials of the acoustic pianos run sharp and die first', () {
    for (final v in [SynthVoice.pianoFelt, SynthVoice.pianoBright]) {
      final e = _engine(v);
      e.synth.frames.scheduleNoteOn(48, 110, 0);
      final x = _left(e, 5 * _rate);
      final f0 = _hz(48);
      expect(_centsFrom(x, f0, len: 4 * _rate).abs(), lessThan(2), reason: '${v.name} fundamental');
      final sharp = _centsFrom(x, 10 * f0, from: 2400);
      expect(sharp, inInclusiveRange(8, 22), reason: '${v.name} tenth partial');
      // The loudest moment in a second, so a beat between strings is not read as a decay.
      double loudest(int from, double hz) =>
          [for (var at = from; at < from + _rate; at += 6000) _level(x, at, 8192, hz)].reduce(math.max);
      double tenth(int from) => loudest(from, 10 * f0 * math.pow(2, sharp / 1200)) / loudest(from, f0);
      expect(tenth(3 * _rate), lessThan(tenth(2400) * 0.6), reason: '${v.name} tenth partial fades faster');
    }
  });

  test('the strings of the bright piano beat against each other', () {
    double swing(SynthVoice v) {
      final e = _engine(v);
      e.synth.frames.scheduleNoteOn(69, 100, 0);
      final x = _left(e, 3 * _rate);
      // Level of the fundamental against a straight decay between its ends.
      final levels = [for (var at = 4800; at + 4800 <= x.length; at += 2400) math.log(_level(x, at, 4800, 440))];
      var worst = 0.0;
      for (var i = 0; i < levels.length; i++) {
        final line = levels.first + (levels.last - levels.first) * i / (levels.length - 1);
        worst = math.max(worst, (levels[i] - line).abs());
      }
      return worst;
    }

    expect(swing(SynthVoice.pianoBright), greaterThan(swing(SynthVoice.pianoElectric) + 0.3));
  });

  test('a full pedalled keyboard steals voices and stays in range', () {
    for (final v in _pianos) {
      final e = _engine(v);
      e.synth.frames.scheduleCc(64, 127, 0);
      for (var i = 0; i < 60; i++) {
        e.synth.frames.scheduleNoteOn(30 + i, 110, i * 600);
        e.synth.frames.scheduleNoteOff(30 + i, i * 600 + 300);
      }
      for (var i = 0; i < 20; i++) {
        e.synth.frames.scheduleNoteOn(60, 110, 36000 + i * 1200);
      }
      final x = _left(e, 72000);
      expect(x.every((s) => s.isFinite), isTrue, reason: v.name);
      expect(_peak(x), lessThanOrEqualTo(1.0), reason: v.name);
      expect(_rms(x, 60000, 4800), greaterThan(0.01), reason: v.name);
    }
  });

  test('all notes off silences the pianos within a few ms, pedal or not', () {
    for (final v in _pianos) {
      final e = _engine(v);
      e.synth.frames.scheduleCc(64, 127, 0);
      for (final p in [48, 60, 64, 67]) {
        e.synth.frames.scheduleNoteOn(p, 100, 0);
      }
      final before = _left(e, 9600);
      e.synth.allNotesOff();
      final after = _left(e, 4800);
      expect(_rms(after, 960, 960), lessThan(_rms(before, 8640, 960) * 0.01), reason: v.name);
      e.synth.frames
        ..scheduleNoteOn(60, 100, 14400)
        ..scheduleNoteOff(60, 16800);
      final again = _left(e, 24000);
      expect(_rms(again, 21600, 2400), lessThan(1e-4), reason: '${v.name}: the pedal is up again');
    }
  });
}
