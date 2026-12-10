import 'package:flutter_test/flutter_test.dart';
import 'package:notation_render/notation_render.dart';
import 'package:score_model/score_model.dart';

import 'support/score_kit.dart';

/// [s] with [words] sung on the upper staff's chords, in order.
Score sing(Score s, List<Lyric> words) {
  var i = 0;
  return s.mapParts(
    (p) => p.copyWith(
      staves: [
        for (final st in p.staves)
          Staff(
            index: st.index,
            clef: st.clef,
            measures: [
              for (final m in st.measures)
                StaffMeasure(
                  index: m.index,
                  clefChanges: m.clefChanges,
                  voices: [
                    for (final v in m.voices)
                      Voice(v.number, [
                        for (final e in v.elements)
                          e is Chord && st.index == 0 && i < words.length ? e.copyWith(lyrics: [words[i++]]) : e,
                      ]),
                  ],
                ),
            ],
          ),
      ],
    ),
  );
}

void main() {
  final plain = kitScore([
    const KitMeasure([
      ['C5/4 D5/4 E5/4 F5/4'],
      ['C3/1'],
    ]),
  ], clefs: const [Clef.treble, Clef.bass]);

  test('syllables sit under their notes, below the upper staff, and push the lower staff down', () {
    final sung = sing(plain, const [
      Lyric('Twin', syllabic: Syllabic.begin),
      Lyric('kle', syllabic: Syllabic.end),
      Lyric('lit', syllabic: Syllabic.begin),
      Lyric('tle', syllabic: Syllabic.end),
    ]);
    final before = StaffLayout.compute(plain, part: 'P1', pixelsPerQuarter: 50).engraving;
    final after = StaffLayout.compute(sung, part: 'P1', pixelsPerQuarter: 50).engraving;
    expect([for (final l in after.lyrics) l.text], ['Twin', 'kle', 'lit', 'tle']);
    expect([for (final l in after.lyrics) l.tick], [0, 480, 960, 1440]);
    for (final l in after.lyrics) {
      expect(l.staff, 0);
      expect(l.y, greaterThan(after.staffTops[0] + 4), reason: 'below the upper staff');
      expect(l.y, lessThan(after.staffTops[1]), reason: 'above the lower staff');
    }
    expect(after.staffTops[1], greaterThan(before.staffTops[1]), reason: 'room is made for the words');
    expect(after.lyrics.first.hyphenAfter, isTrue);
  });
}
