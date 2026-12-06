import 'package:flutter/foundation.dart';
import 'package:score_model/score_model.dart';

import 'devices.dart';
import 'native_time.dart';

/// What a received packet's timestamp means.
enum InputTimeBase {
  /// Monotonic nanoseconds: System.nanoTime on Android, CoreMIDI host time
  /// converted to nanoseconds on Apple platforms.
  monotonicNanos,

  /// Missing, zero, device-relative (BLE 13-bit ms) or wall clock: unusable.
  none,
}

/// What a send timestamp must be expressed in for the platform to honour it.
enum OutputTimeBase {
  /// Android MidiInputPort.send schedules on System.nanoTime.
  monotonicNanos,

  /// CoreMIDI MIDIPacket.timeStamp is raw mach_absolute_time ticks.
  machTicks,

  /// The send timestamp is ignored (BLE transport, Linux ALSA).
  none,
}

/// Per platform and link: how MIDI timestamps convert to the master clock.
class MidiTiming {
  const MidiTiming({required this.input, required this.output, this.mach});

  static const untimed = MidiTiming(input: InputTimeBase.none, output: OutputTimeBase.none);

  /// flutter_midi_command 1.4.0 behaviour, checked in its source.
  factory MidiTiming.forPlatform(TargetPlatform platform, MidiLink link, {MachTimebase? mach}) {
    // The BLE transport reports the device's 13-bit ms clock and drops send times.
    if (link == MidiLink.ble) return untimed;
    switch (platform) {
      case TargetPlatform.android:
        return const MidiTiming(input: InputTimeBase.monotonicNanos, output: OutputTimeBase.monotonicNanos);
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
        return MidiTiming(
          input: InputTimeBase.monotonicNanos,
          output: mach == null ? OutputTimeBase.none : OutputTimeBase.machTicks,
          mach: mach,
        );
      case TargetPlatform.linux:
      case TargetPlatform.windows:
      case TargetPlatform.fuchsia:
        return untimed;
    }
  }

  final InputTimeBase input;
  final OutputTimeBase output;
  final MachTimebase? mach;

  bool get timestampedIn => input != InputTimeBase.none;
  bool get timestampedOut => output != OutputTimeBase.none;

  /// Received timestamp on the master clock, or null when [raw] is missing
  /// or implausible against [arrival] (wrong unit, zero, stale).
  Timestamp? receivedAt(
    int raw,
    MasterClock clock,
    Timestamp arrival, {
    Duration maxAge = const Duration(seconds: 2),
    Duration maxAhead = const Duration(milliseconds: 50),
  }) {
    if (input == InputTimeBase.none || raw <= 0) return null;
    final t = clock.fromMonotonicNanos(raw);
    if (t < arrival - maxAge || t > arrival + maxAhead) return null;
    return t;
  }

  /// The value to pass as the platform send timestamp for [monotonicNanos].
  int? sendTime(int monotonicNanos) => switch (output) {
    OutputTimeBase.monotonicNanos => monotonicNanos,
    OutputTimeBase.machTicks => mach!.nanosToTicks(monotonicNanos),
    OutputTimeBase.none => null,
  };
}
