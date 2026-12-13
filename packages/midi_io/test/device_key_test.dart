import 'package:flutter_test/flutter_test.dart';
import 'package:midi_io/midi_io.dart';

void main() {
  test('a device is known by its name, and by where and what it is when that is known', () {
    const plain = MidiDeviceInfo(id: 'a', name: 'MIDI KEYBOARD', link: MidiLink.usb);
    const located = MidiDeviceInfo(id: 'b', name: 'MIDI KEYBOARD', link: MidiLink.usb, hardware: 'usb:04d9:b574@1-5');
    const moved = MidiDeviceInfo(id: 'c', name: 'MIDI KEYBOARD', link: MidiLink.usb, hardware: 'usb:04d9:b574@1-6');
    expect(plain.key, 'MIDI KEYBOARD');
    expect(located.key, 'MIDI KEYBOARD @ usb:04d9:b574@1-5');
    expect(located.key, isNot(moved.key));
    expect(located, isNot(plain.copyWith(id: 'b')));
    expect(plain.copyWith(id: 'b', hardware: 'usb:04d9:b574@1-5'), located);
  });
}
