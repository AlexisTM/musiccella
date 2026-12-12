import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';

const _rate = 48000;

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

/// Share of the signal in its sample-to-sample changes: higher means brighter.
double _brightness(Float64List x, int from, int len) {
  var d = 0.0;
  for (var i = from + 1; i < from + len; i++) {
    d += (x[i] - x[i - 1]) * (x[i] - x[i - 1]);
  }
  return math.sqrt(d / len) / _rms(x, from, len);
}

/// Goertzel power at the fundamental of [midi].
double _power(Float64List x, int from, int len, int midi) {
  final w = 2 * math.pi * 440 * math.pow(2, (midi - 69) / 12) / _rate;
  final c = 2 * math.cos(w);
  var s1 = 0.0, s2 = 0.0;
  for (var i = from; i < from + len; i++) {
    final s0 = x[i] + c * s1 - s2;
    s2 = s1;
    s1 = s0;
  }
  return s1 * s1 + s2 * s2 - c * s1 * s2;
}

double _maxStep(Float64List x, int from, int to) {
  var m = 0.0;
  for (var i = math.max(1, from); i < to; i++) {
    m = math.max(m, (x[i] - x[i - 1]).abs());
  }
  return m;
}

double _cents(Float64List x, int midi, {int start = _rate ~/ 2}) {
  final f0 = 440 * math.pow(2, (midi - 69) / 12);
  final lag0 = _rate / f0;
  const len = 8192;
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

double _fortyDb(SynthVoice v, int pitch) {
  final e = _engine(v);
  e.synth.frames.scheduleNoteOn(pitch, 100, 0);
  final x = _left(e, _rate * 8);
  final start = _rms(x, 2400, 2400);
  for (var at = 4800; at + 2400 < x.length; at += 2400) {
    if (_rms(x, at, 2400) < start * 0.01) return at / _rate;
  }
  return 8;
}

void main() {
  test('every voice belongs to its instrument and has a name', () {
    expect(SynthVoice.values.where((v) => v.instrument == 'guitar'), hasLength(3));
    expect(SynthVoice.values.where((v) => v.instrument == 'recorder'), hasLength(2));
    expect(SynthVoice.soundFont.instrument, isNull);
    expect(SynthVoice.values.map((v) => v.label).toSet(), hasLength(SynthVoice.values.length));
  });

  test('each built-in voice sounds on its own and leaves channel 9 to the SoundFont', () {
    for (final v in SynthVoice.values.where((v) => v != SynthVoice.soundFont)) {
      final e = _engine(v);
      e.synth.frames
        ..scheduleNoteOn(76, 100, 0)
        ..scheduleNoteOn(38, 100, 0, channel: 9);
      expect(_rms(_left(e, 9600), 0, 9600), greaterThan(0.005), reason: v.name);

      final drums = _engine(v);
      drums.synth.frames.scheduleNoteOn(38, 100, 0, channel: 9);
      expect(_rms(_left(drums, 4800), 0, 4800), 0, reason: '${v.name} channel 9');
    }
  });

  test('the guitars stay within 3 cents from E2 to E6', () {
    for (final v in [SynthVoice.guitarNylon, SynthVoice.guitarElectric]) {
      for (final p in [40, 52, 64, 76, 88]) {
        final e = _engine(v);
        e.synth.frames.scheduleNoteOn(p, 100, 0);
        final x = _left(e, _rate);
        expect(x.every((s) => s.isFinite), isTrue, reason: '${v.name} $p');
        expect(_cents(x, p).abs(), lessThan(3), reason: '${v.name} $p');
      }
    }
  });

  test('the recorders stay within 3 cents from C5 to C7', () {
    for (final v in [SynthVoice.recorderWood, SynthVoice.recorderPlastic]) {
      for (final p in [72, 79, 84, 91, 96]) {
        final e = _engine(v);
        e.synth.frames.scheduleNoteOn(p, 100, 0);
        final x = _left(e, _rate);
        expect(x.every((s) => s.isFinite), isTrue, reason: '${v.name} $p');
        expect(_cents(x, p).abs(), lessThan(3), reason: '${v.name} $p');
      }
    }
  });

  test('nylon is warmer than steel and the electric sustains longest', () {
    double attack(SynthVoice v) {
      final e = _engine(v);
      e.synth.frames.scheduleNoteOn(52, 100, 0);
      return _brightness(_left(e, 2400), 0, 960);
    }

    expect(attack(SynthVoice.guitarNylon), lessThan(attack(SynthVoice.guitarSteel) * 0.85));
    expect(_fortyDb(SynthVoice.guitarElectric, 64), greaterThan(_fortyDb(SynthVoice.guitarSteel, 64) * 1.3));
  });

  test('the plastic recorder is brighter than the wooden one', () {
    double steady(SynthVoice v) {
      final e = _engine(v);
      e.synth.frames.scheduleNoteOn(79, 100, 0);
      return _brightness(_left(e, _rate ~/ 2), 12000, 9600);
    }

    expect(steady(SynthVoice.recorderPlastic), greaterThan(steady(SynthVoice.recorderWood) * 1.1));
  });

  test('the two recorders tell apart on a phone speaker: 15 dB apart on the 2nd and 3rd harmonics', () {
    const pitch = 79;
    final f0 = 440 * math.pow(2, (pitch - 69) / 12).toDouble();
    double goertzel(Float64List x, int from, int len, double hz) {
      final c = 2 * math.cos(2 * math.pi * hz / _rate);
      var s1 = 0.0, s2 = 0.0;
      for (var i = 0; i < len; i++) {
        final s = x[from + i] * (0.5 - 0.5 * math.cos(2 * math.pi * i / (len - 1))) + c * s1 - s2;
        s2 = s1;
        s1 = s;
      }
      return math.sqrt(s1 * s1 + s2 * s2 - c * s1 * s2);
    }

    List<double> partialsDb(SynthVoice v) {
      final e = _engine(v);
      e.synth.frames.scheduleNoteOn(pitch, 90, 0);
      final x = _left(e, _rate);
      final h1 = goertzel(x, 14400, 9600, f0);
      return [for (final k in [2, 3]) 20 * math.log(goertzel(x, 14400, 9600, k * f0) / h1) / math.ln10];
    }

    final wood = partialsDb(SynthVoice.recorderWood), plastic = partialsDb(SynthVoice.recorderPlastic);
    for (var i = 0; i < 2; i++) {
      expect(plastic[i] - wood[i], greaterThan(15), reason: 'harmonic ${i + 2}: wood $wood, plastic $plastic');
    }
  });

  test('a held recorder note is steady and stops quickly without a click', () {
    final e = _engine(SynthVoice.recorderWood);
    e.synth.frames
      ..scheduleNoteOn(76, 100, 0)
      ..scheduleNoteOff(76, 38400);
    final x = _left(e, 48000);
    final early = _rms(x, 9600, 4800), late = _rms(x, 28800, 4800);
    expect((late / early - 1).abs(), lessThan(0.1));
    expect(_maxStep(x, 38400, 39360), lessThan(_maxStep(x, 33600, 38400) * 1.3), reason: 'release click');
    expect(_rms(x, 40800, 2400), lessThan(late * 0.05), reason: 'the air stops');
  });

  test('a slur moves the recorder to the new note without a new chiff', () {
    final legato = _engine(SynthVoice.recorderWood);
    legato.synth.frames
      ..scheduleNoteOn(72, 100, 0)
      ..scheduleNoteOn(76, 100, 24000)
      ..scheduleNoteOff(72, 24000);
    final x = _left(legato, 72000);
    expect(_cents(x, 76, start: 36000).abs(), lessThan(3));

    final tongued = _engine(SynthVoice.recorderWood);
    tongued.synth.frames.scheduleNoteOn(76, 100, 0);
    final t = _left(tongued, 4800);
    expect(_brightness(x, 24000, 960), lessThan(_brightness(t, 0, 960) * 0.8), reason: 'no chiff on the slur');
  });

  test('overlapping recorder notes on one channel both keep sounding', () {
    final e = _engine(SynthVoice.recorderWood);
    e.synth.frames
      ..scheduleNoteOn(72, 100, 0)
      ..scheduleNoteOn(79, 100, 24000);
    final x = _left(e, 48000);
    final low = _power(x, 36000, 4800, 72), high = _power(x, 36000, 4800, 79);
    expect(low, greaterThan(high * 0.1), reason: 'the held note is not taken over');
    expect(high, greaterThan(low * 0.1));
  });

  test('a slur also glides when the old note ends just before the new one', () {
    final e = _engine(SynthVoice.recorderWood);
    e.synth.frames
      ..scheduleNoteOn(72, 100, 0)
      ..scheduleNoteOff(72, 24000)
      ..scheduleNoteOn(76, 100, 24000);
    final x = _left(e, 72000);
    expect(_cents(x, 76, start: 36000).abs(), lessThan(3));
    final tongued = _engine(SynthVoice.recorderWood);
    tongued.synth.frames.scheduleNoteOn(76, 100, 0);
    final t = _left(tongued, 4800);
    expect(_brightness(x, 24000, 960), lessThan(_brightness(t, 0, 960) * 0.8), reason: 'no chiff on the slur');
    expect(_rms(x, 26400, 2400), greaterThan(_rms(x, 21600, 2400) * 0.5), reason: 'the air keeps going');
  });

  test('all notes off silences the recorder within a few ms', () {
    final e = _engine(SynthVoice.recorderPlastic);
    for (final p in [72, 76, 79]) {
      e.synth.frames.scheduleNoteOn(p, 100, 0, channel: p - 72);
    }
    final before = _left(e, 9600);
    e.synth.allNotesOff();
    final after = _left(e, 4800);
    expect(_rms(after, 960, 960), lessThan(_rms(before, 8640, 960) * 0.01));
  });
}
