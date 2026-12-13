import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midi_io/midi_io.dart';
import 'package:midi_io/testing.dart';
import 'package:score_model/score_model.dart';
import 'package:sonivella/data/db.dart';
import 'package:sonivella/state/providers.dart';
import 'package:sonivella/state/services.dart';
import 'package:sonivella/views/midi_plug_offer.dart';

void main() {
  testWidgets('a plugged-in keyboard shows a bar whose Connect connects it', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final clock = ManualClock(const Timestamp(1000000));
    const kbd = MidiDeviceInfo(id: 'k', name: 'MIDI KEYBOARD', link: MidiLink.usb);
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        storageDirProvider.overrideWithValue(Directory.systemTemp),
        midiServiceProvider.overrideWith(
          (ref) => MidiService(
            clock: clock,
            backend: FakeMidiBackend(clock: clock, devices: [kbd]),
            probeTimeout: Duration.zero,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (context, child) => MidiPlugOffer(child: child!),
          home: const Scaffold(body: Text('home')),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(find.text('MIDI KEYBOARD plugged in'), findsOneWidget);
    expect(find.text('home'), findsOneWidget);
    await tester.tap(find.text('Connect'));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(container.read(midiProvider).connection?.device.name, 'MIDI KEYBOARD');
    expect(find.text('MIDI KEYBOARD plugged in'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
