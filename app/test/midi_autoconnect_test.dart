import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:midi_io/midi_io.dart';
import 'package:midi_io/testing.dart';
import 'package:score_model/score_model.dart';
import 'package:sonivella/data/db.dart';
import 'package:sonivella/data/repositories.dart';
import 'package:sonivella/state/providers.dart';
import 'package:sonivella/state/services.dart';

const _kbd = MidiDeviceInfo(id: 'k', name: 'MIDI KEYBOARD', link: MidiLink.usb);

void main() {
  late AppDatabase db;
  late FakeMidiBackend backend;
  late ManualClock clock;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.putSetting('instrument', 'piano');
    clock = ManualClock(const Timestamp(1000000));
    backend = FakeMidiBackend(clock: clock, devices: [_kbd]);
  });
  tearDown(() => db.close());

  ProviderContainer app() {
    final c = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        storageDirProvider.overrideWithValue(Directory.systemTemp),
        midiServiceProvider.overrideWith(
          (ref) => MidiService(clock: clock, backend: backend, probeTimeout: Duration.zero),
        ),
      ],
    );
    addTearDown(c.dispose);
    c.listen(midiProvider, (_, _) {});
    return c;
  }

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 50));

  test('a keyboard never connected is not connected by itself', () async {
    final c = app();
    await settle();
    expect(c.read(midiProvider).connection, isNull);
  });

  test('a keyboard connected once connects by itself at the next launch', () async {
    final first = app();
    await first.read(midiProvider.notifier).connect(_kbd);
    first.dispose();
    final c = app();
    await settle();
    expect(c.read(midiProvider).connection?.device.name, 'MIDI KEYBOARD');
  });

  test('unplugged it disconnects, plugged back it reconnects with its saved range', () async {
    final c = app();
    await c.read(midiProvider.notifier).connect(_kbd);
    await InstrumentRepository(db).save('MIDI KEYBOARD', Profiles.piano(const PitchRange(36, 96)));
    backend.unplug('k');
    await settle();
    expect(c.read(midiProvider).connection, isNull);
    backend.plug(_kbd);
    await settle();
    expect(c.read(midiProvider).connection?.device.name, 'MIDI KEYBOARD');
    expect((await c.read(activeInstrumentProvider.future)).range, const PitchRange(36, 96));
  });

  test('a keyboard disconnected by hand stays disconnected until connected again', () async {
    final c = app();
    await c.read(midiProvider.notifier).connect(_kbd);
    await c.read(midiProvider.notifier).disconnect();
    backend.unplug('k');
    await settle();
    backend.plug(_kbd);
    await settle();
    expect(c.read(midiProvider).connection, isNull);
    await c.read(midiProvider.notifier).connect(_kbd);
    backend.unplug('k');
    await settle();
    backend.plug(_kbd);
    await settle();
    expect(c.read(midiProvider).connection, isNotNull);
  });

  test('the first connection of a keyboard offers to measure it, once', () async {
    final c = app();
    await c.read(midiProvider.notifier).connect(_kbd);
    expect(c.read(midiProvider).offerRange, isTrue);
    await c.read(midiProvider.notifier).rangeOffered();
    expect(c.read(midiProvider).offerRange, isFalse);
    await c.read(midiProvider.notifier).disconnect();
    await c.read(midiProvider.notifier).connect(_kbd);
    expect(c.read(midiProvider).offerRange, isFalse);
  });

  test('a keyboard whose range is saved, or a guitar, is not offered a measure', () async {
    await InstrumentRepository(db).save('MIDI KEYBOARD', Profiles.piano(const PitchRange(36, 96)));
    final c = app();
    await c.read(midiProvider.notifier).connect(_kbd);
    expect(c.read(midiProvider).offerRange, isFalse);
    await db.putSetting('instrument', 'guitar');
    const pickup = MidiDeviceInfo(id: 'g', name: 'Guitar pickup', link: MidiLink.usb);
    backend.plug(pickup);
    await c.read(midiProvider.notifier).connect(pickup);
    expect(c.read(midiProvider).offerRange, isFalse);
  });

  test('an unknown keyboard plugged in is offered, not connected, and the offer connects it', () async {
    final c = app();
    await settle();
    expect(c.read(midiProvider).connection, isNull);
    expect(c.read(midiOfferProvider)?.name, 'MIDI KEYBOARD', reason: 'present at launch, never connected');
    await c.read(midiOfferProvider.notifier).accept();
    expect(c.read(midiProvider).connection?.device.name, 'MIDI KEYBOARD');
    expect(c.read(midiOfferProvider), isNull);
  });

  test('a keyboard disconnected by hand and plugged in again is offered', () async {
    final c = app();
    await c.read(midiProvider.notifier).connect(_kbd);
    await c.read(midiProvider.notifier).disconnect();
    c.read(midiOfferProvider.notifier).dismiss();
    backend.unplug('k');
    await settle();
    backend.plug(_kbd);
    await settle();
    expect(c.read(midiProvider).connection, isNull);
    expect(c.read(midiOfferProvider)?.name, 'MIDI KEYBOARD');
  });

  test('forgetting remembered devices clears their settings, so a replug offers instead of connecting', () async {
    final c = app();
    await c.read(midiProvider.notifier).connect(_kbd);
    await c.read(midiProvider.notifier).setRockjamFix(true);
    await InstrumentRepository(db).save('MIDI KEYBOARD', Profiles.piano(const PitchRange(36, 96)));
    await LatencyRepository(db).put('MIDI KEYBOARD', LatencyDirection.midiOut, const Duration(milliseconds: 9));
    expect(await c.read(midiProvider.notifier).forgetRemembered(), 1);
    expect(c.read(midiProvider).rockjamFix, isFalse);
    expect(await InstrumentRepository(db).forDevice('MIDI KEYBOARD'), isNull);
    expect(await LatencyRepository(db).get('MIDI KEYBOARD', LatencyDirection.midiOut), isNull);
    backend.unplug('k');
    await settle();
    backend.plug(_kbd);
    await settle();
    expect(c.read(midiProvider).connection, isNull);
    expect(c.read(midiOfferProvider)?.name, 'MIDI KEYBOARD');
  });
}
