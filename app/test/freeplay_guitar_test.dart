import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:midi_io/midi_io.dart';
import 'package:midi_io/testing.dart';
import 'package:sonivella/data/db.dart';
import 'package:sonivella/screens/freeplay_screen.dart';
import 'package:sonivella/state/providers.dart';
import 'package:sonivella/state/services.dart';
import 'package:sonivella/views/fretboard_view.dart';
import 'package:sonivella/views/keyboard.dart';
import 'package:score_model/score_model.dart';

class _Sink extends NullSink {
  final events = <String>[];
  @override
  void scheduleNoteOn(int pitch, int velocity, Timestamp at, {int channel = 0}) => events.add('on $pitch');
  @override
  void scheduleNoteOff(int pitch, Timestamp at, {int channel = 0}) => events.add('off $pitch');
}

class _FakeAudio extends AudioService {
  _FakeAudio(super.ref, this.clock, this.sink);
  final ManualClock clock;
  final _Sink sink;
  @override
  Future<(MasterClock, SoundSink)> speaker() async => (clock, sink);
}

void main() {
  testWidgets('free play on guitar shows the neck, and a string rings until it is played again', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final sink = _Sink();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          storageDirProvider.overrideWithValue(Directory.systemTemp),
          audioServiceProvider.overrideWith((ref) => _FakeAudio(ref, ManualClock(const Timestamp(1000000)), sink)),
          activeInstrumentProvider.overrideWith((ref) async => Profiles.guitar()),
          midiServiceProvider.overrideWith((ref) {
            final clock = ManualClock(const Timestamp(1000000));
            return MidiService(
              clock: clock,
              backend: FakeMidiBackend(clock: clock),
            );
          }),
        ],
        child: const MaterialApp(home: FreeplayScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(KeyboardView), findsNothing);
    expect(find.byKey(const Key('pedal')), findsNothing);
    final box = tester.getRect(find.byType(FretboardView));
    final neck = FretboardPainter.neckRect(box.size);
    final layout = FretboardLayout(lastFret: 12);
    Offset at(int s, int f) =>
        box.topLeft +
        Offset(neck.left + layout.cell(f).centre * neck.width, neck.top + layout.stringY(s) * neck.height);
    await tester.tapAt(at(5, 3));
    await tester.pump();
    expect(sink.events, ['on 48'], reason: 'A string, third fret, keeps ringing after the tap');
    await tester.tapAt(at(5, 5));
    await tester.pump();
    expect(sink.events, ['on 48', 'off 48', 'on 50']);
  });

  testWidgets('a plucked string stops showing as held, and a MIDI note at its pitch pairs with it', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final sink = _Sink();
    final clock = ManualClock(const Timestamp(1000000));
    const device = MidiDeviceInfo(id: 'g', name: 'Guitar pickup', link: MidiLink.usb, hasOutput: false);
    final backend = FakeMidiBackend(clock: clock, devices: [device]);
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        storageDirProvider.overrideWithValue(Directory.systemTemp),
        audioServiceProvider.overrideWith((ref) => _FakeAudio(ref, clock, sink)),
        activeInstrumentProvider.overrideWith((ref) async => Profiles.guitar()),
        midiServiceProvider.overrideWith((ref) => MidiService(clock: clock, backend: backend)),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: FreeplayScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await db.putSetting('ownSound:Guitar pickup', 'false');
      await container.read(midiProvider.notifier).connect(device);
    });
    await tester.pump();
    final box = tester.getRect(find.byType(FretboardView));
    final neck = FretboardPainter.neckRect(box.size);
    final layout = FretboardLayout(lastFret: 12);
    await tester.tapAt(
      box.topLeft + Offset(neck.left + layout.cell(0).centre * neck.width, neck.top + layout.stringY(1) * neck.height),
    );
    await tester.pump();
    expect(find.text('E4'), findsWidgets, reason: 'shown while it rings');
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('E4'), findsNothing, reason: 'a let-ring string is not held');

    backend.inject('g', [0x90, 64, 100]);
    backend.inject('g', [0x80, 64, 0]);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(sink.events, [
      'on 64',
      'off 64',
      'on 64',
    ], reason: 'the open string still rings, so the MIDI release keeps it');
    await tester.tapAt(
      box.topLeft + Offset(neck.left + layout.cell(3).centre * neck.width, neck.top + layout.stringY(1) * neck.height),
    );
    await tester.pump();
    expect(sink.events.sublist(3), ['off 64', 'on 67'], reason: 'moving the string ends its note');
  });

  testWidgets('a string still ringing after its highlight fades keeps pairing with the same pitch', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final sink = _Sink();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          storageDirProvider.overrideWithValue(Directory.systemTemp),
          audioServiceProvider.overrideWith((ref) => _FakeAudio(ref, ManualClock(const Timestamp(1000000)), sink)),
          activeInstrumentProvider.overrideWith((ref) async => Profiles.guitar()),
          midiServiceProvider.overrideWith((ref) {
            final clock = ManualClock(const Timestamp(1000000));
            return MidiService(
              clock: clock,
              backend: FakeMidiBackend(clock: clock),
            );
          }),
        ],
        child: const MaterialApp(home: FreeplayScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final box = tester.getRect(find.byType(FretboardView));
    final neck = FretboardPainter.neckRect(box.size);
    final layout = FretboardLayout(lastFret: 12);
    Offset at(int s, int f) =>
        box.topLeft +
        Offset(neck.left + layout.cell(f).centre * neck.width, neck.top + layout.stringY(s) * neck.height);
    await tester.tapAt(at(1, 0));
    await tester.pump(const Duration(seconds: 3));
    await tester.tapAt(at(2, 5));
    await tester.pump();
    expect(sink.events, ['on 64', 'off 64', 'on 64'], reason: 'the second E4 re-strikes the ringing one');
    sink.events.clear();
    await tester.tapAt(at(1, 3));
    await tester.pump();
    expect(sink.events, ['on 67'], reason: 'string 2 still rings E4');
  });

  testWidgets('a string moving off a pitch does not cut another string ringing it', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final sink = _Sink();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          storageDirProvider.overrideWithValue(Directory.systemTemp),
          audioServiceProvider.overrideWith((ref) => _FakeAudio(ref, ManualClock(const Timestamp(1000000)), sink)),
          activeInstrumentProvider.overrideWith((ref) async => Profiles.guitar()),
          midiServiceProvider.overrideWith((ref) {
            final clock = ManualClock(const Timestamp(1000000));
            return MidiService(
              clock: clock,
              backend: FakeMidiBackend(clock: clock),
            );
          }),
        ],
        child: const MaterialApp(home: FreeplayScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final box = tester.getRect(find.byType(FretboardView));
    final neck = FretboardPainter.neckRect(box.size);
    final layout = FretboardLayout(lastFret: 12);
    Offset at(int s, int f) =>
        box.topLeft +
        Offset(neck.left + layout.cell(f).centre * neck.width, neck.top + layout.stringY(s) * neck.height);
    await tester.tapAt(at(2, 5));
    await tester.pump();
    await tester.tapAt(at(1, 0));
    await tester.pump();
    sink.events.clear();
    await tester.tapAt(at(2, 7));
    await tester.pump();
    expect(sink.events, ['on 66'], reason: 'the open high E still rings E4');
    expect(find.textContaining('E4'), findsWidgets);
  });

  testWidgets('a MIDI note at a ringing pitch does not cut the pluck when released', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final sink = _Sink();
    final clock = ManualClock(const Timestamp(1000000));
    const device = MidiDeviceInfo(id: 'g', name: 'Guitar pickup', link: MidiLink.usb, hasOutput: false);
    final backend = FakeMidiBackend(clock: clock, devices: [device]);
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        storageDirProvider.overrideWithValue(Directory.systemTemp),
        audioServiceProvider.overrideWith((ref) => _FakeAudio(ref, clock, sink)),
        activeInstrumentProvider.overrideWith((ref) async => Profiles.guitar()),
        midiServiceProvider.overrideWith((ref) => MidiService(clock: clock, backend: backend)),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: FreeplayScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await db.putSetting('ownSound:Guitar pickup', 'false');
      await container.read(midiProvider.notifier).connect(device);
    });
    await tester.pump();
    final box = tester.getRect(find.byType(FretboardView));
    final neck = FretboardPainter.neckRect(box.size);
    final layout = FretboardLayout(lastFret: 12);
    await tester.tapAt(
      box.topLeft + Offset(neck.left + layout.cell(2).centre * neck.width, neck.top + layout.stringY(3) * neck.height),
    );
    await tester.pump();
    backend.inject('g', [0x90, 57, 100]);
    backend.inject('g', [0x80, 57, 0]);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(sink.events.last, 'on 57', reason: 'the plucked A3 keeps ringing');
    await tester.pump(const Duration(seconds: 3));
  });
}
