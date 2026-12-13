import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midi_io/midi_io.dart';
import 'package:midi_io/testing.dart';
import 'package:sonivella/data/db.dart';
import 'package:sonivella/screens/freeplay_screen.dart';
import 'package:sonivella/state/providers.dart';
import 'package:sonivella/state/services.dart';
import 'package:sonivella/views/keyboard.dart';
import 'package:practice_engine/practice_engine.dart' show NoteNames;
import 'package:score_model/score_model.dart';

class _Sink extends NullSink {
  final events = <String>[];
  @override
  void scheduleNoteOn(int pitch, int velocity, Timestamp at, {int channel = 0}) => events.add('on $pitch');
  @override
  void scheduleNoteOff(int pitch, Timestamp at, {int channel = 0}) => events.add('off $pitch');
  @override
  void scheduleCc(int cc, int value, Timestamp at, {int channel = 0}) => events.add('cc $cc $value');
}

class _FakeAudio extends AudioService {
  _FakeAudio(super.ref, this.clock, this.sink);
  final ManualClock clock;
  final _Sink sink;
  @override
  Future<(MasterClock, SoundSink)> speaker() async => (clock, sink);
}

void main() {
  late _Sink sink;

  Future<void> open(WidgetTester tester, {String? noteSystem}) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    if (noteSystem != null) await tester.runAsync(() => db.putSetting('noteSystem', noteSystem));
    final clock = ManualClock(const Timestamp(1000000));
    sink = _Sink();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          storageDirProvider.overrideWithValue(Directory.systemTemp),
          audioServiceProvider.overrideWith((ref) => _FakeAudio(ref, clock, sink)),
          midiServiceProvider.overrideWith(
            (ref) => MidiService(
              clock: clock,
              backend: FakeMidiBackend(clock: clock),
            ),
          ),
        ],
        child: const MaterialApp(home: FreeplayScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  String held(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('heldNotes'))).textSpan!.toPlainText().trim();

  testWidgets('a touched key sounds, shows its name while held and stops on release', (tester) async {
    await open(tester);
    final keys = tester.getRect(find.byType(KeyboardView));
    final g = await tester.startGesture(Offset(keys.left + 4, keys.bottom - 4));
    await tester.pump();
    expect(sink.events, ['on 48']);
    expect(held(tester), 'C3');
    await g.up();
    await tester.pump();
    expect(sink.events, ['on 48', 'off 48']);
    expect(held(tester), isEmpty);
  });

  testWidgets('with Do Re Mi chosen a held key reads Do', (tester) async {
    await open(tester, noteSystem: 'solfege');
    final keys = tester.getRect(find.byType(KeyboardView));
    await tester.startGesture(Offset(keys.left + 4, keys.bottom - 4));
    await tester.pump();
    expect(held(tester), 'Do3');
  });

  testWidgets('a finger still on a key when the screen closes lifts without error', (tester) async {
    await open(tester);
    final keys = tester.getRect(find.byType(KeyboardView));
    final g = await tester.startGesture(Offset(keys.left + 4, keys.bottom - 4));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await g.up();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('octave up moves the keys up by twelve', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('octaveUp')));
    await tester.pump();
    final keys = tester.getRect(find.byType(KeyboardView));
    await tester.tapAt(Offset(keys.left + 4, keys.bottom - 4));
    await tester.pump();
    expect(sink.events.first, 'on 60');
  });

  testWidgets('the pedal chip presses and lifts the sustain pedal', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('pedal')));
    await tester.pump();
    expect(sink.events, ['cc 64 127']);
    await tester.tap(find.byKey(const Key('pedal')));
    await tester.pump();
    expect(sink.events, ['cc 64 127', 'cc 64 0']);
  });

  testWidgets('a MIDI keyboard shows all its keys, which never move', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final clock = ManualClock(const Timestamp(1000000));
    sink = _Sink();
    const device = MidiDeviceInfo(id: 'k', name: 'MIDI KEYBOARD', link: MidiLink.usb, hasOutput: false);
    final backend = FakeMidiBackend(clock: clock, devices: [device]);
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        storageDirProvider.overrideWithValue(Directory.systemTemp),
        audioServiceProvider.overrideWith((ref) => _FakeAudio(ref, clock, sink)),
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
      await db.putSetting('ownSound:MIDI KEYBOARD', 'false');
      await container.read(midiProvider.notifier).connect(device);
    });
    await tester.pumpAndSettle();
    final keys = tester.widget<KeyboardView>(find.byType(KeyboardView)).layout.range;
    expect((keys.low, keys.high), (21, 108), reason: 'a connected keyboard shows all its keys');
    await tester.runAsync(() async {
      backend.inject('k', [0x90, 60, 127]);
      backend.inject('k', [0x90, 96, 127]);
      backend.inject('k', [0x80, 96, 0]);
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pump();
    expect(held(tester), 'C4');
    expect(sink.events, ['on 60', 'on 96', 'off 96']);
    expect(tester.widget<KeyboardView>(find.byType(KeyboardView)).layout.range, keys);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the note names button cycles C, C D E, Do, Do Re Mi, and sets the app-wide naming', (tester) async {
    await open(tester);
    KeyboardView keys() => tester.widget<KeyboardView>(find.byType(KeyboardView));
    String label() =>
        tester.widget<Text>(find.descendant(of: find.byKey(const Key('noteNames')), matching: find.byType(Text))).data!;
    expect((label(), keys().noteNames, keys().system), ('C', NoteNames.off, NoteNames.letters));
    final expected = [
      ('C D E', NoteNames.letters, NoteNames.letters),
      ('Do', NoteNames.off, NoteNames.solfege),
      ('Do Re Mi', NoteNames.solfege, NoteNames.solfege),
      ('C', NoteNames.off, NoteNames.letters),
    ];
    for (final e in expected) {
      await tester.tap(find.byKey(const Key('noteNames')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
      expect((label(), keys().noteNames, keys().system), e);
    }
  });

  testWidgets('the measure button shows only with a MIDI keyboard, and opens the measure', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final clock = ManualClock(const Timestamp(1000000));
    sink = _Sink();
    const device = MidiDeviceInfo(id: 'k', name: 'MIDI KEYBOARD', link: MidiLink.usb, hasOutput: false);
    final backend = FakeMidiBackend(clock: clock, devices: [device]);
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        storageDirProvider.overrideWithValue(Directory.systemTemp),
        audioServiceProvider.overrideWith((ref) => _FakeAudio(ref, clock, sink)),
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
    expect(find.byKey(const Key('measureKeyboard')), findsNothing);
    await tester.runAsync(() => container.read(midiProvider.notifier).connect(device));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('measureKeyboard')));
    await tester.pumpAndSettle();
    expect(find.text('Press the lowest key'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
