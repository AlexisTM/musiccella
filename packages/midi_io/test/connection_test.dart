import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midi_io/midi_io.dart';
import 'package:score_model/score_model.dart';

import 'support.dart';

void main() {
  test('sustain pedal is tracked and pedals reach the control stream', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect();
      final controls = <ControlInput>[];
      c.controls.listen(controls.add);
      rig.inject([0xB0, 64, 127]);
      expect(c.sustain, isTrue);
      rig.inject([0xB0, 1, 50]);
      rig.inject([0xB0, 64, 0]);
      expect(c.sustain, isFalse);
      expect(controls.map((e) => (e.controller, e.value)), [(64, 127), (64, 0)]);
      expect(controls.first.source, 'midi:usb-1');
    });
  });

  test('note on, note off and velocity zero', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect();
      final notes = rig.notesOf(c);
      rig.inject([0x90, 60, 99]);
      rig.inject([0x90, 60, 0]);
      rig.inject([0x80, 62, 40]);
      expect(notes.map((n) => (n.pitch, n.on, n.velocity)), [(60, true, 99), (60, false, 0), (62, false, 40)]);
      expect(notes.first.source, c.sourceId);
    });
  });

  test('transmit channel follows the channel with most notes', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect();
      expect(c.transmitChannel, isNull);
      rig.inject([0xB3, 64, 0]);
      expect(c.transmitChannel, 3);
      rig.inject([0x92, 60, 80]);
      rig.inject([0x92, 62, 80]);
      expect(c.transmitChannel, 2);
      expect(c.transmitChannels, {2, 3});
    });
  });

  test('devices stream, connect and unplug', () {
    fakeAsync((fa) {
      final rig = Rig(fa, devices: [usbPiano]);
      final lists = <List<MidiDeviceInfo>>[];
      rig.service.devices.listen(lists.add);
      rig.service.startScan();
      fa.flushMicrotasks();
      expect(lists.last, [usbPiano]);
      expect(rig.service.bleStatus, MidiBleStatus.scanning);

      final c = rig.connect();
      var done = false;
      c.done.then((_) => done = true);
      rig.backend.unplug('usb-1');
      fa.flushMicrotasks();
      expect(c.isOpen, isFalse);
      expect(done, isTrue);
      expect(lists.last, isEmpty);
    });
  });

  test('a device gone from the list closes its connection, even if the backend never reports the unplug', () {
    fakeAsync((fa) {
      final rig = Rig(fa, devices: [usbPiano]);
      rig.service.refresh();
      fa.flushMicrotasks();
      final c = rig.connect();
      var done = false;
      c.done.then((_) => done = true);
      rig.backend.devices.clear();
      rig.service.refresh();
      fa.flushMicrotasks();
      expect(c.isOpen, isFalse);
      expect(done, isTrue);
      expect(rig.service.connections, isEmpty);
    });
  });

  test('an output-only connection sends but does not probe', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect(usbPiano, false);
      expect(rig.backend.sentTo('usb-1'), isEmpty);
      c.send([0x91, 60, 1]);
      expect(rig.backend.sentTo('usb-1').single.bytes, [0x91, 60, 1]);
    });
  });

  test('local control off is restored on close', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect();
      c.setLocalControl(false);
      expect(rig.sentAfterProbe().map((s) => s.bytes), [
        for (var ch = 0; ch < 16; ch++) [0xB0 | ch, 122, 0],
      ]);
      c.close();
      fa.flushMicrotasks();
      final restore = rig.sentAfterProbe().skip(16).map((s) => s.bytes);
      expect(restore, [
        for (var ch = 0; ch < 16; ch++) [0xB0 | ch, 122, 127],
      ]);
      expect(rig.backend.connected, isEmpty);
    });
  });

  test('split resolves running status and keeps SysEx whole', () {
    expect(MidiBytes.split([0x90, 60, 100, 62, 100, 0xF8, 0xF0, 1, 2, 0xF7, 0xB0, 64]), [
      [0x90, 60, 100],
      [0x90, 62, 100],
      [0xF8],
      [0xF0, 1, 2, 0xF7],
    ]);
  });
}
