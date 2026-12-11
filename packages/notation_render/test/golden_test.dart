import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notation_render/notation_render.dart';
import 'package:score_model/score_model.dart';

import 'support/score_kit.dart';
import 'support/tab_kit.dart';

Future<void> _golden(
  WidgetTester tester,
  String name,
  StaffLayout layout,
  double position, {
  double width = 900,
  double playheadFraction = 0.25,
  StaffPalette palette = StaffPalette.light,
  Map<NoteEventId, Color> noteColours = const {},
  Set<NoteEventId> appPlays = const {},
  Color Function(RoleId)? roleColour,
}) async {
  final size = Size(width, layout.height.ceilToDouble());
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final key = GlobalKey();
  await tester.pumpWidget(
    Center(
      child: RepaintBoundary(
        key: key,
        child: CustomPaint(
          size: size,
          painter: StaffPainter(
            layout: layout,
            position: ValueNotifier(position),
            playheadFraction: playheadFraction,
            palette: palette,
            noteColours: noteColours,
            appPlays: appPlays,
            roleColour: roleColour,
          ),
        ),
      ),
    ),
  );
  await expectLater(find.byKey(key), matchesGoldenFile('goldens/$name.png'));
}

void main() {
  setUpAll(() async {
    final bytes = File('fonts/Bravura.otf').readAsBytesSync();
    await (FontLoader(bravuraFontFamily)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  });

  testWidgets('simple melody', (tester) async {
    final s = kitScore([
      const KitMeasure([
        ['C4/4 D4/4 E4/4 F4/4'],
      ]),
      const KitMeasure([
        ['G4/2 r/4 G4/8[ A4/8]'],
      ]),
      const KitMeasure([
        ['B4/4. C5/8 D5/4 E5/4~'],
      ]),
      const KitMeasure([
        ['E5/2 r/2'],
      ]),
      const KitMeasure([
        ['R'],
      ]),
    ]);
    await _golden(tester, 'simple_melody', StaffLayout.compute(s, part: 'P1'), 480);
  });

  testWidgets('grand staff with chords', (tester) async {
    final s = kitScore(
      [
        const KitMeasure([
          ['C4+E4+G4/2@135 D4+F4+A4/2'],
          ['C3+G3/1@51'],
        ]),
        const KitMeasure([
          ['E4+F4+A4/4 F#4+A4+C#5/4 G4+B4+D5/2'],
          ['C2+C3/2 G2/4 G2+B2+D3/4'],
        ]),
        const KitMeasure([
          ['E5/4 F5/4 G5/2', 'C5/2 B4/2'],
          ['C3/1'],
        ]),
        const KitMeasure([
          ['C4+E4+G4+C5/1F'],
          ['C2+C3/1'],
        ]),
      ],
      clefs: [Clef.treble, Clef.bass],
    );
    final l = StaffLayout.compute(s, part: 'P1', fingering: true);
    await _golden(tester, 'grand_staff_chords', l, 240);
  });

  testWidgets('beams and tuplets', (tester) async {
    final s = kitScore([
      const KitMeasure([
        ['C5/8[ D5/8= E5/8= F5/8] G4/16[ A4/16= B4/16= C5/16] 3{ D5/8[ E5/8= F5/8] }'],
      ]),
      const KitMeasure([
        ["E4/8.[ F4/16] G4/8[> A4/16= B4/16] 3{ C5/4' D5/4' E5/4' }"],
      ]),
      const KitMeasure([
        ['C6/8[ B5/8= A5/8= G5/8] F4/32[ G4/32= A4/32= B4/32= C5/32= D5/32= E5/32= F5/32] r/8 gC5/8 B4/8'],
      ]),
      const KitMeasure([
        ['3{ r/8 E5/8[ D5/8] } C5/4 r/2'],
      ]),
    ]);
    final l = StaffLayout.compute(s, part: 'P1', pixelsPerQuarter: 110);
    await _golden(tester, 'beams_tuplets', l, 0, width: 2000, playheadFraction: 0.08);
  });

  testWidgets('clef change at a barline', (tester) async {
    final s = kitScore(
      [
        const KitMeasure([
          ['C5/4 D5/4 E5/8[ F5/8] G5/16[ A5/16= B5/16= C6/16]'],
          ['C3/2 E3/4 G3/8[ B3/8]'],
        ]),
        const KitMeasure(
          [
            ['D6/2 Bb5/2'],
            ['D4/2 F4/2'],
          ],
          clefChanges: {
            1: [ClefChange(0, Clef.treble)],
          },
        ),
        const KitMeasure(
          [
            ['Eb5/2.'],
            ['Eb3/2.'],
          ],
          time: TimeSignature(3, 4),
          key: KeySignature(-3),
          clefChanges: {
            1: [ClefChange(0, Clef.bass)],
          },
        ),
      ],
      clefs: [Clef.treble, Clef.bass],
    );
    final l = StaffLayout.compute(s, part: 'P1');
    await _golden(tester, 'clef_change_barline', l, 1920);
  });

  testWidgets('key and time change', (tester) async {
    final s = kitScore(
      [
        const KitMeasure([
          ['C5/4 D5/4 E5/4 F5/4'],
          ['C3/1'],
        ]),
        const KitMeasure(
          [
            ['G5/2 E5/2'],
            ['G2/2 C4/2'],
          ],
          clefChanges: {
            1: [ClefChange(960, Clef.treble)],
          },
        ),
        const KitMeasure(
          [
            ['F#5/4 E5/4 D5/4'],
            ['D4/2.'],
          ],
          time: TimeSignature(3, 4),
          key: KeySignature(2),
        ),
        const KitMeasure([
          ['A4/2.'],
          ['A3/2.'],
        ]),
        const KitMeasure(
          [
            ['Bb4/8[ C5/8= D5/8] Eb5/4.'],
            ['Bb3/4. F3/4.'],
          ],
          time: TimeSignature(6, 8),
          key: KeySignature(-2),
        ),
      ],
      clefs: [Clef.treble, Clef.bass],
    );
    final l = StaffLayout.compute(s, part: 'P1');
    await _golden(tester, 'key_time_change', l, 1920);
    await _golden(tester, 'key_time_change_after', l, 1920 * 2 + 720);
  });

  testWidgets('note names on', (tester) async {
    final s = kitScore([
      const KitMeasure([
        ['C4/4 D4/4 E4/4 F#4/4'],
      ]),
      const KitMeasure([
        ['G4/2 Bb4/4 A4/4'],
      ]),
      const KitMeasure([
        ['C5/1'],
      ]),
    ]);
    final l = StaffLayout.compute(s, part: 'P1', noteNames: NoteNames.letters, staffSpace: 14);
    await _golden(tester, 'note_names_letters', l, 0);
  });

  testWidgets('dark theme with feedback, roles and app-played notes', (tester) async {
    final s = kitScore(
      [
        const KitMeasure([
          ['E4/4 F4/4 G4/4 A4/4'],
          ['C3/2 G2/2'],
        ]),
        const KitMeasure([
          ['B4/4 C5/4 D5/2'],
          ['F2/2 G2/2'],
        ]),
      ],
      clefs: [Clef.treble, Clef.bass],
      roles: ['rh', 'lh'],
    );
    final notes = s.parts.single.notes;
    final upper = notes.where((n) => n.staff == 0).toList();
    final l = StaffLayout.compute(s, part: 'P1', noteNames: NoteNames.solfege, staffSpace: 12);
    await _golden(
      tester,
      'dark_feedback_solfege',
      l,
      960,
      palette: StaffPalette.dark,
      noteColours: {upper[0].id: Colors.green, upper[1].id: Colors.red},
      appPlays: {
        for (final n in notes)
          if (n.staff == 1) n.id,
      },
      roleColour: (r) => r == 'rh' ? const Color(0xFF7FB2FF) : const Color(0xFFFFB86B),
    );
  });

  testWidgets('guitar part with tab', (tester) async {
    final s = guitarScore();
    final l = StaffLayout.compute(s, part: 'P1', tab: guitarLabels);
    final chordNote = s.part('P1').notes.firstWhere((n) => n.pitch == 60);
    await _golden(
      tester,
      'guitar_tab',
      l,
      0,
      playheadFraction: 0.12,
      noteColours: {chordNote.id: const Color(0xFF2BAE66)},
    );
  });
}
