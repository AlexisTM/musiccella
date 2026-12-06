import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midi_io/midi_io.dart';

import 'support.dart';

void main() {
  const ms = Duration(milliseconds: 1);
  const casio = KeyLightProfile(
    id: 'custom-lk',
    label: 'LK lights',
    deviceNames: ['CASIO USB'],
    channel: 3,
    message: KeyLightMessage.noteOn,
    velocity: 127,
    requiresLocalControlOff: true,
    audible: false,
  );

  test('profile JSON round trip', () {
    expect(KeyLightProfile.fromJson(casio.toJson()), casio);
    final pressure = casio.copyWith(message: KeyLightMessage.polyPressure, deviceNames: ['A', 'B']);
    expect(KeyLightProfile.fromJson(pressure.toJson()), pressure);
  });

  test('fromJson rejects bad values', () {
    expect(() => KeyLightProfile.fromJson({...casio.toJson(), 'channel': 16}), throwsFormatException);
    expect(() => KeyLightProfile.fromJson({...casio.toJson(), 'velocity': 0}), throwsFormatException);
    expect(() => KeyLightProfile.fromJson({...casio.toJson(), 'message': 'sysex'}), throwsFormatException);
    expect(
      () => KeyLightProfile.fromJson({
        ...casio.toJson(),
        'deviceNames': [1],
      }),
      throwsFormatException,
    );
  });

  test('match by device name, user profiles first', () {
    expect(KeyLightProfiles.match('casio usb-midi', custom: [casio]), casio);
    final other = casio.copyWith(id: 'other');
    expect(KeyLightProfiles.match('CASIO USB-MIDI', custom: [other, casio])?.id, 'other');
    expect(KeyLightProfiles.match('Some Synth', custom: [casio]), isNull);
    expect(KeyLightProfiles.match('CASIO USB-MIDI'), isNull, reason: 'no brand ships unverified');
  });

  test('builtIn is the generic audible note-on profile', () {
    final g = KeyLightProfiles.builtIn.single;
    expect(g.id, KeyLightProfiles.genericId);
    expect((g.message, g.audible), (KeyLightMessage.noteOn, true));
    expect(g.deviceNames, isEmpty);
    expect(KeyLightProfiles.generic(channel: 4).onMessage(60), [0x94, 60, 1]);
  });

  test('draft validation and build', () {
    final draft = KeyLightProfileDraft.forDevice('My Keys');
    expect(draft.validate(), isEmpty);
    expect(draft.build().deviceNames, ['My Keys']);
    expect(draft.build().id, 'custom-my-keys');

    final bad = draft.copyWith(label: ' ', channel: 16, velocity: 0, deviceNames: ['']);
    expect(bad.validate(), [
      KeyLightDraftIssue.labelEmpty,
      KeyLightDraftIssue.deviceNameBlank,
      KeyLightDraftIssue.channelOutOfRange,
      KeyLightDraftIssue.velocityOutOfRange,
    ]);
    expect(bad.isValid, isFalse);
    expect(bad.build, throwsStateError);

    expect(draft.validate(keyboardChannel: 0), [KeyLightDraftIssue.sameChannelAsKeyboard]);
    expect(draft.isValid, isTrue);
    expect(KeyLightProfileDraft.fromProfile(casio).build(), casio);
  });

  test('driver lights, relights after a dark gap and clears', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect();
      final driver = KeyLightDriver(c, casio.copyWith(requiresLocalControlOff: false));
      expect(driver.audible, isFalse);
      final t = rig.now;
      driver.lightOn(60, 'upper', t);
      driver.lightOn(60, 'upper', t + ms * 100);
      driver.lightOn(62, 'lower', t + ms * 300);
      fa.elapse(ms * 200);
      driver.allOff();
      fa.elapse(ms * 200);
      final sent = rig.sentAfterProbe();
      expect(sent.map((s) => s.bytes), [
        [0x93, 60, 127],
        [0x83, 60, 0],
        [0x93, 60, 127],
        [0x83, 60, 0],
        [0x83, 62, 0],
      ]);
      expect(sent.map((s) => s.sentAt), [t, t + ms * 100, t + ms * 180, t + ms * 200, t + ms * 200]);
      expect(driver.lit, isEmpty);
    });
  });

  test('driver turns local control off and restores it', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect();
      final driver = KeyLightDriver(c, casio);
      expect(rig.sentAfterProbe().map((s) => s.bytes), [
        for (var ch = 0; ch < 16; ch++) [0xB0 | ch, 122, 0],
      ]);
      driver.lightOn(60, 'upper', rig.now);
      driver.lightOff(60, rig.now);
      driver.dispose();
      final tail = rig.sentAfterProbe().skip(18).map((s) => s.bytes).toList();
      expect(tail.skip(tail.length - 16), [
        for (var ch = 0; ch < 16; ch++) [0xB0 | ch, 122, 127],
      ]);
    });
  });

  test('poly pressure profiles light with pressure and clear with zero', () {
    final p = casio.copyWith(message: KeyLightMessage.polyPressure, velocity: 64);
    expect(p.onMessage(60), [0xA3, 60, 64]);
    expect(p.offMessage(60), [0xA3, 60, 0]);
  });

  test('cancelling scheduled light changes keeps the driver in step with the keys', () {
    fakeAsync((fa) {
      final rig = Rig(fa);
      final c = rig.connect();
      final driver = KeyLightDriver(c, casio.copyWith(requiresLocalControlOff: false));
      final t = rig.now;
      driver.lightOn(60, 'upper', t);
      driver.lightOff(60, t + ms * 300);
      driver.lightOn(62, 'upper', t + ms * 250);
      fa.elapse(ms * 100);
      driver.cancelScheduledAfter(t + ms * 100);
      expect(driver.lit, {60});
      driver.lightOff(60, t + ms * 500);
      fa.elapse(ms * 600);
      final sent = rig.sentAfterProbe();
      expect(sent.map((s) => s.bytes), [
        [0x93, 60, 127],
        [0x83, 60, 0],
      ]);
      expect(sent.map((s) => s.sentAt), [t, t + ms * 500]);
      expect(driver.lit, isEmpty);
    });
  });
}
