import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:score_model/score_model.dart';

final class _MachTimebaseInfo extends Struct {
  @Uint32()
  external int numer;
  @Uint32()
  external int denom;
}

final class _Timespec extends Struct {
  @Long()
  external int seconds;
  @Long()
  external int nanos;
}

/// Ratio between mach_absolute_time ticks and nanoseconds on Apple platforms.
class MachTimebase {
  const MachTimebase(this.numer, this.denom);

  final int numer;
  final int denom;

  /// The running system's timebase, or null off Apple platforms.
  static MachTimebase? query() {
    if (!Platform.isIOS && !Platform.isMacOS) return null;
    try {
      final fn = DynamicLibrary.process()
          .lookupFunction<Int32 Function(Pointer<_MachTimebaseInfo>), int Function(Pointer<_MachTimebaseInfo>)>(
            'mach_timebase_info',
          );
      final info = calloc<_MachTimebaseInfo>();
      try {
        if (fn(info) != 0 || info.ref.numer == 0 || info.ref.denom == 0) return null;
        return MachTimebase(info.ref.numer, info.ref.denom);
      } finally {
        calloc.free(info);
      }
    } on Object {
      return null;
    }
  }

  // Split multiply so large uptimes cannot overflow 64 bits.
  int nanosToTicks(int nanos) => (nanos ~/ numer) * denom + (nanos % numer) * denom ~/ numer;

  int ticksToNanos(int ticks) => (ticks ~/ denom) * numer + (ticks % denom) * numer ~/ denom;

  @override
  bool operator ==(Object other) => other is MachTimebase && other.numer == numer && other.denom == denom;

  @override
  int get hashCode => Object.hash(numer, denom);
}

/// The system monotonic clock in the time base MIDI timestamps use:
/// System.nanoTime (CLOCK_MONOTONIC) on Android and Linux, mach_absolute_time
/// in nanoseconds on Apple platforms. Master clock micros are those nanos / 1000.
class MonotonicClock implements MasterClock {
  MonotonicClock() : _source = _native ?? _stopwatchSource();

  final int Function() _source;

  /// False when the native clock lookup failed and [nanos] is process-local,
  /// so platform send timestamps must not be derived from it.
  static bool get isNative => _native != null;

  static final int Function()? _native = _nativeSource();

  int nanos() => _source();

  @override
  Timestamp now() => fromMonotonicNanos(_source());

  @override
  Timestamp fromMonotonicNanos(int nanos) => Timestamp(nanos ~/ 1000);

  @override
  int toMonotonicNanos(Timestamp t) => t.micros * 1000;

  static Pointer<_Timespec>? _timespec;

  static int Function()? _nativeSource() {
    try {
      if (Platform.isIOS || Platform.isMacOS) {
        final timebase = MachTimebase.query();
        final abs = DynamicLibrary.process().lookupFunction<Uint64 Function(), int Function()>('mach_absolute_time');
        if (timebase != null) return () => timebase.ticksToNanos(abs());
      } else if (Platform.isAndroid || Platform.isLinux) {
        final gettime = DynamicLibrary.process()
            .lookupFunction<Int32 Function(Int32, Pointer<_Timespec>), int Function(int, Pointer<_Timespec>)>(
              'clock_gettime',
            );
        final ts = _timespec ??= calloc<_Timespec>();
        const clockMonotonic = 1;
        return () {
          gettime(clockMonotonic, ts);
          return ts.ref.seconds * 1000000000 + ts.ref.nanos;
        };
      }
    } on Object {
      return null;
    }
    return null;
  }

  // Platforms where MidiTiming never converts platform time.
  static int Function() _stopwatchSource() {
    final watch = Stopwatch()..start();
    return () => watch.elapsedMicroseconds * 1000;
  }
}
