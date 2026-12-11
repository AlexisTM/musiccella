import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:musiccella/data/db.dart';
import 'package:musiccella/screens/freeplay_screen.dart';
import 'package:musiccella/state/providers.dart';
import 'package:musiccella/state/services.dart';
import 'package:musiccella/views/fretboard_view.dart';
import 'package:musiccella/views/keyboard.dart';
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
}
