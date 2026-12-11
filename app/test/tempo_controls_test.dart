import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musiccella/data/db.dart';
import 'package:musiccella/screens/player_screen.dart';
import 'package:musiccella/session/play_request.dart';
import 'package:musiccella/state/providers.dart';
import 'package:musiccella/state/services.dart';
import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';

import 'support/text_fit.dart';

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

const _twoHands = '''X:1
T:Hands
M:4/4
L:1/4
Q:1/4=120
%%score {R | L}
V:R
V:L clef=bass
K:C
V:R
CDEF|G4|]
V:L
C,D,E,F,|G,4|]
''';

class _Rig {
  _Rig(this.tester, this.container, this.db, this.clock, this.pieceId);
  final WidgetTester tester;
  final ProviderContainer container;
  final AppDatabase db;
  final ManualClock clock;
  final String pieceId;

  Future<void> open({String title = 'Steps'}) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: PlayerScreen(
            key: UniqueKey(),
            request: PieceRequest(pieceId: pieceId, title: title),
          ),
        ),
      ),
    );
    for (
      var i = 0;
      i < 20 && find.byTooltip('Faster').evaluate().isEmpty && find.byTooltip('Tempo').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> advance(Duration d) async {
    for (var t = Duration.zero; t < d; t += const Duration(milliseconds: 20)) {
      clock.advance(const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> tap(Finder f, [int times = 1]) async {
    for (var i = 0; i < times; i++) {
      await tester.tap(f.first);
      await tester.pump();
    }
  }
}

Future<_Rig> _rig(
  WidgetTester tester, {
  Size size = const Size(1600, 900),
  bool autoplay = false,
  bool touch = false,
  String tune = _tune,
}) async {
  tester.view.physicalSize = size;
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
    pieceId = await container.read(libraryRepoProvider).import(Uint8List.fromList(utf8.encode(tune)), 'steps.abc');
    await container
        .read(presetRepoProvider)
        .saveLastUsed(
          pieceId,
          SessionConfig.defaults.copyWith(
            autoplay: autoplay ? AutoplayMode.playedRoles : AutoplayMode.off,
            sound: SoundOutput.none,
            midiIn: false,
            mic: false,
            touch: touch ? TouchMode.on : TouchMode.off,
            sounding: const {},
          ),
        );
  });
  return _Rig(tester, container, db, clock, pieceId);
}

Finder _tempo(String percent) => find.textContaining('($percent)');

void main() {
  metronomeTests();

  testWidgets('slower and faster move the tempo 5% and stop at 25% and 150%', (tester) async {
    final r = await _rig(tester);
    await r.open();
    expect(_tempo('100%'), findsOneWidget);
    await r.tap(find.byTooltip('Faster'));
    expect(_tempo('105%'), findsOneWidget);
    expect(find.byTooltip('Back to 100%'), findsOneWidget);
    await r.tap(find.byTooltip('Slower'), 20);
    expect(_tempo('25%'), findsOneWidget);
    await r.tap(find.byTooltip('Faster'), 30);
    expect(_tempo('150%'), findsOneWidget);
    await r.tap(find.byTooltip('Back to 100%'));
    expect(_tempo('100%'), findsOneWidget);
    expect(find.byTooltip('Back to 100%'), findsNothing);
  });

  testWidgets('keyboard and remote shortcuts change the tempo while playing', (tester) async {
    final r = await _rig(tester, autoplay: true);
    await r.open();
    await r.advance(const Duration(milliseconds: 500));
    expect(find.byIcon(Icons.pause), findsOneWidget);
    Future<void> key(LogicalKeyboardKey k, String expected, {String? character}) async {
      await tester.sendKeyEvent(k, character: character);
      await tester.pump();
      expect(_tempo(expected), findsOneWidget, reason: '$k');
    }

    await key(LogicalKeyboardKey.equal, '105%', character: '+');
    await key(LogicalKeyboardKey.period, '110%', character: '>');
    await key(LogicalKeyboardKey.minus, '105%', character: '-');
    await key(LogicalKeyboardKey.comma, '100%', character: '<');
    await key(LogicalKeyboardKey.mediaRewind, '95%');
    await key(LogicalKeyboardKey.mediaFastForward, '100%');
  });

  testWidgets('on a phone the tempo chip stays while playing and opens the tempo pop-up', (tester) async {
    final r = await _rig(tester, size: const Size(915, 412), autoplay: true);
    await r.open();
    await r.advance(const Duration(milliseconds: 200));
    expect(find.byTooltip('Play or pause'), findsOneWidget, reason: 'the toolbar stays open while playing');
    await r.tap(find.byTooltip('Hide toolbar'));
    expect(find.byTooltip('Play or pause'), findsNothing, reason: 'until it is hidden');
    expect(find.byTooltip('Tempo'), findsOneWidget);
    await r.tap(find.byTooltip('Tempo'));
    await tester.pump(const Duration(milliseconds: 300));
    await r.tap(find.byTooltip('Faster'));
    expect(_tempo('105%'), findsWidgets);
  });

  testWidgets('on a phone the toolbar fits: menus for the choices, nothing cut or off screen', (tester) async {
    final r = await _rig(tester, size: const Size(730, 352));
    await r.open(title: 'Gracefulness, Op. 100 No. 8');
    await tester.pump();
    expect(find.byKey(const Key('modeMenu')), findsOneWidget);
    expect(cutTexts(tester, find.byType(PlayerScreen)), isEmpty);
    await r.tap(find.byKey(const Key('modeMenu')));
    await tester.pump(const Duration(milliseconds: 300));
    await r.tap(find.text('Listen'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.descendant(of: find.byKey(const Key('modeMenu')), matching: find.text('Listen')), findsOneWidget);
    await r.tap(find.byTooltip('More'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('About this score'), findsOneWidget);
  });

  testWidgets('a 1280 by 800 window gets the dense toolbar in the wide test font, with nothing cut', (tester) async {
    final r = await _rig(tester, size: const Size(1280, 800));
    await r.open();
    await tester.pump();
    expect(find.byKey(const Key('modeMenu')), findsOneWidget);
    expect(find.byKey(const Key('mode')), findsNothing);
    expect(cutTexts(tester, find.byType(PlayerScreen)), isEmpty);
  });

  testWidgets('on a small phone the dense toolbar with hands, a loop and the trainer fits', (tester) async {
    final r = await _rig(tester, size: const Size(568, 320), autoplay: true, tune: _twoHands);
    await r.open(title: 'Gracefulness, Op. 100 No. 8');
    await tester.pump();
    expect(find.byKey(const Key('hands')), findsOneWidget);
    await r.tap(find.byTooltip('Loop A-B'));
    await r.advance(const Duration(seconds: 1));
    await r.tap(find.byTooltip('Set B'));
    expect(find.byTooltip('Speed trainer'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('More').hitTestable(), findsOneWidget);
    expect(find.byTooltip('Hide toolbar').hitTestable(), findsOneWidget);
    expect(cutTexts(tester, find.byType(PlayerScreen)), isEmpty);
  });

  testWidgets('the speed trainer on an A-B loop starts at its start tempo', (tester) async {
    final r = await _rig(tester, autoplay: true);
    await r.open();
    expect(find.byTooltip('Speed trainer'), findsNothing);
    await r.tap(find.text('Loop A-B'));
    await r.advance(const Duration(seconds: 1));
    await r.tap(find.text('Set B'));
    await r.tap(find.byTooltip('Speed trainer'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Speed up as I get it right'), findsOneWidget);
    await r.tap(find.text('Start'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(_tempo('60%'), findsOneWidget);
  });

  testWidgets('slowing to 50% mid-run doubles the remaining time, scores 100%, and reopening is back at 100%', (
    tester,
  ) async {
    final r = await _rig(tester, autoplay: true);
    await r.open();
    final t0 = r.clock.now();
    await r.advance(const Duration(seconds: 1));
    await r.tap(find.byTooltip('Slower'), 10);
    expect(_tempo('50%'), findsOneWidget);
    for (var i = 0; i < 500 && find.text('Again').evaluate().isEmpty; i++) {
      await r.advance(const Duration(milliseconds: 20));
    }
    final took = r.clock.now().difference(t0).inMilliseconds;
    expect(took, inInclusiveRange(7000, 7100), reason: '1 s at 100%, then the last 3 s of music at 50%');
    expect(find.text('100% accuracy'), findsOneWidget);
    expect(find.text('at 50% tempo'), findsOneWidget);

    await r.open();
    expect(_tempo('100%'), findsWidgets, reason: 'a piece always opens at its written tempo');
  });
}

void metronomeTests() {
  testWidgets('Listen is one tap: it starts playing, and the next piece opens in it', (tester) async {
    final r = await _rig(tester, touch: true);
    await r.open();
    SegmentedButton<Mode> modes() => tester.widget(find.byKey(const Key('mode')));
    expect(modes().selected, {Mode.wait});
    r.container.read(audioServiceProvider);
    await r.tap(find.text('Listen'));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.byTooltip('Play or pause'), findsOneWidget);
    expect(
      tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.pause)).icon,
      isA<Icon>(),
      reason: 'listening starts at once',
    );
    await r.open();
    expect(modes().selected, {Mode.listen});
  });

  testWidgets('the player\'s information button shows where the score comes from', (tester) async {
    final r = await _rig(tester);
    await r.open();
    await r.tap(find.byKey(const Key('scoreInfo')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Save score file'), findsOneWidget);
    expect(find.textContaining('Your import'), findsOneWidget);
  });

  testWidgets('the metronome turns off and its volume changes from the toolbar, for every piece', (tester) async {
    final r = await _rig(tester);
    await r.open();
    expect(find.byTooltip('Metronome on'), findsOneWidget);
    await r.tap(find.byKey(const Key('metronome')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.drag(find.byKey(const Key('metronomeVolume')), const Offset(-400, 0));
    await tester.pump(const Duration(milliseconds: 400));
    await r.tap(find.byKey(const Key('metronomeOn')));
    await tester.pump(const Duration(milliseconds: 400));
    late String? on, volume;
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      on = await r.db.setting('metronomeOn');
      volume = await r.db.setting('metronomeVolume');
    });
    expect(on, 'false');
    expect(double.parse(volume!), 0);
    await r.tap(find.text('Done'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byTooltip('Metronome off'), findsOneWidget);
  });
}
