import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../native/bindings.dart';
import 'native_buffer.dart';

final _finalizer = NativeFinalizer(Native.addressOf<NativeFunction<Void Function(Pointer<Void>)>>(aiOnsetDestroy));

/// Something was struck.
class Onset {
  const Onset(this.sample, this.strength, this.levelDb);

  /// Sample index from the first sample pushed.
  final int sample;

  /// Mean rise across bands, in dB.
  final double strength;

  /// Level right after the onset, dBFS.
  final double levelDb;

  @override
  String toString() => 'Onset($sample, ${strength.toStringAsFixed(1)} dB, ${levelDb.toStringAsFixed(1)} dBFS)';
}

/// Broadband energy rise detector (7.3), native, on raw sample blocks.
class OnsetDetector implements Finalizable {
  OnsetDetector({
    this.sampleRate = 48000,
    this.thresholdDb = 9,
    this.gateDb = -60,
    Duration refractory = const Duration(milliseconds: 50),
  }) {
    _handle = aiOnsetCreate(sampleRate, thresholdDb, gateDb, refractory.inMicroseconds / 1000.0);
    if (_handle == nullptr) throw StateError('onset detector allocation failed');
    _finalizer.attach(this, _handle, detach: this);
    _at = calloc<Int64>(_maxOut);
    _strength = calloc<Float>(_maxOut);
    _level = calloc<Float>(_maxOut);
  }

  final int sampleRate;
  final double thresholdDb;
  final double gateDb;

  static const _maxOut = 64;
  late final Pointer<Void> _handle;
  late final Pointer<Int64> _at;
  late final Pointer<Float> _strength;
  late final Pointer<Float> _level;
  final Pointer<Int32> _tier = calloc<Int32>(_maxOut);
  final _in = NativeFloats();
  final _ref = NativeFloats();
  bool _disposed = false;

  /// Feeds samples; onsets come out a few milliseconds after they happen.
  /// With [reference], what the app played over the same samples, the app's
  /// own strikes are not onsets.
  List<Onset> push(Float32List samples, {Float32List? reference}) {
    if (_disposed) throw StateError('OnsetDetector used after dispose');
    if (reference != null && reference.length != samples.length) {
      throw ArgumentError('reference length ${reference.length} != ${samples.length}');
    }
    final out = <Onset>[];
    const chunk = 4096;
    for (var i = 0; i < samples.length; i += chunk) {
      final end = i + chunk > samples.length ? samples.length : i + chunk;
      final part = Float32List.sublistView(samples, i, end);
      final n = reference == null
          ? aiOnsetPush(_handle, _in.copyIn(part), part.length, _at, _strength, _level, _maxOut)
          : aiOnsetPushRef(
              _handle,
              _in.copyIn(part),
              _ref.copyIn(Float32List.sublistView(reference, i, end)),
              part.length,
              _at,
              _strength,
              _level,
              _maxOut,
            );
      for (var k = 0; k < n; k++) {
        out.add(Onset(_at[k], _strength[k], _level[k]));
      }
    }
    return out;
  }

  /// Judges onsets against [thresholdDb] too, on the same analysis and with
  /// its own refractory time: [pushTiers] tags each onset with its tier, 0
  /// being the detector's own threshold.
  int addTier(double thresholdDb) {
    if (_disposed) throw StateError('OnsetDetector used after dispose');
    final t = aiOnsetAddTier(_handle, thresholdDb);
    if (t < 0) throw StateError('no room for another onset tier');
    return t;
  }

  /// Like [push], with the onsets of every tier in time order.
  List<(Onset, int)> pushTiers(Float32List samples, {Float32List? reference}) {
    if (_disposed) throw StateError('OnsetDetector used after dispose');
    if (reference != null && reference.length != samples.length) {
      throw ArgumentError('reference length ${reference.length} != ${samples.length}');
    }
    final out = <(Onset, int)>[];
    const chunk = 4096;
    for (var i = 0; i < samples.length; i += chunk) {
      final end = i + chunk > samples.length ? samples.length : i + chunk;
      final part = Float32List.sublistView(samples, i, end);
      final n = aiOnsetPushTiers(
        _handle,
        _in.copyIn(part),
        reference == null ? nullptr : _ref.copyIn(Float32List.sublistView(reference, i, end)),
        part.length,
        _at,
        _strength,
        _level,
        _tier,
        _maxOut,
      );
      for (var k = 0; k < n; k++) {
        out.add((Onset(_at[k], _strength[k], _level[k]), _tier[k]));
      }
    }
    return out;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _finalizer.detach(this);
    aiOnsetDestroy(_handle);
    calloc.free(_tier);
    calloc.free(_at);
    calloc.free(_strength);
    calloc.free(_level);
    _in.free();
    _ref.free();
  }
}
