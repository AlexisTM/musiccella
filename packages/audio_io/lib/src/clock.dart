import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:score_model/score_model.dart';

import 'native/bindings.dart';

/// Monotonic nanoseconds on the time base MIDI timestamps use: CLOCK_MONOTONIC
/// on Android and Linux, mach_absolute_time on iOS.
int monotonicNanos() => aiMonotonicNs();

/// Master clock for sessions without the speaker synth (MIDI out or silent):
/// the platform monotonic clock, zero at creation.
class MonotonicMasterClock implements MasterClock {
  MonotonicMasterClock({int? originNanos}) : originNanos = originNanos ?? monotonicNanos();

  final int originNanos;

  @override
  Timestamp now() => fromMonotonicNanos(monotonicNanos());

  @override
  Timestamp fromMonotonicNanos(int nanos) => Timestamp((nanos - originNanos) ~/ 1000);

  @override
  int toMonotonicNanos(Timestamp t) => originNanos + t.micros * 1000;
}

/// Reads the native clock snapshot: the frame presented at a monotonic instant,
/// recorded by the audio callback.
class ClockSource {
  ClockSource(this._engine, {required this.offline}) : _snap = calloc<AiClock>();

  final Pointer<AiEngine> _engine;
  final bool offline;
  final Pointer<AiClock> _snap;
  int _lastRefresh = 0;
  bool _disposed = false;

  AiClock read() {
    _check();
    aiEngineClock(_engine, _snap);
    return _snap.ref;
  }

  void refreshPlatformLatency() {
    _check();
    final now = aiMonotonicNs();
    if (now - _lastRefresh < 1000000000) return;
    _lastRefresh = now;
    aiEngineRefreshLatency(_engine);
  }

  void free() {
    if (_disposed) return;
    _disposed = true;
    calloc.free(_snap);
  }

  void _check() {
    if (_disposed) throw StateError('ClockSource used after its engine was disposed');
  }
}

/// The master clock of 7.6: the audio output position. Timestamp micros are
/// the presented frame divided by the sample rate, so a frame scheduled at
/// `micros * sampleRate / 1e6` is heard exactly when [now] reads that time.
///
/// The latency correction shifts the clock, not the schedule: with a correction
/// of d, [now] runs d behind the platform estimate, matching what Bluetooth
/// outputs actually play.
class AudioMasterClock implements MasterClock {
  AudioMasterClock(this._source, this.sampleRate);

  final ClockSource _source;
  final int sampleRate;
  int _lastMicros = -1 << 62;

  /// Output delay the platform does not report, added on top of its estimate.
  Duration get correction => _correction;
  set correction(Duration d) {
    _correction = d;
    onCorrection?.call(d);
  }

  Duration _correction = Duration.zero;

  /// Told when [correction] changes: the mic worker keeps a copy.
  void Function(Duration correction)? onCorrection;

  double get _correctionFrames => correction.inMicroseconds * sampleRate / 1e6;

  /// Presented frame (fractional) at a monotonic instant, correction included.
  double presentedFrameAt(int nanos) {
    final s = _source.read();
    if (_source.offline) return s.anchorFrame;
    if (s.callbacks == 0) return 0;
    return s.anchorFrame + (nanos - s.anchorNs) * sampleRate / 1e9 - _correctionFrames;
  }

  /// The frame the engine renders next, on this clock: anything scheduled
  /// before it plays late, at the start of the next buffer.
  int get renderHeadFrame {
    final s = _source.read();
    if (_source.offline || s.callbacks == 0) return s.callbackFrame;
    return s.callbackFrame + ((monotonicNanos() - s.callbackNs) * sampleRate / 1e9).ceil();
  }

  double get presentedFrame {
    _source.refreshPlatformLatency();
    return presentedFrameAt(monotonicNanos());
  }

  Timestamp frameToTimestamp(num frame) => Timestamp((frame * 1e6 / sampleRate).round());

  int timestampToFrame(Timestamp t) => (t.micros * sampleRate / 1e6).round();

  @override
  Timestamp now() {
    final micros = (presentedFrame * 1e6 / sampleRate).floor();
    if (micros > _lastMicros) _lastMicros = micros;
    return Timestamp(_lastMicros);
  }

  @override
  Timestamp fromMonotonicNanos(int nanos) => frameToTimestamp(presentedFrameAt(nanos));

  @override
  int toMonotonicNanos(Timestamp t) {
    final s = _source.read();
    final frame = t.micros * sampleRate / 1e6 + _correctionFrames;
    return s.anchorNs + ((frame - s.anchorFrame) * 1e9 / sampleRate).round();
  }
}
