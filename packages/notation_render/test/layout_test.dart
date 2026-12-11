import 'package:flutter_test/flutter_test.dart';
import 'package:notation_render/notation_render.dart';
import 'package:score_model/score_model.dart';

import 'support/score_kit.dart';
import 'support/tab_kit.dart';

void main() {
  test('head centres sit at xOfTick with constant pixels per quarter', () {
    final s = kitScore([
      const KitMeasure([
        ['C4/4 D4/8[ E4/8] F4/2'],
      ]),
      const KitMeasure([
        ['G4/1'],
      ]),
    ]);
    final l = StaffLayout.compute(s, part: 'P1', pixelsPerQuarter: 50);
    expect(l.xOfTick(1440) - l.xOfTick(960), 50);
    expect(l.heads.map((h) => h.tick), [0, 480, 720, 960, 1920]);
    for (final h in l.heads) {
      expect(l.headX(h), closeTo(l.xOfTick(h.tick), 1e-9));
    }
    final zoomed = l.copyWith(pixelsPerQuarter: 100);
    expect(zoomed.headX(l.heads.last), closeTo(2 * l.headX(l.heads.last), 1e-9));
    expect(identical(zoomed.engraving, l.engraving), isTrue);
  });

  test('repeated measures are drawn twice and map to their own pass events', () {
    final s = withRepeat(
      kitScore([
        const KitMeasure([
          ['C4/1'],
        ]),
        const KitMeasure([
          ['D4/1'],
        ]),
        const KitMeasure([
          ['E4/1'],
        ]),
      ]),
      0,
      1,
    );
    final l = StaffLayout.compute(s, part: 'P1');
    expect(l.heads.map((h) => h.spelling.name), ['C4', 'D4', 'C4', 'D4', 'E4']);
    expect(l.heads.map((h) => h.tick), [0, 1920, 3840, 5760, 7680]);
    expect(l.heads.map((h) => h.pass), [1, 1, 2, 2, 1]);
    final events = {for (final e in s.parts.single.notes) e.id: e};
    for (final h in l.heads) {
      final e = events[h.event]!;
      expect(e.start, h.tick);
      expect(e.head, h.headId);
    }
    expect(l.heads[0].event, isNot(l.heads[2].event));
    expect(l.endTick, 9600);
  });

  test('pinned header follows key, time and clef changes at the playhead', () {
    final s = kitScore(
      [
        const KitMeasure([
          ['C5/1'],
          ['C3/1'],
        ]),
        const KitMeasure(
          [
            ['D5/2.'],
            ['D3/2.'],
          ],
          time: TimeSignature(3, 4),
          key: KeySignature(2),
        ),
        const KitMeasure(
          [
            ['E5/2.'],
            ['G3/4 C4/2'],
          ],
          clefChanges: {
            1: [ClefChange(480, Clef.treble)],
          },
        ),
      ],
      clefs: [Clef.treble, Clef.bass],
    );
    final l = StaffLayout.compute(s, part: 'P1');
    expect(l.headerAt(0).key.fifths, 0);
    expect(l.headerAt(1919.5).time, TimeSignature.common);
    expect(l.headerAt(1920).key.fifths, 2);
    expect(l.headerAt(1920).time, const TimeSignature(3, 4));
    expect(l.headerAt(1920).width, greaterThan(l.headerAt(0).width));
    expect(l.headerAt(3360 + 479).clefs, [Clef.treble, Clef.bass]);
    expect(l.headerAt(3360 + 480).clefs, [Clef.treble, Clef.treble]);
  });

  test('jumping back over a key change restores the earlier header', () {
    final s = withRepeat(
      kitScore([
        const KitMeasure([
          ['C5/1'],
        ]),
        const KitMeasure([
          ['D5/1'],
        ], key: KeySignature(-3)),
      ]),
      0,
      1,
    );
    final l = StaffLayout.compute(s, part: 'P1');
    expect([for (final h in l.headers) (h.at, h.key.fifths)], [(0, 0), (1920, -3), (3840, 0), (5760, -3)]);
  });

  test('accidentals follow key, measure, octave, ties and forced spelling', () {
    final s = kitScore([
      const KitMeasure([
        ['F#4/4 F#4/4 Fn4/4 F#5/4'],
      ]),
      const KitMeasure([
        ['F#4/4 Bb4/4 Bb4/4! B4/4'],
      ]),
      const KitMeasure([
        ['F#4/4 Fn4/4 C#5/4? F#4/4'],
      ], key: KeySignature(1)),
      const KitMeasure([
        ['F4/2~ F4/2'],
      ]),
      const KitMeasure([
        ['Bb4/1~'],
      ]),
      const KitMeasure([
        ['Bb4/2 Bb4/2'],
      ]),
    ]);
    final l = StaffLayout.compute(s, part: 'P1');
    const sharp = Accidental.sharp, flat = Accidental.flat, natural = Accidental.natural;
    expect(l.heads.map((h) => h.accidental), [
      sharp, null, natural, sharp, //
      sharp, flat, flat, natural, //
      null, natural, null, sharp, //
      natural, null, //
      flat, //
      null, flat,
    ]);
    expect(l.heads[13].event, l.heads[12].event);
    expect(l.heads[15].event, l.heads[14].event);
    expect(l.heads[15].tiedBackward, isTrue);
  });

  test('auto pixels per quarter fits the shortest common value', () {
    final eighths = kitScore([
      const KitMeasure([
        ['C4/8[ D4/8= E4/8= F4/8] G4/8[ A4/8= B4/8= C5/8]'],
      ]),
    ]);
    final quarters = kitScore([
      const KitMeasure([
        ['C4/4 D4/4 E4/4 F4/4'],
      ]),
      const KitMeasure([
        ['G4/4 A4/4 B4/4 C5/4'],
      ]),
    ]);
    final outlier = kitScore([
      for (var i = 0; i < 7; i++)
        const KitMeasure([
          ['C4/4 D4/4 E4/4 F4/4'],
        ]),
      const KitMeasure([
        ['C4/16[ D4/16] E4/8 F4/4 G4/4 A4/4'],
      ]),
    ]);
    final e = StaffLayout.autoPixelsPerQuarter(eighths, 'P1');
    final q = StaffLayout.autoPixelsPerQuarter(quarters, 'P1');
    expect(e, closeTo(2 * q, 1e-9));
    expect(e * 0.5, greaterThanOrEqualTo((1.18 + 0.996) * StaffLayout.defaultStaffSpace));
    expect(StaffLayout.autoPixelsPerQuarter(outlier, 'P1'), closeTo(q, 1e-9));
    expect(StaffLayout.compute(eighths, part: 'P1').pixelsPerQuarter, closeTo(e, 1e-9));
    expect(StaffLayout.autoPixelsPerQuarter(quarters, 'P1', staffSpace: 20), closeTo(2 * q, 1e-9));
    expect(StaffLayout.autoPixelsPerQuarter(quarters, 'P1', noteNames: NoteNames.letters), greaterThan(q));
  });

  test('grace notes sit left of their main note and two voices split stems', () {
    final s = kitScore([
      const KitMeasure([
        ['gD5/8 C5/2 B4/2', 'E4/2 G4/2'],
      ]),
    ]);
    final l = StaffLayout.compute(s, part: 'P1');
    final grace = l.heads.firstWhere((h) => h.grace);
    final main = l.heads.firstWhere((h) => h.spelling.name == 'C5');
    expect(grace.tick, main.tick);
    expect(l.headX(grace), lessThan(l.headX(main)));
    expect(l.heads.where((h) => h.voice == 2).length, 2);
  });

  group('tab staff', () {
    test('puts one fret number per note on its string, a tied note in parentheses', () {
      final l = StaffLayout.compute(guitarScore(), part: 'P1', tab: guitarLabels);
      final tab = l.engraving.tab!;
      expect(tab.labels, guitarLabels.labels);
      expect(
        [for (final f in tab.frets) (f.tick, f.stringNumber, f.text)],
        [
          (0, 4, '2'),
          (480, 4, '3'),
          (960, 3, '0'),
          (1440, 3, '2'),
          (1920, 1, '0'),
          (1920, 2, '1'),
          (1920, 3, '0'),
          (1920, 4, '2'),
          (1920, 5, '3'),
          (2880, 3, '0'),
          (3360, 3, '2'),
          (3840, 3, '(2)'),
          (4800, 2, '0'),
          (5280, 2, '1'),
        ],
      );
      final chord = tab.frets.where((f) => f.tick == 1920).map((f) => f.dx).toSet();
      expect(chord, hasLength(1), reason: 'a chord reads down one column');
      for (final f in tab.frets) {
        expect(l.engraving.heads[f.head].tick, f.tick);
      }
    });

    test('sits below the staff and adds its height; without it nothing changes', () {
      final plain = StaffLayout.compute(guitarScore(), part: 'P1');
      final withTab = StaffLayout.compute(guitarScore(), part: 'P1', tab: guitarLabels);
      expect(plain.engraving.tab, isNull);
      final tab = withTab.engraving.tab!;
      expect(tab.top, greaterThan(withTab.engraving.staffTops.last + 4));
      expect(withTab.engraving.height, greaterThan(tab.bottom));
      expect(withTab.engraving.height, greaterThan(plain.engraving.height));
      expect(withTab.engraving.staffTops, plain.engraving.staffTops);
      expect(withTab.heads.length, plain.heads.length);
    });

    test('notes with no string or fret leave the tab empty', () {
      final s = kitScore([
        const KitMeasure([
          ['C4/4 D4/4 E4/2'],
        ]),
      ]);
      final l = StaffLayout.compute(s, part: 'P1', tab: guitarLabels);
      expect(l.engraving.tab!.frets, isEmpty);
    });
  });
}
