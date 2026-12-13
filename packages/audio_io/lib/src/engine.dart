import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'clock.dart';
import 'mic/mic_stream.dart';
import 'native/bindings.dart';
import 'synth.dart';

class AudioException implements Exception {
  AudioException(this.message, [this.code = 0]);
  final String message;

  /// miniaudio result code when the device layer failed.
  final int code;

  @override
  String toString() => 'AudioException($code): $message';
}

/// Replaces the platform device with miniaudio's null backend, and the
/// microphone with the engine's own output delayed by [loopbackDelay].
@visibleForTesting
class AudioTestBackend {
  const AudioTestBackend({this.loopbackDelay = Duration.zero, this.loopbackGain = 1});
  final Duration loopbackDelay;
  final double loopbackGain;
}

/// One playback stream that is the master clock, the speaker synth on it, and
/// the microphone stamped on the same timeline (7.5, 7.6).
class AudioEngine {
  AudioEngine._(this._engine, this.sampleRate, {required this.isOffline}) {
    _source = ClockSource(_engine, offline: isOffline);
    clock = AudioMasterClock(_source, sampleRate);
    synth = NativeSynth.internal(_engine, clock, sampleRate);
  }

  final Pointer<AiEngine> _engine;
  final int sampleRate;

  /// Rendered by [render] instead of a device; the clock is the frame count.
  final bool isOffline;

  late final ClockSource _source;
  late final AudioMasterClock clock;
  late final NativeSynth synth;
  MicStream? _mic;
  bool _disposed = false;
  Pointer<Float> _renderBuf = nullptr;
  int _renderCap = 0;

  /// Opens the default output and starts the clock.
  static Future<AudioEngine> start({
    int sampleRate = 48000,
    int periodFrames = 0,
    @visibleForTesting AudioTestBackend? testBackend,
  }) async {
    final flags = testBackend != null ? flagNullBackend : 0;
    final e = aiEngineCreate(sampleRate, periodFrames, flags);
    if (e == nullptr) throw AudioException('engine allocation failed');
    if (testBackend != null && testBackend.loopbackDelay > Duration.zero) {
      aiEngineSetLoopback(
        e,
        (testBackend.loopbackDelay.inMicroseconds * sampleRate / 1e6).round(),
        testBackend.loopbackGain,
      );
    }
    final rc = aiEngineStart(e);
    if (rc != 0) {
      aiEngineDestroy(e);
      throw AudioException('could not open the audio output', rc);
    }
    return AudioEngine._(e, sampleRate, isOffline: false);
  }

  /// An engine without a device, advanced by [render]. For tests and bouncing.
  static AudioEngine offline({int sampleRate = 48000, Duration loopbackDelay = Duration.zero}) {
    final e = aiEngineCreate(sampleRate, 0, flagOffline);
    if (e == nullptr) throw AudioException('engine allocation failed');
    if (loopbackDelay > Duration.zero) {
      aiEngineSetLoopback(e, (loopbackDelay.inMicroseconds * sampleRate / 1e6).round(), 1);
    }
    aiEngineStart(e);
    return AudioEngine._(e, sampleRate, isOffline: true);
  }

  /// Name of the platform backend in use (aaudio, opensl, coreaudio, ...).
  String get backend {
    _check();
    final buf = calloc<Uint8>(32);
    aiEngineBackend(_engine, buf, 32);
    final s = buf.cast<Utf8>().toDartString();
    calloc.free(buf);
    return s;
  }

  /// Platform output latency included in the presented frame, plus the user
  /// correction.
  /// Output underruns the platform counted since start, or null where it
  /// does not tell (only AAudio does).
  int? get xruns {
    _check();
    final n = aiEngineXruns(_engine);
    return n < 0 ? null : n;
  }

  Duration get outputLatency => platformOutputLatency + clock.correction;

  Duration get platformOutputLatency {
    final s = _readClock();
    return Duration(microseconds: s.outputLatencyNs ~/ 1000);
  }

  Duration get latencyCorrection => clock.correction;

  /// Extra output delay the platform does not report (Bluetooth), set by the
  /// sync screen. Moves the clock so visuals match what is heard.
  void setLatencyCorrection(Duration d) => clock.correction = d;

  /// The synth as the practice engine's sound sink.
  NativeSynth get sink => synth;

  /// How the presented position is known: AAudio timestamps, AVAudioSession, or
  /// a buffer-size estimate.
  String get latencySource => switch (_readClock().latencySource) {
    latencyAAudio => 'aaudio-timestamp',
    latencyApple => 'avaudiosession',
    latencyBuffer => 'buffer-estimate',
    latencyExact => 'exact',
    _ => 'none',
  };

  /// Times the stream stalled and the timeline skipped ahead to stay on time.
  int get gaps => _readClock().gaps;

  /// Opens the microphone (or returns the open one). The app must hold the
  /// record permission first.
  Future<MicStream> openMic({Duration? micLatency}) async {
    _check();
    for (var open = _mic; open != null; open = _mic) {
      if (!open.isClosed) {
        if (micLatency != null) open.setMicLatency(micLatency);
        await open.started;
        return open;
      }
      // Its worker still reads the ring until the close is through.
      await open.close();
      if (identical(_mic, open)) _mic = null;
      _check();
    }
    final rc = aiEngineMicOpen(_engine);
    if (rc != 0) throw AudioException('could not open the microphone', rc);
    final mic = MicStream.internal(this, _engine, () => aiEngineMicClose(_engine));
    if (micLatency != null) mic.setMicLatency(micLatency);
    _mic = mic;
    await mic.started;
    return mic;
  }

  /// Renders [frames] stereo interleaved frames of an [offline] engine.
  Float32List render(int frames) {
    _check();
    if (!isOffline) throw StateError('render is only for offline engines');
    if (frames * 2 > _renderCap) {
      if (_renderBuf != nullptr) calloc.free(_renderBuf);
      _renderCap = frames * 2;
      _renderBuf = calloc<Float>(_renderCap);
    }
    aiEngineRender(_engine, _renderBuf, frames);
    return Float32List.fromList(_renderBuf.asTypedList(frames * 2));
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _mic?.close();
    synth.markDisposed();
    aiEngineDestroy(_engine);
    _source.free();
    if (_renderBuf != nullptr) calloc.free(_renderBuf);
  }

  AiClock _readClock() {
    _check();
    return _source.read();
  }

  void _check() {
    if (_disposed) throw StateError('AudioEngine disposed');
  }
}
