import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:score_model/score_model.dart';

import 'clock.dart';
import 'native/bindings.dart';
import 'own_sound.dart';
import 'sound_source.dart';

/// Frame-stamped synth (7.5): events land inside the audio callback at their
/// exact frame, and [presentedFrame] is the frame reaching the output now.
abstract interface class Synth {
  Future<void> loadInstrument(SoundSource s);
  void scheduleNoteOn(int pitch, int velocity, int atFrame, {int channel});
  void scheduleNoteOff(int pitch, int atFrame, {int channel});
  void scheduleCc(int cc, int value, int atFrame, {int channel});
  int get presentedFrame;
  void allNotesOff();
}

/// What sounds the notes; channel 9 and the metronome stay on the SoundFont.
/// The native engine numbers voices in this order.
enum SynthVoice {
  soundFont('SoundFont', null),
  guitarSteel('Steel-string acoustic', 'guitar'),
  guitarNylon('Nylon classical', 'guitar'),
  guitarElectric('Electric clean', 'guitar'),
  recorderWood('Wooden recorder', 'recorder'),
  recorderPlastic('Plastic recorder', 'recorder'),
  pianoElectric('Electric piano', 'piano'),
  pianoFelt('Felt piano', 'piano'),
  pianoBright('Honky-tonk piano', 'piano');

  const SynthVoice(this.label, this.instrument);
  final String label;

  /// Instrument id the voice belongs to; null for the SoundFont.
  final String? instrument;
}

class SoundFontPreset {
  const SoundFontPreset(this.index, this.bank, this.program, this.name);
  final int index;
  final int bank;
  final int program;
  final String name;

  @override
  String toString() => 'SoundFontPreset($bank:$program $name)';
}

class SoundFontLoadException implements Exception {
  SoundFontLoadException(this.message);
  final String message;
  @override
  String toString() => 'SoundFontLoadException: $message';
}

/// The speaker synth: TinySoundFont plus a native metronome click, driven
/// through a lock-free queue into the audio callback.
///
/// It is the [SoundSink] the practice engine schedules into (Timestamps on the
/// [AudioMasterClock]); [frames] is the same synth as a frame-stamped [Synth].
class NativeSynth implements RenderHorizon {
  NativeSynth.internal(this._engine, this.clock, this.sampleRate);

  final Pointer<AiEngine> _engine;
  final AudioMasterClock clock;
  final int sampleRate;

  /// Every note and click this synth schedules, for own-sound prediction.
  final OwnSoundModel own = OwnSoundModel();

  List<SoundFontPreset> _presets = const [];
  int _dropped = 0;
  int _late = 0;
  int _headHint = 0;
  int _loads = 0;
  final Stopwatch _sincePrune = Stopwatch()..start();
  bool _disposed = false;

  late final Synth frames = _FrameSynth(this);

  @override
  OutputCapabilities get capabilities =>
      const OutputCapabilities(scheduled: true, reportsPresentedPosition: true, audible: true);

  List<SoundFontPreset> get presets => _presets;

  /// Events the native queue refused because it was full.
  int get droppedEvents => _dropped;

  /// Notes and clicks posted behind the render head, played at the next buffer.
  int get lateEvents => _late;

  /// The earliest time a note or click can still be heard on time.
  @override
  Timestamp get earliestOnTime => clock.frameToTimestamp(clock.renderHeadFrame + sampleRate ~/ 50);

  int get presentedFrame => clock.presentedFrame.floor();

  int frameOf(Timestamp t) => clock.timestampToFrame(t);

  Future<void> loadInstrument(SoundSource s) async {
    await loadSoundFontFile(s.path);
  }

  /// Loads an SF2 or SF3 from memory, off the UI isolate, and swaps it in.
  Future<List<SoundFontPreset>> loadSoundFontBytes(Uint8List bytes) async {
    final rate = sampleRate;
    final load = ++_loads;
    final address = await Isolate.run(() {
      final mem = calloc<Uint8>(bytes.length);
      mem.asTypedList(bytes.length).setAll(0, bytes);
      final font = aiFontLoadMemory(mem, bytes.length, rate);
      calloc.free(mem);
      return font.address;
    });
    return _install(Pointer<Void>.fromAddress(address), 'memory', load);
  }

  /// Loads an SF2 or SF3 file, off the UI isolate, and swaps it in.
  Future<List<SoundFontPreset>> loadSoundFontFile(String path) async {
    if (!File(path).existsSync()) throw SoundFontLoadException('no such file: $path');
    final rate = sampleRate;
    final load = ++_loads;
    final address = await Isolate.run(() {
      final p = path.toNativeUtf8();
      final font = aiFontLoadFile(p.cast(), rate);
      calloc.free(p);
      return font.address;
    });
    return _install(Pointer<Void>.fromAddress(address), path, load);
  }

