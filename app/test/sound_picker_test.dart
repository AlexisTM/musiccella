import 'dart:io';

import 'package:audio_io/audio_io.dart' show AudioEngine;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midi_io/midi_io.dart';
import 'package:midi_io/testing.dart';
import 'package:score_model/score_model.dart';
import 'package:sonivella/data/db.dart';
import 'package:sonivella/screens/instrument_setup_screen.dart';
import 'package:sonivella/state/providers.dart';
import 'package:sonivella/state/services.dart';

class _Audio extends AudioService {
  _Audio(super.ref);
  final calls = <String>[];
  @override
  Future<void> use(String sound) async => calls.add('use $sound');
  @override
  Future<void> preview(String instrument) async => calls.add('preview $instrument');
  @override
  Future<AudioEngine> ensure() => Future.error(StateError('no audio in this test'));
}

void main() {
  testWidgets('picking a sound plays it, and tapping the one already picked plays it again', (tester) async {
    tester.view.physicalSize = const Size(1280, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.runAsync(() => db.putSetting('instrument', 'recorder'));
    final clock = ManualClock(const Timestamp(1000000));
    late _Audio audio;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          storageDirProvider.overrideWithValue(Directory.systemTemp),
          audioServiceProvider.overrideWith((ref) => audio = _Audio(ref)),
          midiServiceProvider.overrideWith((ref) => MidiService(clock: clock, backend: FakeMidiBackend(clock: clock))),
        ],
        child: const MaterialApp(home: InstrumentSetupScreen()),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.tap(find.byKey(const ValueKey('sound-recorderPlastic')));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(audio.calls, ['use recorderPlastic', 'preview recorder']);

    await tester.tap(find.byKey(const ValueKey('sound-recorderPlastic')));
    await tester.pump();
    expect(audio.calls, ['use recorderPlastic', 'preview recorder', 'preview recorder']);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
