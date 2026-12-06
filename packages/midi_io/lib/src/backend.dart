import 'dart:typed_data';

import 'devices.dart';
import 'timing.dart';

/// One received message with the platform timestamp as delivered.
class MidiRawPacket {
  const MidiRawPacket(this.deviceId, this.bytes, this.timestamp);
  final String deviceId;
  final Uint8List bytes;
  final int timestamp;
}

/// The plugin boundary. [FlutterMidiBackend] wraps flutter_midi_command;
/// tests use a fake.
abstract interface class MidiBackend {
  MidiTiming timingFor(MidiLink link);

  /// Fires when devices appear, disappear or change state.
  Stream<void> get setupChanges;

  Stream<MidiRawPacket> get packets;

  /// Ids of connected devices that went away (unplugged, out of range).
  Stream<String> get disconnects;

  Future<List<MidiDeviceInfo>> listDevices();

  Future<MidiBleStatus> startBle();

  Future<void> stopBle();

  Future<void> connect(MidiDeviceInfo device);

  Future<void> disconnect(MidiDeviceInfo device);

  /// [timestamp] is in the platform unit given by [MidiTiming.sendTime].
  void send(String deviceId, Uint8List bytes, {int? timestamp});

  Future<void> dispose();
}
