import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:midi_io/midi_io.dart';
import 'package:sonivella/platform/midi_hardware.dart';

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('midi_hw');
    File('${root.path}/proc/asound/card1/usbid')
      ..createSync(recursive: true)
      ..writeAsStringSync('04d9:b574\n');
    final port = Directory('${root.path}/sys/devices/pci0000:00/usb1/1-5/1-5:1.0')..createSync(recursive: true);
    File('${root.path}/sys/devices/pci0000:00/usb1/1-5/busnum').writeAsStringSync('1\n');
    File('${root.path}/sys/devices/pci0000:00/usb1/1-5/devnum').writeAsStringSync('3\n');
    Directory('${root.path}/sys/class/sound/card1').createSync(recursive: true);
    Link('${root.path}/sys/class/sound/card1/device').createSync(port.path);
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('on Linux an ALSA client names its USB vendor, product and port', () {
    expect(linuxMidiHardware('aseq:20:0', root: root.path), 'usb:04d9:b574@1-5');
  });

  test('on Linux a client with no USB card behind it has no hardware', () {
    expect(linuxMidiHardware('aseq:24:0', root: root.path), isNull);
    expect(linuxMidiHardware('aseq:129:0', root: root.path), isNull);
    expect(linuxMidiHardware('something', root: root.path), isNull);
  });

  test('a Bluetooth device is known by its own address', () async {
    const ble = MidiDeviceInfo(id: 'AA:BB:CC:DD:EE:FF', name: 'BLE Piano', link: MidiLink.ble);
    expect(await describeMidiHardware(ble), 'ble:AA:BB:CC:DD:EE:FF');
  });

  test('on Linux an ALSA client resolves to its USB device node', () {
    expect(linuxUsbNode('aseq:20:0', root: root.path), '/dev/bus/usb/001/003');
    expect(linuxUsbNode('aseq:24:0', root: root.path), isNull);
  });
}
