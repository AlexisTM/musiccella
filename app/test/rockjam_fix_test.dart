import 'dart:async';

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midi_io/midi_io.dart';
import 'package:midi_io/testing.dart';
import 'package:score_model/score_model.dart';
import 'package:sonivella/data/db.dart';
import 'package:sonivella/platform/usb_reset.dart';
import 'package:sonivella/state/providers.dart';
import 'package:sonivella/state/services.dart';
import 'package:sonivella/views/keyboard_glitch_banner.dart';

const _kbd = MidiDeviceInfo(id: 'k', name: 'MIDI KEYBOARD', link: MidiLink.usb);

void main() {
  late AppDatabase db;
  late FakeMidiBackend backend;
  late ManualClock clock;
  final resets = <String>[];
  final resetGate = Completer<void>();

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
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
        usbResetProvider.overrideWithValue((d, progress) async {
          resets.add(d.name);
          progress(1, 8);
          await resetGate.future;
          return 'Reset sent to ${d.name}.';
        }),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('the fix is off by default and, once on, stays on for that keyboard', () async {
    final c = app();
    await c.read(midiProvider.notifier).connect(_kbd);
    expect(c.read(midiProvider).rockjamFix, isFalse);
    expect(c.read(midiProvider).connection!.rockjamGuard, isFalse);
    await c.read(midiProvider.notifier).setRockjamFix(true);
    expect(c.read(midiProvider).connection!.rockjamGuard, isTrue);
    await c.read(midiProvider.notifier).disconnect();
    await c.read(midiProvider.notifier).connect(_kbd);
    expect(c.read(midiProvider).rockjamFix, isTrue);
    expect(c.read(midiProvider).connection!.rockjamGuard, isTrue);
  });

  testWidgets('a glitch releases held keys and asks for C2 or a replug until a clean press', (tester) async {
    final c = app();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          builder: (context, child) => KeyboardGlitchBanner(child: child!),
          home: const Scaffold(body: Text('home')),
        ),
      ),
    );
    await tester.runAsync(() async {
      await c.read(midiProvider.notifier).connect(_kbd);
      await c.read(midiProvider.notifier).setRockjamFix(true);
    });
    await tester.pump();
    final notes = <(int?, bool)>[];
    final sub = c.read(midiProvider).connection!.notes.listen((n) => notes.add((n.pitch, n.on)));
    addTearDown(sub.cancel);
    expect(find.textContaining('Press C2'), findsNothing);
    Future<void> send(List<int> bytes) async {
      await tester.runAsync(() async {
        backend.inject('k', bytes);
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pump();
    }

    await send([0x90, 60, 127]);
    await send([0x90, 64, 127]);
    await send([0x90, 72, 60]);
    await send([0x90, 127, 72]);
    expect(notes, [
      (60, true),
      (64, true),
      (60, false),
      (64, false),
    ], reason: 'held keys released, glitch notes dropped');
    expect(find.textContaining('Press C2'), findsOneWidget);
    expect(find.textContaining('unplug it and plug it back'), findsOneWidget);
    expect(
      find.text(
        'The Rockjam MIDI pianos break if a key was pressed before being connected through USB '
        'or if the connection is unstable.',
      ),
      findsOneWidget,
    );
    expect(find.text('home'), findsOneWidget);
    await tester.tap(find.byKey(const Key('resetKeyboard')));
    await tester.pump();
    expect(resets, ['MIDI KEYBOARD']);
    expect(find.text('Resetting, try 1 of 8'), findsOneWidget, reason: 'something visibly happens');
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    resetGate.complete();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    expect(find.text('Reset sent to MIDI KEYBOARD.'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await send([0x90, 53, 127]);
    expect(
      find.textContaining('Press C2'),
      findsOneWidget,
      reason: 'a velocity 127 inside the garble is not a recovery',
    );
    await send([0x90, 36, 127]);
    await send([0x80, 36, 0]);
    expect(find.textContaining('Press C2'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
