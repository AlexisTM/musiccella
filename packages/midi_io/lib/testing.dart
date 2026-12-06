/// In-memory [MidiBackend] for tests of this package and of the app.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:score_model/score_model.dart';

import 'src/backend.dart';
import 'src/devices.dart';
import 'src/timing.dart';

class FakeSent {
  const FakeSent(this.deviceId, this.bytes, this.timestamp, this.sentAt);
  final String deviceId;
  final List<int> bytes;

  /// Platform send timestamp, null when sent for immediate delivery.
  final int? timestamp;

  /// Master clock time of the send call.
  final Timestamp sentAt;

  @override
  String toString() => 'FakeSent($deviceId, $bytes, ts: $timestamp, @${sentAt.micros}us)';
}

class FakeMidiBackend implements MidiBackend {
  FakeMidiBackend({
    required this.clock,
    List<MidiDeviceInfo> devices = const [],
    Map<MidiLink, MidiTiming> timing = const {},
    this.bleResult = MidiBleStatus.scanning,
  }) : devices = List.of(devices),
       timing = Map.of(timing);

  final MasterClock clock;
  final List<MidiDeviceInfo> devices;
  final Map<MidiLink, MidiTiming> timing;
  MidiBleStatus bleResult;
  bool bleScanning = false;

  /// Devices that send back whatever they receive, after [echoDelay].
  final Set<String> echoing = {};
  Duration echoDelay = const Duration(milliseconds: 3);

  final List<FakeSent> sent = [];
  final Set<String> connected = {};

  final _setup = StreamController<void>.broadcast(sync: true);
  final _packets = StreamController<MidiRawPacket>.broadcast(sync: true);
  final _disconnects = StreamController<String>.broadcast(sync: true);

  List<FakeSent> sentTo(String deviceId) => sent.where((s) => s.deviceId == deviceId).toList();

  /// Delivers a message from [deviceId] with a raw platform timestamp.
  void inject(String deviceId, List<int> bytes, {int timestamp = 0}) {
    _packets.add(MidiRawPacket(deviceId, Uint8List.fromList(bytes), timestamp));
  }

  void plug(MidiDeviceInfo d) {
    devices.add(d);
    _setup.add(null);
  }

  void unplug(String id) {
    devices.removeWhere((d) => d.id == id);
    if (connected.remove(id)) _disconnects.add(id);
    _setup.add(null);
  }

  @override
  MidiTiming timingFor(MidiLink link) => timing[link] ?? MidiTiming.untimed;

  @override
  Stream<void> get setupChanges => _setup.stream;

  @override
  Stream<MidiRawPacket> get packets => _packets.stream;

  @override
  Stream<String> get disconnects => _disconnects.stream;

  @override
  Future<List<MidiDeviceInfo>> listDevices() async => List.of(devices);

  @override
  Future<MidiBleStatus> startBle() async {
    bleScanning = bleResult == MidiBleStatus.scanning;
    return bleResult;
  }

  @override
  Future<void> stopBle() async => bleScanning = false;

  @override
  Future<void> connect(MidiDeviceInfo device) async {
    if (!devices.any((d) => d.id == device.id)) throw StateError('Unknown MIDI device ${device.id}');
    connected.add(device.id);
  }

  @override
  Future<void> disconnect(MidiDeviceInfo device) async => connected.remove(device.id);

  @override
  void send(String deviceId, Uint8List bytes, {int? timestamp}) {
    sent.add(FakeSent(deviceId, List.unmodifiable(bytes), timestamp, clock.now()));
    if (echoing.contains(deviceId)) {
      Timer(echoDelay, () => inject(deviceId, bytes));
    }
  }

  @override
  Future<void> dispose() async {
    await _setup.close();
    await _packets.close();
    await _disconnects.close();
  }
}
