import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musiccella/data/db.dart';
import 'package:musiccella/screens/player_screen.dart';
import 'package:musiccella/session/play_request.dart';
import 'package:musiccella/state/providers.dart';
import 'package:musiccella/state/services.dart';
import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';

class _FakeAudio extends AudioService {
  _FakeAudio(super.ref, this.clock);
  final ManualClock clock;
  @override
  Future<(MasterClock, SoundSink)> speaker() async => (clock, const NullSink());
}

const _tune = '''X:1
T:Steps
M:4/4
L:1/4
Q:1/4=120
K:C
CDEF|G4|]
''';

void main() {
  testWidgets('autoplay through a piece scores 100% and records progress', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final storage = Directory.systemTemp.createTempSync('piano_test');
    addTearDown(() => storage.deleteSync(recursive: true));
    final clock = ManualClock(const Timestamp(1000000));

    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        storageDirProvider.overrideWithValue(storage),
        monotonicClockProvider.overrideWithValue(clock),
        audioServiceProvider.overrideWith((ref) => _FakeAudio(ref, clock)),
      ],
    );
    addTearDown(container.dispose);

    late String pieceId;
    await tester.runAsync(() async {
      pieceId = await container.read(libraryRepoProvider).import(Uint8List.fromList(utf8.encode(_tune)), 'steps.abc');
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
            request: PieceRequest(pieceId: pieceId, title: 'Steps'),
          ),
        ),
      ),
    );
    for (var i = 0; i < 20 && find.byType(PlayerScreen).evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 16));
    }
    for (var t = 0; t < 400 && find.text('Again').evaluate().isEmpty; t++) {
      clock.advance(const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.text('Again'), findsOneWidget, reason: 'result card shows when the piece ends');
    expect(find.text('100% accuracy'), findsOneWidget);

    late List<Session> sessions;
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      sessions = await db.select(db.sessions).get();
    });
    expect(sessions, hasLength(1));
    expect(sessions.single.accuracy, 1.0);
    expect(sessions.single.pieceId, pieceId);
  });
}
