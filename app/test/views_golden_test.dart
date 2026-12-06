import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:notation_render/notation_render.dart' show bravuraFontFamily;
import 'package:musiccella/views/keyboard.dart';
import 'package:musiccella/views/player_views.dart';
import 'package:practice_engine/practice_engine.dart';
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
}
