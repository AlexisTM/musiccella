import 'dart:ffi';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../native/bindings.dart';
import 'native_buffer.dart';

final _finalizer = NativeFinalizer(Native.addressOf<NativeFunction<Void Function(Pointer<Void>)>>(aiPitchDestroy));

enum PitchAlgorithm { yin, mpm }

class PitchEstimate {
  const PitchEstimate(this.hz, this.confidence);

  final double hz;

  /// 0..1: one minus YIN aperiodicity, or the MPM normalised peak.
  final double confidence;

  /// Fractional MIDI pitch under the given stretch.
  double midi({double stretchCentsPerOctave = 0}) =>
      69 + 12 * (math.log(hz / 440) / math.ln2) * 1200 / (1200 + stretchCentsPerOctave);

  @override
  String toString() => 'PitchEstimate(${hz.toStringAsFixed(2)} Hz, ${confidence.toStringAsFixed(2)})';
}

/// Monophonic pitch tracker (YIN or McLeod), native, on one frame at a time.
class PitchTracker implements Finalizable {
  PitchTracker({
    this.sampleRate = 48000,
    this.minHz = 50,
    this.maxHz = 2000,
    this.algorithm = PitchAlgorithm.yin,
    double? threshold,
    int? maxFrame,
  }) : threshold = threshold ?? (algorithm == PitchAlgorithm.yin ? 0.15 : 0.5),
       maxFrame = maxFrame ?? _defaultFrame(sampleRate, minHz) {
    _handle = aiPitchCreate(sampleRate, this.maxFrame, minHz, maxHz, algorithm.index, this.threshold);
    if (_handle == nullptr) throw StateError('pitch tracker allocation failed');
    _finalizer.attach(this, _handle, detach: this);
    _hz = calloc<Float>();
    _conf = calloc<Float>();
  }

  final int sampleRate;
  final double minHz, maxHz;
  final PitchAlgorithm algorithm;

  /// YIN: aperiodicity below which a period is accepted. MPM: lowest confidence kept.
  final double threshold;

  /// Longest frame accepted; frames should hold at least two periods of [minHz].
  final int maxFrame;

  late final Pointer<Void> _handle;
  late final Pointer<Float> _hz, _conf;
  final _in = NativeFloats();
  bool _disposed = false;

  static int _defaultFrame(int sampleRate, double minHz) {
    final need = (2.5 * sampleRate / minHz).ceil();
    var n = 1024;
    while (n < need) {
      n <<= 1;
    }
    return n;
  }

  /// Frame length to use for this tracker.
  int get frameLength => maxFrame;

  /// The pitch of [frame], or null when it is not periodic enough.
  PitchEstimate? estimate(Float32List frame) {
    if (_disposed) throw StateError('PitchTracker used after dispose');
    final n = frame.length > maxFrame ? maxFrame : frame.length;
    final found = aiPitchEstimate(_handle, _in.copyIn(Float32List.sublistView(frame, 0, n)), n, _hz, _conf);
    if (found == 0 || _hz.value <= 0) return null;
    return PitchEstimate(_hz.value, _conf.value);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _finalizer.detach(this);
    aiPitchDestroy(_handle);
    calloc.free(_hz);
    calloc.free(_conf);
    _in.free();
  }
}
