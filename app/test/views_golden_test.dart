import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:notation_render/notation_render.dart' show bravuraFontFamily;
import 'package:musiccella/views/falling_notes.dart';
import 'package:musiccella/views/keyboard.dart';
import 'package:musiccella/views/lyrics_strip.dart';
import 'package:musiccella/views/player_views.dart';
import 'package:musiccella/views/progress_ring.dart';
import 'package:practice_engine/practice_engine.dart';
import 'package:score_io/score_io.dart';
import 'package:score_model/score_model.dart';

Score _sample() {
  final b = ScoreBuilder(bpm: 90)..addPart('Piano', staves: [Clef.treble, Clef.bass]);
  for (final p in [60, 62, 64, 65, 67, 65, 64, 62]) {
    b.note(p, 1, finger: p - 59 > 5 ? 5 : p - 59);
  }
  b.chord([67, 72], 2);
  b.chord([48, 55], 4, staff: 1);
  b.note(43, 2, staff: 1);
  b.note(47, 2, staff: 1);
  b.chord([48, 52, 55], 2, staff: 1);
  return const RoleAssigner().assign(b.build(), Profiles.piano());
}

void main() {
  setUpAll(() async {
    final loader = FontLoader(bravuraFontFamily)
      ..addFont(
        Future.value(ByteData.sublistView(File('../packages/notation_render/fonts/Bravura.otf').readAsBytesSync())),
      );
    await loader.load();
  });

  final score = _sample();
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
  final combos = [
    for (var mask = 1; mask < 8; mask++) (staff: mask & 1 != 0, falling: mask & 2 != 0, keys: mask & 4 != 0),
  ];
  final layouts = {LayoutClass.regular: const Size(1280, 800), LayoutClass.compact: const Size(800, 400)};

  for (final MapEntry(key: layout, value: size) in layouts.entries) {
    for (final v in combos) {
      final name = [if (v.staff) 'staff', if (v.falling) 'falling', if (v.keys) 'keys'].join('_');
      testWidgets('views $name ${layout.name}', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final requested = SessionConfig.defaults.copyWith(
          staff: v.staff,
          fallingNotes: v.falling,
          visualizer: v.keys,
          touch: TouchMode.on,
          noteNames: NoteNames.letters,
          fingering: true,
        );
        final resolved = ConfigResolver.resolve(requested, caps, layout, Mode.wait).config;
        if (layout == LayoutClass.compact && v.staff && v.falling && v.keys) {
          expect(resolved.fallingNotes, isFalse, reason: 'compact keeps playable keys when touch is the input');
          expect(resolved.keyRuler, isFalse);
        }
        final piano = Profiles.piano();
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(useMaterial3: true),
            home: Scaffold(
              body: PlayerViewStack(
                config: resolved,
                score: score,
                part: score.parts.first.id,
                played: const {'rh', 'lh'},
                shownRoles: const {'rh', 'lh'},
                position: ValueNotifier(480),
                highlights: ValueNotifier(
                  KeyHighlights(
                    expected: {62: Color(PianoRoles.right.colour), 48: Color(PianoRoles.left.colour)},
                    pressed: const {60},
                  ),
                ),
                noteColours: ValueNotifier({score.parts.first.notes.first.id: const Color(0xFF2BAE66)}),
                keys: KeyboardLayout(const PitchRange(41, 79)),
                roleColour: (r) => Color(piano.role(r).colour),
                onKey: (_, _) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await expectLater(find.byType(PlayerViewStack), matchesGoldenFile('goldens/views_${name}_${layout.name}.png'));
      });
    }
  }

  testWidgets('compact three views without touch uses the key ruler', (tester) async {
    tester.view.physicalSize = const Size(800, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final resolved = ConfigResolver.resolve(
      SessionConfig.defaults.copyWith(staff: true, fallingNotes: true, visualizer: true, touch: TouchMode.off),
      caps,
      LayoutClass.compact,
      Mode.listen,
    ).config;
    expect(resolved.keyRuler, isTrue);
    expect(resolved.fallingNotes, isTrue);
    final piano = Profiles.piano();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: PlayerViewStack(
            config: resolved,
            score: score,
            part: score.parts.first.id,
            played: const {'rh', 'lh'},
            shownRoles: const {'rh', 'lh'},
            position: ValueNotifier(480),
            highlights: ValueNotifier(const KeyHighlights()),
            noteColours: ValueNotifier(const {}),
            keys: KeyboardLayout(const PitchRange(41, 79)),
            roleColour: (r) => Color(piano.role(r).colour),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(find.byType(PlayerViewStack), matchesGoldenFile('goldens/views_ruler_compact.png'));
  });

  group('regressions', () {
    final piano = Profiles.piano();
    final resolved = ConfigResolver.resolve(
      SessionConfig.defaults.copyWith(staff: false, fallingNotes: true, visualizer: true, noteNames: NoteNames.letters),
      caps,
      LayoutClass.regular,
      Mode.wait,
    ).config;

    Widget stack({
      required Set<RoleId> played,
      VisualizerKind visualizer = VisualizerKind.keyboard,
      bool hideNotes = false,
      ValueNotifier<Set<int>>? expected,
      ValueNotifier<int?>? heard,
    }) => MaterialApp(
      home: Scaffold(
        body: PlayerViewStack(
          config: resolved,
          score: score,
          part: score.parts.first.id,
          played: played,
          shownRoles: {...played},
          position: ValueNotifier(0),
          highlights: ValueNotifier(const KeyHighlights()),
          noteColours: ValueNotifier(const {}),
          keys: KeyboardLayout(const PitchRange(41, 79)),
          roleColour: (r) => Color(piano.role(r).colour),
          visualizer: visualizer,
          hideNotes: hideNotes,
          expected: expected,
          heard: heard,
        ),
      ),
    );

    Widget keyboard(void Function(int, bool) onKey) => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 700,
          height: 200,
          child: KeyboardView(
            layout: KeyboardLayout(const PitchRange(60, 71)),
            highlights: ValueNotifier(const KeyHighlights()),
            onKey: onKey,
          ),
        ),
      ),
    );

    Offset middleC(WidgetTester tester) => tester.getTopLeft(find.byType(KeyboardView)) + const Offset(20, 180);

    testWidgets('unmounting the keys with a finger down releases the key', (tester) async {
      final events = <(int, bool)>[];
      await tester.pumpWidget(keyboard((p, d) => events.add((p, d))));
      await tester.startGesture(middleC(tester));
      expect(events, [(60, true)]);
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump();
      expect(events, [(60, true), (60, false)]);
    });

    testWidgets('a key held by two fingers sounds until the last one lifts', (tester) async {
      final events = <(int, bool)>[];
      await tester.pumpWidget(keyboard((p, d) => events.add((p, d))));
      final a = await tester.startGesture(middleC(tester), pointer: 1);
      final b = await tester.startGesture(middleC(tester), pointer: 2);
      expect(events, [(60, true)], reason: 'a second finger on a held key is not a new press');
      await b.up();
      expect(events, [(60, true)], reason: 'the other finger still holds it');
      await a.up();
      expect(events, [(60, true), (60, false)]);
    });

    testWidgets('the falling notes model survives rebuilds with equal role sets', (tester) async {
      await tester.pumpWidget(stack(played: {'rh', 'lh'}));
      final before = tester.widget<FallingNotesView>(find.byType(FallingNotesView)).model;
      await tester.pumpWidget(stack(played: {'lh', 'rh'}));
      expect(identical(tester.widget<FallingNotesView>(find.byType(FallingNotesView)).model, before), isTrue);
      await tester.pumpWidget(stack(played: {'rh'}));
      expect(identical(tester.widget<FallingNotesView>(find.byType(FallingNotesView)).model, before), isFalse);
    });

    testWidgets('the pitch meter keeps the note to play hidden on ear steps', (tester) async {
      Widget meter(bool hide) => stack(
        played: const {'rh', 'lh'},
        visualizer: VisualizerKind.pitchMeter,
        hideNotes: hide,
        expected: ValueNotifier({67}),
        heard: ValueNotifier(67),
      );
      await tester.pumpWidget(meter(false));
      expect(find.text('G4'), findsNWidgets(2));
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      await tester.pumpWidget(meter(true));
      expect(find.text('G4'), findsOneWidget, reason: 'only the heard note shows');
      expect(find.byIcon(Icons.check_circle), findsNothing);
    });

    testWidgets('a long lyric line scales down instead of being cut', (tester) async {
      final s = AbcImporter().read(
        utf8.encode(
          'X:1\nT:t\nM:4/4\nL:1/4\nQ:1/4=120\nK:C\nC D E F | G A B c |]\n'
          'w: Extraordinarily wonderful beautiful magnificent marvellous spectacular incredible astonishing\n',
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              child: LyricsStrip(score: s, part: s.parts.first.id, position: ValueNotifier(0)),
            ),
          ),
        ),
      );
      final line = find.byType(RichText).first;
      expect(tester.widget<RichText>(line).text.toPlainText(), endsWith('astonishing'));
      expect(tester.renderObject<RenderParagraph>(line).didExceedMaxLines, isFalse);
      expect(tester.renderObject<RenderParagraph>(line).size.width, greaterThan(300));
      expect(tester.getSize(find.byKey(const Key('lyricsStrip'))).width, 300);
    });

    testWidgets('the progress ring says 99% until the piece is fully done', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: ProgressRing(value: 0.996, colour: Colors.green)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('99%'), findsOneWidget);
    });
  });
}
