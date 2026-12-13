import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_midi_command/flutter_midi_command.dart';
import 'package:flutter_midi_command_ble/flutter_midi_command_ble.dart';

import 'backend.dart';
import 'devices.dart';
import 'native_time.dart';
import 'timing.dart';

/// [MidiBackend] over flutter_midi_command, with the universal_ble transport
/// for BLE MIDI.
class FlutterMidiBackend implements MidiBackend {
  /// [MidiCommand] is a process-wide singleton, so [dispose] only disposes it
  /// when [ownsCommand] is set.
  FlutterMidiBackend({
    MidiCommand? command,
    MidiBleTransport? bleTransport,
    bool ble = true,
    this.ownsCommand = false,
    this.describe,
  }) : _command = command ?? MidiCommand(),
       _platform = defaultTargetPlatform {
    // The plugin merges BLE streams only if the transport is set before they are read.
    if (ble && !kIsWeb && _bleConfigured[_command] == null) {
      _command.configureBleTransport(bleTransport ?? UniversalBleMidiTransport());
      _bleConfigured[_command] = true;
    }
    _mach = _platform == TargetPlatform.iOS || _platform == TargetPlatform.macOS ? MachTimebase.query() : null;
    _packetSub = _command.onMidiPacketReceived?.listen(_onPacket);
    _setupSub = _command.onMidiSetupChanged?.listen((_) => _setup.add(null));
  }

  /// Once per [MidiCommand]: reconfiguring swaps the transport under earlier backends' streams.
  static final _bleConfigured = Expando<bool>();

  final MidiCommand _command;
  final bool ownsCommand;

  /// Fills [MidiDeviceInfo.hardware] from the platform; asked once per device id.
  final Future<String?> Function(MidiDeviceInfo device)? describe;
  final _described = <String, String?>{};
  final TargetPlatform _platform;
  MachTimebase? _mach;
  StreamSubscription<MidiPacket>? _packetSub;
  StreamSubscription<MidiSetupChange>? _setupSub;
  final _setup = StreamController<void>.broadcast();
  final _packets = StreamController<MidiRawPacket>.broadcast();
  final _disconnects = StreamController<String>.broadcast();
  final _devices = <String, MidiDevice>{};
  final _watches = <String, StreamSubscription<MidiConnectionState>>{};

  @override
  MidiTiming timingFor(MidiLink link) =>
      MonotonicClock.isNative ? MidiTiming.forPlatform(_platform, link, mach: _mach) : MidiTiming.untimed;

  @override
  Stream<void> get setupChanges => _setup.stream;

  @override
  Stream<MidiRawPacket> get packets => _packets.stream;

  @override
  Stream<String> get disconnects => _disconnects.stream;

  void _onPacket(MidiPacket p) {
    _packets.add(MidiRawPacket(p.device.id, p.data, p.timestamp));
  }

  static MidiLink _link(MidiDeviceType type) => switch (type) {
    MidiDeviceType.ble => MidiLink.ble,
    MidiDeviceType.network => MidiLink.network,
    MidiDeviceType.virtual || MidiDeviceType.ownVirtual => MidiLink.virtual,
    MidiDeviceType.serial || MidiDeviceType.unknown => MidiLink.usb,
  };

  @override
  Future<List<MidiDeviceInfo>> listDevices() async {
    final found = await _command.devices ?? const <MidiDevice>[];
    final out = <MidiDeviceInfo>[];
    for (final d in found) {
      if (d.type == MidiDeviceType.ownVirtual || d.id.isEmpty) continue;
      _devices[d.id] = d;
      // A device's input ports are where the app sends; BLE lists none before connecting.
      final portsUnknown = d.inputPorts.isEmpty && d.outputPorts.isEmpty;
      final info = MidiDeviceInfo(
        id: d.id,
        name: d.name,
        link: _link(d.type),
        hasInput: portsUnknown || d.outputPorts.isNotEmpty,
        hasOutput: portsUnknown || d.inputPorts.isNotEmpty,
      );
      final describe = this.describe;
      if (describe != null && !_described.containsKey(d.id)) {
        try {
          _described[d.id] = await describe(info);
        } on Object {
          _described[d.id] = null;
        }
      }
      out.add(info.copyWith(hardware: _described[d.id]));
    }
    _described.removeWhere((id, _) => !_devices.containsKey(id) || !found.any((d) => d.id == id));
    return out;
  }

  @override
  Future<MidiBleStatus> startBle() async {
    try {
      await _command.startBluetooth();
      await _command.waitUntilBluetoothIsInitialized().timeout(const Duration(seconds: 5));
      switch (_command.bluetoothState) {
        case BluetoothState.poweredOn:
          await _command.startScanningForBluetoothDevices();
          return MidiBleStatus.scanning;
        case BluetoothState.poweredOff:
          return MidiBleStatus.off;
        case BluetoothState.unauthorized:
          return MidiBleStatus.unauthorized;
        case BluetoothState.resetting:
        case BluetoothState.unknown:
        case BluetoothState.unsupported:
        case BluetoothState.other:
          return MidiBleStatus.unavailable;
      }
    } on Object {
      return MidiBleStatus.unavailable;
    }
  }

  @override
  Future<void> stopBle() async {
    try {
      _command.stopScanningForBluetoothDevices();
    } on Object {
      // BLE was never available.
    }
  }

  @override
  Future<void> connect(MidiDeviceInfo device) async {
    final d = _devices[device.id];
    if (d == null) throw StateError('Unknown MIDI device ${device.id}; list devices first');
    await _command.connectToDevice(d);
    await _watches.remove(d.id)?.cancel();
    _watches[d.id] = d.onConnectionStateChanged.listen((state) {
      if (state != MidiConnectionState.disconnected) return;
      unawaited(_watches.remove(d.id)?.cancel());
      _disconnects.add(d.id);
    });
  }

  @override
  Future<void> disconnect(MidiDeviceInfo device) async {
    await _watches.remove(device.id)?.cancel();
    final d = _devices[device.id];
    if (d != null) _command.disconnectDevice(d);
  }

  @override
  void send(String deviceId, Uint8List bytes, {int? timestamp}) {
    _command.sendData(bytes, deviceId: deviceId, timestamp: timestamp);
  }

  @override
  Future<void> dispose() async {
    for (final id in _watches.keys.toList()) {
      await _watches.remove(id)?.cancel();
      final d = _devices[id];
      if (d != null) _command.disconnectDevice(d);
    }
    await _packetSub?.cancel();
    await _setupSub?.cancel();
    if (ownsCommand) _command.dispose();
    await _setup.close();
    await _packets.close();
    await _disconnects.close();
  }
}