  List<SoundFontPreset> _install(Pointer<Void> font, String what, int load) {
    if (font == nullptr) throw SoundFontLoadException('not a playable SoundFont: $what');
    if (_disposed) {
      aiFontFree(font);
      throw StateError('NativeSynth disposed');
    }
    // A newer load started meanwhile: it wins, whichever finishes first.
    if (load != _loads) {
      aiFontFree(font);
      return _presets;
    }
    final list = <SoundFontPreset>[];
    final bank = calloc<Int32>();
    final program = calloc<Int32>();
    final name = calloc<Uint8>(32);
    final count = aiFontPresetCount(font);
    for (var i = 0; i < count; i++) {
      if (aiFontPreset(font, i, bank, program, name, 32) != 0) {
        list.add(SoundFontPreset(i, bank.value, program.value, name.cast<Utf8>().toDartString()));
      }
    }
    calloc.free(bank);
    calloc.free(program);
    calloc.free(name);
    aiEngineCollect(_engine);
    aiEngineSetFont(_engine, font);
    // The audio thread retires the old font on its next callback, and holds a later swap until it is freed.
    for (final ms in const [30, 100, 250]) {
      Timer(Duration(milliseconds: ms), collect);
    }
    _presets = List.unmodifiable(list);
    return _presets;
  }

  /// Frees a SoundFont the audio thread has swapped out.
  void collect() {
    if (!_disposed) aiEngineCollect(_engine);
  }

  /// Selects a preset on [channel], applied at [atFrame] (now when null).
  void selectPreset({int channel = 0, required int bank, required int program, int? atFrame}) {
    _post(evPreset, channel, bank, program, atFrame ?? 0);
  }

  void setGain(double gain) {
    if (!_disposed) aiEngineSetGain(_engine, gain);
  }

  /// Room reverb wet level; 0 turns it off.
  void setReverb(double wet) {
    if (!_disposed) aiEngineSetReverb(_engine, wet);
  }

  /// Notes already sounding finish on the voice that started them.
  void setVoice(SynthVoice voice) {
    if (!_disposed) aiEngineSetVoice(_engine, voice.index);
  }

  /// Metronome click level, 1 by default; 0 silences it.
  void setClickVolume(double volume) {
    if (!_disposed) aiEngineSetClickVolume(_engine, volume);
  }

  void noteOnAtFrame(int pitch, int velocity, int atFrame, {int channel = 0}) {
    if (velocity <= 0) {
      noteOffAtFrame(pitch, atFrame, channel: channel);
      return;
    }
    if (_post(evNoteOn, channel, pitch, velocity, atFrame)) own.noteOn(atFrame, pitch, velocity, channel: channel);
  }

  void noteOffAtFrame(int pitch, int atFrame, {int channel = 0}) => _post(evNoteOff, channel, pitch, 0, atFrame);

  void ccAtFrame(int cc, int value, int atFrame, {int channel = 0}) => _post(evCc, channel, cc, value, atFrame);

  void clickAtFrame(int atFrame, {bool accent = false}) {
    if (_post(evClick, 0, accent ? 1 : 0, 0, atFrame)) own.click(atFrame);
  }

  void pitchBendAtFrame(int value, int atFrame, {int channel = 0}) =>
      _post(evPitchBend, channel, value.clamp(0, 16383), 0, atFrame);

  @override
  void scheduleNoteOn(int pitch, int velocity, Timestamp at, {int channel = 0}) =>
      noteOnAtFrame(pitch, velocity, frameOf(at), channel: channel);

  @override
  void scheduleNoteOff(int pitch, Timestamp at, {int channel = 0}) =>
      noteOffAtFrame(pitch, frameOf(at), channel: channel);

  @override
  void scheduleCc(int cc, int value, Timestamp at, {int channel = 0}) =>
      ccAtFrame(cc, value, frameOf(at), channel: channel);

  @override
  void scheduleClick(Timestamp at, {bool accent = false}) => clickAtFrame(frameOf(at), accent: accent);

  /// Drops queued events after [frame]; voices already sounding keep sounding.
  void cancelAfterFrame(int frame) {
    own.cancelAfter(frame);
    _post(evCancelAfter, 0, 0, 0, frame);
  }

  @override
  void cancelScheduledAfter(Timestamp t) => cancelAfterFrame(frameOf(t));

  /// Cancels everything scheduled, lifts the pedal and fades all voices out.
  @override
  void allNotesOff() {
    if (_disposed) return;
    own.cancelAfter(presentedFrame);
    _post(evAllOff, 0, 0, 0, 0);
  }

  bool _post(int type, int channel, int a, int b, int frame) {
    if (_disposed) return false;
    if (aiEnginePost(_engine, type, channel, a, b, frame) == 0) {
      _dropped++;
      return false;
    }
    if ((type == evNoteOn || type == evClick) && frame < _headHint + sampleRate) {
      _headHint = clock.renderHeadFrame;
      if (frame < _headHint) _late++;
    }
    if (!own.isEmpty && _sincePrune.elapsedMilliseconds >= 1000) {
      _sincePrune.reset();
      own.prune(presentedFrame - 10 * sampleRate);
    }
    return true;
  }

  void markDisposed() => _disposed = true;
}

class _FrameSynth implements Synth {
  _FrameSynth(this._s);
  final NativeSynth _s;

  @override
  Future<void> loadInstrument(SoundSource s) => _s.loadInstrument(s);

  @override
  void scheduleNoteOn(int pitch, int velocity, int atFrame, {int channel = 0}) =>
      _s.noteOnAtFrame(pitch, velocity, atFrame, channel: channel);

  @override
  void scheduleNoteOff(int pitch, int atFrame, {int channel = 0}) =>
      _s.noteOffAtFrame(pitch, atFrame, channel: channel);

  @override
  void scheduleCc(int cc, int value, int atFrame, {int channel = 0}) =>
      _s.ccAtFrame(cc, value, atFrame, channel: channel);

  @override
  int get presentedFrame => _s.presentedFrame;

  @override
  void allNotesOff() => _s.allNotesOff();
}
