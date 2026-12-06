import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:score_model/score_model.dart';

import 'backend.dart';
import 'bytes.dart';
import 'devices.dart';
import 'flutter_backend.dart';
import 'loop_guard.dart';
import 'scheduler.dart';
import 'timing.dart';

part 'connection.dart';

/// Discovers USB and BLE MIDI devices and opens connections to them (7.2).
class MidiService {
  MidiService({required this.clock, MidiBackend? backend, this.probeTimeout = const Duration(milliseconds: 300)})
    : _backend = backend ?? FlutterMidiBackend() {
    _subs.add(_backend.setupChanges.listen((_) => unawaited(refresh())));
    _subs.add(_backend.packets.listen(_onPacket));
    _subs.add(_backend.disconnects.listen(_onDisconnect));
  }

  final MasterClock clock;

  /// How long [connect] waits for the echo probe to come back.
  final Duration probeTimeout;

  final MidiBackend _backend;
  final _subs = <StreamSubscription<Object?>>[];
  final _connections = <String, MidiConnection>{};
  final _devicesCtrl = StreamController<List<MidiDeviceInfo>>.broadcast();
  final _bleCtrl = StreamController<MidiBleStatus>.broadcast();
  List<MidiDeviceInfo> _devices = const [];
  MidiBleStatus _ble = MidiBleStatus.idle;
  var _disposed = false;

  /// The current device list on listen, then every change.
  Stream<List<MidiDeviceInfo>> get devices => Stream.multi((c) {
    c.add(_devices);
    final sub = _devicesCtrl.stream.listen(c.add, onError: c.addError, onDone: c.close);
    c.onCancel = sub.cancel;
  });

  List<MidiDeviceInfo> get currentDevices => _devices;

  MidiBleStatus get bleStatus => _ble;
  Stream<MidiBleStatus> get bleStatusChanges => _bleCtrl.stream;

  Iterable<MidiConnection> get connections => _connections.values;

  Future<void> refresh() async {
    if (_disposed) return;
    final list = await _backend.listDevices();
    if (_disposed || listEquals(list, _devices)) return;
    _devices = List.unmodifiable(list);
    _devicesCtrl.add(_devices);
  }

  Future<void> startScan({bool ble = true}) async {
    await refresh();
    if (!ble || _ble == MidiBleStatus.scanning || _disposed) return;
    _setBle(await _backend.startBle());
    await refresh();
  }

  Future<void> stopScan() async {
    if (_ble != MidiBleStatus.scanning) return;
    await _backend.stopBle();
    _setBle(MidiBleStatus.idle);
  }

  void _setBle(MidiBleStatus s) {
    if (s == _ble) return;
    _ble = s;
    if (!_disposed) _bleCtrl.add(s);
  }

  /// Opens [d]. Input and output work independently: pass `input: false` to
  /// drive key lights only, or `output: false` to listen only. When both are
  /// open the echo probe runs before this completes.
  Future<MidiConnection> connect(MidiDeviceInfo d, {bool input = true, bool output = true}) async {
    if (_disposed) throw StateError('MidiService disposed');
    final existing = _connections[d.id];
    if (existing != null && existing.isOpen) return existing;
    await _backend.connect(d);
    final c = MidiConnection._(
      this,
      d,
      _backend.timingFor(d.link),
      input: input && d.hasInput,
      output: output && d.hasOutput,
    );
    _connections[d.id] = c;
    if (c._input && c._output) await c._probe(probeTimeout);
    return c;
  }

  void _onPacket(MidiRawPacket p) {
    _connections[p.deviceId]?._receive(p.bytes, p.timestamp, clock.now());
  }

  void _onDisconnect(String id) {
    _connections.remove(id)?._finish();
    unawaited(refresh());
  }

  Future<void> dispose() async {
    if (_disposed) return;
    for (final c in _connections.values.toList()) {
      await c.close();
    }
    await stopScan();
    _disposed = true;
    for (final s in _subs) {
      await s.cancel();
    }
    await _backend.dispose();
    await _devicesCtrl.close();
    await _bleCtrl.close();
  }
}
