import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:musiccella/views/falling_notes.dart';
import 'package:musiccella/views/fretboard_view.dart';
import 'package:musiccella/views/guitar_highway.dart';
import 'package:musiccella/views/keyboard.dart' show KeyHighlights;
import 'package:musiccella/views/player_views.dart';
import 'package:notation_render/notation_render.dart' show StaffView, TabStaff, bravuraFontFamily;
import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';

const _place = {64: (1, 0), 65: (1, 1), 67: (1, 3), 62: (2, 3), 60: (2, 1), 55: (3, 0), 52: (4, 2), 48: (5, 3)};

/// Ode to Joy's first phrase in open position, then a strummed C chord.
Score guitarSample() {
  final b = ScoreBuilder(bpm: 92)..addPart('Guitar');
  for (final p in [64, 64, 65, 67, 67, 65, 64, 62, 60, 60, 62, 64]) {
    b.note(p, 1);
  }
  b.note(64, 1.5);
  b.note(62, 0.5);
  b.note(62, 2);
  b.chord([48, 52, 55, 60, 64], 4);
  final s = const RoleAssigner().assign(b.build(), Profiles.guitar());
  return s.mapParts(
    (p) => p.copyWith(
      notes: [for (final n in p.notes) n.copyWith(stringNumber: _place[n.pitch]!.$1, fret: _place[n.pitch]!.$2)],
    ),
  );
}

