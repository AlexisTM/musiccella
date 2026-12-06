import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:midi_io/midi_io.dart';
import 'package:midi_io/testing.dart';
import 'package:score_model/score_model.dart';

/// Master clock on fake time, offset from the platform monotonic clock so
/// conversions are not the identity.
class FakeAsyncClock implements MasterClock {
  FakeAsyncClock(this.fa);
  final FakeAsync fa;
  static const originNanos = 7000123456789;

  @override
  Timestamp now() => Timestamp(fa.elapsed.inMicroseconds);
  @override
  Timestamp fromMonotonicNanos(int nanos) => Timestamp((nanos - originNanos) ~/ 1000);
  @override
  int toMonotonicNanos(Timestamp t) => originNanos + t.micros * 1000;
}

const usbPiano = MidiDeviceInfo(id: 'usb-1', name: 'Digital Piano USB-MIDI', link: MidiLink.usb);
const blePiano = MidiDeviceInfo(id: 'ble-1', name: 'BLE Piano', link: MidiLink.ble);

final androidTiming = {for (final l in MidiLink.values) l: MidiTiming.forPlatform(TargetPlatform.android, l)};

MidiTiming iosTiming(MidiLink l) => MidiTiming.forPlatform(TargetPlatform.iOS, l, mach: const MachTimebase(125, 3));

class Rig {
  Rig(
    this.fa, {
    Map<MidiLink, MidiTiming> timing = const {},
    List<MidiDeviceInfo> devices = const [usbPiano, blePiano],
    Set<String> echoing = const {},
  }) {
    clock = FakeAsyncClock(fa);
    backend = FakeMidiBackend(clock: clock, devices: devices, timing: timing)..echoing.addAll(echoing);
    service = MidiService(clock: clock, backend: backend);
  }

  final FakeAsync fa;
  late final FakeAsyncClock clock;
  late final FakeMidiBackend backend;
  late final MidiService service;

  Timestamp get now => clock.now();

  MidiConnection connect([MidiDeviceInfo d = usbPiano, bool input = true, bool output = true]) {
    MidiConnection? c;
    service.connect(d, input: input, output: output).then((v) => c = v);
    fa.elapse(service.probeTimeout);
    return c!;
  }

  List<NoteInput> notesOf(MidiConnection c) {
    final out = <NoteInput>[];
    c.notes.listen(out.add);
    return out;
  }

  void inject(List<int> bytes, {String id = 'usb-1', int timestamp = 0}) {
    backend.inject(id, bytes, timestamp: timestamp);
    fa.flushMicrotasks();
  }

  /// Sends after the echo probe.
  List<FakeSent> sentAfterProbe([String id = 'usb-1']) =>
      backend.sentTo(id).where((s) => !MidiBytes.equal(s.bytes, MidiConnection.probeMessage)).toList();
}
