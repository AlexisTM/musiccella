import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musiccella/data/db.dart';
import 'package:musiccella/screens/freeplay_screen.dart';
import 'package:musiccella/screens/player_screen.dart';
import 'package:musiccella/session/play_request.dart';
import 'package:musiccella/state/providers.dart';
import 'package:musiccella/state/services.dart';
import 'package:musiccella/views/recorder_fingering.dart';
import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';

class _FakeAudio extends AudioService {
  _FakeAudio(super.ref, this.clock, [this.sink = const NullSink()]);
  final ManualClock clock;
  final SoundSink sink;
  @override
  Future<(MasterClock, SoundSink)> speaker() async => (clock, sink);
}

class _Recording extends NullSink {
  final ons = <int>[];
  @override
  void scheduleNoteOn(int pitch, int velocity, Timestamp at, {int channel = 0}) => ons.add(pitch);
}

// Chords in the middle of the staff: the recorder keeps their tops, an octave up.
const _tune = '''X:1
T:Chords
M:4/4
L:1/4
Q:1/4=120
K:C
[CEG] [DFA] [EGB] [Fc]|]
''';

Future<ProviderContainer> _container(
  WidgetTester tester,
  ManualClock clock, {
  SoundSink sink = const NullSink(),
}) async {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  final storage = Directory.systemTemp.createTempSync('recorder_test');
  addTearDown(() => storage.deleteSync(recursive: true));
  final container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      storageDirProvider.overrideWithValue(storage),
      monotonicClockProvider.overrideWithValue(clock),
      audioServiceProvider.overrideWith((ref) => _FakeAudio(ref, clock, sink)),
    ],
  );
  addTearDown(container.dispose);
  await tester.runAsync(() => db.putSetting('instrument', 'recorder'));
  return container;
}

void main() {
  testWidgets('a recorder session keeps one line in range and shows its fingering', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final clock = ManualClock(const Timestamp(1000000));
    final container = await _container(tester, clock);

    late String pieceId;
    await tester.runAsync(() async {
      pieceId = await container.read(libraryRepoProvider).import(Uint8List.fromList(utf8.encode(_tune)), 'chords.abc');
      await container
          .read(presetRepoProvider)
          .saveLastUsed(
            pieceId,
            SessionConfig.defaults.copyWith(
              autoplay: AutoplayMode.playedRoles,
              sound: SoundOutput.none,
              midiIn: false,
              mic: false,
              touch: TouchMode.off,
              sounding: const {},
            ),
          );
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: PlayerScreen(
            request: PieceRequest(pieceId: pieceId, title: 'Chords'),
          ),
        ),
      ),
    );
    for (var i = 0; i < 30 && find.byType(RecorderFingeringView).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.byType(RecorderFingeringView), findsOneWidget);

    final seen = <int>{};
    for (var t = 0; t < 200 && find.text('Again').evaluate().isEmpty; t++) {
      clock.advance(const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 20));
      final p = tester.widget<RecorderFingeringView>(find.byType(RecorderFingeringView)).pitch;
      if (p != null) seen.add(p);
    }
    expect(seen, containsAll([81, 83, 84]), reason: 'the chord tops, moved up an octave');
    expect(seen.difference({79, 81, 83, 84}), isEmpty, reason: 'one line: no inner chord notes, nothing out of range');
  });

  testWidgets('recorder free play shows the holes of a tapped note and sounds it', (tester) async {
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final clock = ManualClock(const Timestamp(1000000));
    final sink = _Recording();
    final container = await _container(tester, clock, sink: sink);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: FreeplayScreen()),
      ),
    );
    for (var i = 0; i < 20 && find.byKey(const Key('recorderNotes')).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.byKey(const Key('recorderNotes')), findsOneWidget);
    expect(find.byKey(const Key('fewerKeys')), findsNothing, reason: 'no keys to zoom');
    expect(tester.widget<RecorderFingeringView>(find.byType(RecorderFingeringView)).pitch, isNull);

    await tester.tap(find.byKey(const ValueKey('recorderNote-74')));
    await tester.pump();
    expect(tester.widget<RecorderFingeringView>(find.byType(RecorderFingeringView)).pitch, 74);
    expect(sink.ons, [74]);
  });
}