Widget guitarStack(Score score, ValueNotifier<double> position, {required bool threeD}) {
  final part = score.parts.first;
  final model = FallingNotesModel(score, part: part.id, played: {GuitarRoles.melody.id, GuitarRoles.bass.id});
  final layout = FretboardLayout.fitting(part.notes);
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(brightness: Brightness.dark),
    home: Scaffold(
      body: Column(
        children: [
          Expanded(
            flex: 4,
            child: GuitarHighwayView(
              model: model,
              layout: layout,
              position: position,
              beats: HighwayBeats(score),
              threeD: threeD,
            ),
          ),
          Expanded(
            flex: 3,
            child: FretboardView(
              layout: layout,
              model: model,
              position: position,
              highlights: ValueNotifier(const KeyHighlights()),
              onNote: (_, _) {},
            ),
          ),
        ],
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    final loader = FontLoader(bravuraFontFamily)
      ..addFont(
        Future.value(ByteData.sublistView(File('../packages/notation_render/fonts/Bravura.otf').readAsBytesSync())),
      );
    await loader.load();
  });

  final score = guitarSample();
  final ppq = score.ticksPerQuarter.toDouble();

  for (final threeD in [true, false]) {
    testWidgets('highway ${threeD ? '3d' : 'flat'} over the neck', (tester) async {
      tester.view.physicalSize = const Size(900, 560);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(guitarStack(score, ValueNotifier(ppq * 2.1), threeD: threeD));
      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('goldens/guitar_highway_${threeD ? '3d' : 'flat'}.png'),
      );
    });
  }

  testWidgets('the neck lights the chord and the open strings ring along their length', (tester) async {
    tester.view.physicalSize = const Size(900, 240);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final part = score.parts.first;
    final model = FallingNotesModel(score, part: part.id, played: {GuitarRoles.melody.id});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FretboardView(
            layout: FretboardLayout.fitting(part.notes),
            model: model,
            position: ValueNotifier(ppq * 16.5),
          ),
        ),
      ),
    );
    await expectLater(find.byType(FretboardView), matchesGoldenFile('goldens/guitar_neck_chord.png'));
  });

  testWidgets('touching the neck plays the string at that fret and stops it on release', (tester) async {
    tester.view.physicalSize = const Size(900, 240);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final layout = FretboardLayout();
    final heard = <(int, bool)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FretboardView(layout: layout, onNote: (p, down) => heard.add((p, down))),
        ),
      ),
    );
    final box = tester.getRect(find.byType(FretboardView));
    final neck = FretboardPainter.neckRect(box.size);
    final third = layout.cell(3);
    final at = box.topLeft + Offset(neck.left + third.centre * neck.width, neck.top + layout.stringY(5) * neck.height);
    final g = await tester.startGesture(at);
    await tester.pump();
    await g.up();
    await tester.pump();
    expect(heard, [(48, true), (48, false)], reason: 'A string, third fret is C3');
  });

  testWidgets('with let ring a new note on a string stops the one it was sounding', (tester) async {
    tester.view.physicalSize = const Size(900, 240);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final layout = FretboardLayout();
    final heard = <(int, bool)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FretboardView(layout: layout, letRing: true, onNote: (p, down) => heard.add((p, down))),
        ),
      ),
    );
    final box = tester.getRect(find.byType(FretboardView));
    final neck = FretboardPainter.neckRect(box.size);
    Offset at(int s, int f) =>
        box.topLeft +
        Offset(neck.left + layout.cell(f).centre * neck.width, neck.top + layout.stringY(s) * neck.height);
    await tester.tapAt(at(1, 0));
    await tester.tapAt(at(1, 3));
    await tester.pump();
    expect(heard, [(64, true), (64, false), (67, true)]);
  });

  testWidgets('lifting a finger does not stop the note another finger took over on that string', (tester) async {
    tester.view.physicalSize = const Size(900, 240);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final layout = FretboardLayout();
    final heard = <(int, bool)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FretboardView(layout: layout, onNote: (p, down) => heard.add((p, down))),
        ),
      ),
    );
    final box = tester.getRect(find.byType(FretboardView));
    final neck = FretboardPainter.neckRect(box.size);
    Offset at(int s, int f) =>
        box.topLeft +
        Offset(neck.left + layout.cell(f).centre * neck.width, neck.top + layout.stringY(s) * neck.height);
    final a = await tester.startGesture(at(1, 3), pointer: 1);
    final b = await tester.startGesture(at(1, 5), pointer: 2);
    await a.up();
    await tester.pump();
    expect(heard, [(67, true), (67, false), (69, true)], reason: 'the fifth fret keeps sounding');
    await b.up();
    await tester.pump();
    expect(heard.last, (69, false));
  });

  test('a note whose stored position does not fit the tuning falls back to the lowest fret', () {
    const n = NoteEvent(id: 1, pitch: 50, start: 0, duration: 480, stringNumber: 1, fret: 3);
    expect(placeOf(n, GuitarTuning.standard), (stringNumber: 4, fret: 0));
    expect(placeOfPitch(38, GuitarTuning.dropD), (stringNumber: 6, fret: 0));
    expect(placeOfPitch(38, GuitarTuning.standard), isNull, reason: 'below the low E');
  });

  for (final (name, staff, falling, neck) in [('all', true, true, true), ('highway_only', false, true, false)]) {
    testWidgets('the player stack on guitar: $name', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const caps = Capabilities(
        midiIn: null,
        micAvailable: false,
        touchAvailable: true,
        keyWidthMm: 20,
        visualizerHasLanes: true,
        keyLightDriver: false,
        keyLightsAudible: false,
        midiOutAvailable: false,
      );
      final requested = SessionConfig.defaults.copyWith(
        staff: staff,
        fallingNotes: falling,
        visualizer: neck,
        touch: TouchMode.on,
      );
      final resolved = ConfigResolver.resolve(requested, caps, LayoutClass.regular, Mode.wait).config;
      final part = score.parts.first;
      final layout = FretboardLayout.fitting(part.notes);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: PlayerViewStack(
              config: resolved,
              score: score,
              part: part.id,
              played: {GuitarRoles.melody.id},
              shownRoles: {GuitarRoles.melody.id},
              position: ValueNotifier(ppq * 2.1),
              highlights: ValueNotifier(const KeyHighlights()),
              noteColours: ValueNotifier(const {}),
              keys: KeyboardLayout(const PitchRange(40, 76)),
              roleColour: (r) => Color(Profiles.guitar().role(r).colour),
              visualizer: VisualizerKind.fretboard,
              fretboard: layout,
              onKey: (_, _) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(GuitarHighwayView), falling ? findsOneWidget : findsNothing);
      expect(find.byType(FretboardView), neck ? findsOneWidget : findsNothing);
      expect(
        find.byType(FretRuler),
        neck ? findsNothing : findsOneWidget,
        reason: 'fret numbers stand in for the neck',
      );
      if (staff) {
        expect(
          tester.widget<StaffView>(find.byType(StaffView)).tab,
          const TabStaff(labels: ['e', 'B', 'G', 'D', 'A', 'E']),
        );
      }
      await expectLater(find.byType(PlayerViewStack), matchesGoldenFile('goldens/guitar_player_$name.png'));
    });
  }
}
