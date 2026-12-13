import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midi_io/midi_io.dart';
import 'package:midi_io/testing.dart';
import 'package:score_model/score_model.dart';
import 'package:sonivella/data/db.dart';
import 'package:sonivella/data/repositories.dart';
import 'package:sonivella/state/providers.dart';
import 'package:sonivella/state/services.dart';
import 'package:sonivella/views/keyboard_range_offer.dart';

const _kbd = MidiDeviceInfo(id: 'k', name: 'MIDI KEYBOARD', link: MidiLink.usb);

void main() {
  Future<(ProviderContainer, FakeMidiBackend, AppDatabase)> open(WidgetTester tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.runAsync(() => db.putSetting('instrument', 'piano'));
    final clock = ManualClock(const Timestamp(1000000));
    final backend = FakeMidiBackend(clock: clock, devices: [_kbd]);
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        storageDirProvider.overrideWithValue(Directory.systemTemp),
        midiServiceProvider.overrideWith(
          (ref) => MidiService(clock: clock, backend: backend, probeTimeout: Duration.zero),
        ),
      ],
    );
    addTearDown(container.dispose);
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorKey: nav,
          builder: (context, child) => KeyboardRangeOffer(navigator: nav, child: child!),
          home: const Scaffold(),
        ),
      ),
    );
    return (container, backend, db);
  }

  Future<void> press(WidgetTester tester, FakeMidiBackend backend, int pitch) async {
    await tester.runAsync(() async {
      backend.inject('k', [0x90, pitch, 100]);
      backend.inject('k', [0x80, pitch, 0]);
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
  }

  testWidgets('a keyboard connected for the first time is offered a measure, which saves its range', (tester) async {
    final (container, backend, db) = await open(tester);
    await tester.runAsync(() => container.read(midiProvider.notifier).connect(_kbd));
    await tester.pumpAndSettle();
    expect(find.text('Press the lowest key'), findsOneWidget);
    await press(tester, backend, 36);
    expect(find.text('Now press the highest key'), findsOneWidget);
    await press(tester, backend, 96);
    expect(find.byType(Dialog), findsNothing);
    final saved = await tester.runAsync(() => InstrumentRepository(db).forDevice('MIDI KEYBOARD'));
    expect(saved?.range, const PitchRange(36, 96));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('skipping counts it as 88 keys, and it is not offered again for that keyboard', (tester) async {
    final (container, _, db) = await open(tester);
    await tester.runAsync(() => container.read(midiProvider.notifier).connect(_kbd));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip (88 keys)'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    final saved = await tester.runAsync(() => InstrumentRepository(db).forDevice('MIDI KEYBOARD'));
    expect(saved?.range, const PitchRange(21, 108));
    await tester.runAsync(() async {
      await container.read(midiProvider.notifier).disconnect();
      await container.read(midiProvider.notifier).connect(_kbd);
    });
    await tester.pumpAndSettle();
    expect(find.text('Press the lowest key'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
