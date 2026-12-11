import 'package:notation_render/notation_render.dart';
import 'package:score_model/score_model.dart';

import 'score_kit.dart';

const guitarLabels = TabStaff(labels: ['e', 'B', 'G', 'D', 'A', 'E']);

/// First-position places for the pitches [guitarScore] uses.
const _places = {48: (5, 3), 52: (4, 2), 53: (4, 3), 55: (3, 0), 57: (3, 2), 59: (2, 0), 60: (2, 1), 64: (1, 0)};

/// A short guitar part on the octave treble clef: a melody, a C chord and a tie across the barline.
Score guitarScore() {
  final s = kitScore(
    [
      const KitMeasure([
        ['E3/4 F3/4 G3/4 A3/4'],
      ]),
      const KitMeasure([
        ['C3+E3+G3+C4+E4/2 G3/4 A3/4~'],
      ]),
      const KitMeasure([
        ['A3/2 B3/4 C4/4'],
      ]),
    ],
    clefs: [Clef.treble8vb],
  );
  return s.mapParts(
    (p) => p.copyWith(
      notes: [
        for (final n in p.notes)
          if (_places[n.pitch] case (final string, final fret)) n.copyWith(stringNumber: string, fret: fret) else n,
      ],
    ),
  );
}
