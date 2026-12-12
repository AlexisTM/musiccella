import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonivella/data/db.dart';
import 'package:sonivella/screens/freeplay_screen.dart';
import 'package:sonivella/state/providers.dart';
import 'package:sonivella/state/services.dart';
import 'package:sonivella/views/keyboard.dart';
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
}
