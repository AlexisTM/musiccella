import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';
import 'package:sonivella/data/db.dart';
import 'package:sonivella/screens/freeplay_screen.dart';
import 'package:sonivella/screens/instrument_setup_screen.dart';
import 'package:sonivella/screens/player_screen.dart';
import 'package:sonivella/session/play_request.dart';
import 'package:sonivella/state/heard_notes.dart';
import 'package:sonivella/state/mic_response.dart';
import 'package:sonivella/state/providers.dart';
import 'package:sonivella/state/services.dart';
import 'package:sonivella/theme.dart';
import 'package:sonivella/views/keyboard.dart';

import 'support/fake_mic.dart';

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

NoteInput _on(int pitch, int ms) => NoteInput(pitch: pitch, at: Timestamp(ms * 1000), on: true, source: 'mic');

Future<void> _settle(WidgetTester tester, [int frames = 20]) async {
  for (var i = 0; i < frames; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  group('HeardNotes', () {
    test('strikes close together form one chord; a later one starts the next', () {
      fakeAsync((async) {
        final h = HeardNotes();
        h.add(_on(60, 1000));
        h.add(_on(64, 1040));
        h.add(_on(67, 1080));
        expect(h.value, {60, 64, 67});
        h.add(_on(62, 1500));
        expect(h.value, {62});
        expect(h.recent.value, [
          {62},
          {60, 64, 67},
        ]);
        h.dispose();
      });
    });

    test('a chord fades after the hold, and a release takes its note out at once', () {
      fakeAsync((async) {
        final h = HeardNotes(hold: const Duration(seconds: 1));
        h.add(_on(60, 0));
        h.add(_on(64, 10));
        h.add(NoteInput(pitch: 64, at: const Timestamp(200000), on: false, source: 'mic'));
        expect(h.value, {60});
        async.elapse(const Duration(milliseconds: 1100));
        expect(h.value, isEmpty);
        h.dispose();
      });
    });
  });

  Future<(ProviderContainer, AppDatabase, ManualClock)> container(WidgetTester tester, {String? input}) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final storage = Directory.systemTemp.createTempSync('mic_flow');
    addTearDown(() => storage.deleteSync(recursive: true));
    final clock = ManualClock(const Timestamp(1000000));
    final c = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        storageDirProvider.overrideWithValue(storage),
        monotonicClockProvider.overrideWithValue(clock),
        audioServiceProvider.overrideWith((ref) => _FakeAudio(ref, clock)),
        micServiceProvider.overrideWith(FakeMic.new),
      ],
    );
    addTearDown(c.dispose);
    await tester.runAsync(() async {
      await db.putSetting('instrument', 'piano');
      if (input != null) await db.putSetting('inputDevice', input);
    });
    return (c, db, clock);
  }

  testWidgets('free play lights up and names what the mic hears, and one tap stops it', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (c, db, clock) = await container(tester);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: FreeplayScreen()),
      ),
    );
    await _settle(tester);
    final mic = c.read(micServiceProvider) as FakeMic;
    expect(mic.opens, 0, reason: 'off until the player asks');

    await tester.tap(find.byKey(const Key('micToggle')));
    await _settle(tester);
    expect(mic.opens, 1);
    expect(await tester.runAsync(() => db.setting('inputDevice')), 'mic');
    expect(find.textContaining('Listening'), findsOneWidget);

    mic
      ..hear(60, clock.now())
      ..hear(64, clock.now());
    await tester.pump();
    final text = tester.widget<Text>(find.byKey(const Key('heldNotes'))).textSpan!.toPlainText().trim();
    expect(text, 'C4  E4');
    final keys = tester.widget<KeyboardView>(find.byType(KeyboardView)).highlights.value;
    expect(keys.flash, {60: FeedbackColours.heard, 64: FeedbackColours.heard});

    await tester.tap(find.byKey(const Key('micToggle')));
    await _settle(tester, 5);
    expect(mic.closes, 1);
    expect(await tester.runAsync(() => db.setting('inputDevice')), 'none');
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a piece listens through the mic when it is the chosen input, and the toolbar turns it off', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (c, db, _) = await container(tester, input: 'mic');
    late String pieceId;
    await tester.runAsync(() async {
      pieceId = await c.read(libraryRepoProvider).import(Uint8List.fromList(utf8.encode(_tune)), 'steps.abc');
      // Saved before the mic was chosen: the app-wide choice still wins.
      await c
          .read(presetRepoProvider)
          .saveLastUsed(pieceId, SessionConfig.defaults.copyWith(mic: false, sound: SoundOutput.none));
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: PlayerScreen(
            request: PieceRequest(pieceId: pieceId, title: 'Steps'),
          ),
        ),
      ),
    );
    await _settle(tester);
    final mic = c.read(micServiceProvider) as FakeMic;
    expect(mic.opens, 1);
    expect(find.byKey(const Key('progress')), findsOneWidget);

    await tester.tap(find.byKey(const Key('micToggle')));
    await _settle(tester);
    expect(await tester.runAsync(() => db.setting('inputDevice')), 'none');
    expect(mic.closes, 1, reason: 'the rebuilt session lets go of the mic');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the mic check sets the input gain by hand and back to automatic, and names what it hears', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (c, db, clock) = await container(tester, input: 'mic');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: MicTryPanel()))),
      ),
    );
    await _settle(tester);
    final mic = c.read(micServiceProvider) as FakeMic;
    expect(tester.widget<FilterChip>(find.byKey(const Key('micGainAuto'))).selected, isTrue);

    await tester.drag(find.byKey(const Key('micGain')), const Offset(200, 0));
    await _settle(tester, 5);
    final set = await tester.runAsync(() => db.setting('micInputGain'));
    expect(double.parse(set!), greaterThan(0));
    expect(tester.widget<FilterChip>(find.byKey(const Key('micGainAuto'))).selected, isFalse);

    await tester.tap(find.byKey(const Key('micGainAuto')));
    await _settle(tester, 5);
    expect(await tester.runAsync(() => db.setting('micInputGain')), 'auto');
    expect(c.read(micInputGainProvider).value, isNull);

    mic
      ..hear(57, clock.now())
      ..hear(60, clock.now());
    await tester.pump();
    expect(find.text('A3 C4'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 4));
  });
}
