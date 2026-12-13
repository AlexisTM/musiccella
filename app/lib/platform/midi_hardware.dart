import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:midi_io/midi_io.dart';

const _channel = MethodChannel('piano/device');

/// What and where a MIDI device is, for [MidiDeviceInfo.hardware]: Bluetooth by
/// its own address, USB by vendor:product and, where the platform tells, its port.
Future<String?> describeMidiHardware(MidiDeviceInfo device) async {
  if (device.link == MidiLink.ble) return 'ble:${device.id}';
  if (Platform.isLinux) return linuxMidiHardware(device.id);
  if (Platform.isAndroid || Platform.isIOS) {
    try {
      return await _channel.invokeMethod<String>('midiHardware', device.id);
    } on Object {
      return null;
    }
  }
  return null;
}

/// An ALSA kernel client (`aseq:client:port`) belongs to sound card (client - 16) / 4.
int? _linuxCard(String id) {
  final m = RegExp(r'^aseq:(\d+):\d+$').firstMatch(id);
  if (m == null) return null;
  final client = int.parse(m[1]!);
  if (client < 16 || client >= 80) return null;
  return (client - 16) ~/ 4;
}

/// The card's USB ids and port are in /proc and /sys.
@visibleForTesting
String? linuxMidiHardware(String id, {String root = ''}) {
  final card = _linuxCard(id);
  if (card == null) return null;
  final usbid = File('$root/proc/asound/card$card/usbid');
  if (!usbid.existsSync()) return null;
  final type = usbid.readAsStringSync().trim();
  String? port;
  try {
    final dev = Directory('$root/sys/class/sound/card$card/device').resolveSymbolicLinksSync();
    port = dev.split('/').last.split(':').first;
  } on FileSystemException {
    port = null;
  }
  return 'usb:$type${port == null ? '' : '@$port'}';
}

/// The /dev/bus/usb node of the USB device behind an ALSA client, from the bus and device
/// numbers of the card's interface's parent.
String? linuxUsbNode(String id, {String root = ''}) {
  final card = _linuxCard(id);
  if (card == null) return null;
  try {
    final iface = Directory('$root/sys/class/sound/card$card/device').resolveSymbolicLinksSync();
    final dev = iface.substring(0, iface.lastIndexOf('/'));
    final bus = int.parse(File('$dev/busnum').readAsStringSync().trim());
    final num = int.parse(File('$dev/devnum').readAsStringSync().trim());
    return '/dev/bus/usb/${bus.toString().padLeft(3, '0')}/${num.toString().padLeft(3, '0')}';
  } on Object {
    return null;
  }
}
