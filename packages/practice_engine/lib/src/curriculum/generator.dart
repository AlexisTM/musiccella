import 'dart:math' as math;

import 'package:score_model/score_model.dart';

class GeneratorRole {
  const GeneratorRole({required this.id, required this.clef, this.staff = 0, required this.comfortable});

  final RoleId id;
  final Clef clef;

  /// Staff index of the role inside the generated part.
  final int staff;
  final PitchRange comfortable;
}

const _stepsByInterval = {'second': 1, 'third': 2, 'fourth': 3, 'fifth': 4, 'sixth': 5, 'seventh': 6, 'octave': 7};

const _patterns = {
  'quarters': [1.0, 1.0, 1.0, 1.0],
  'halves': [2.0, 2.0],
  'eighths': [0.5, 0.5, 1.0, 0.5, 0.5, 1.0],
  'dotted': [1.5, 0.5, 1.5, 0.5],
};

sealed class _Bar {
  const _Bar();
}

class _MelodyBar extends _Bar {
  const _MelodyBar(this.rhythm);
  final String rhythm;
}

class _ChordBar extends _Bar {
  const _ChordBar(this.pitches);
  final List<int> pitches;
}

/// Builds short drills from weak skills (9.4), both layers via [ScoreBuilder].
/// Same inputs and seed give the same score.
///
/// Skill weights say how much a skill needs practice; larger is weaker.
class ExerciseGenerator {
  const ExerciseGenerator({this.bpm = 80});

  final double bpm;

  static const time = TimeSignature.common;

  /// Pitches that sit on the clef's staff with up to two ledger lines.
  static PitchRange clefRange(Clef clef) {
    int pitchOf(int diatonic) => Spelling(Step.values[diatonic % 7], diatonic ~/ 7).pitch;
    final bottom = clef.bottomLineDiatonic;
    return PitchRange(pitchOf(bottom - 4), pitchOf(bottom + 12));
  }

  static PitchRange playableRange(GeneratorRole role) {
    final c = clefRange(role.clef);
    final r = role.comfortable;
    final low = math.max(c.low, r.low);
    final high = math.min(c.high, r.high);
    return low <= high ? PitchRange(low, high) : r;
  }

  /// The tags of [weakSkills] that [generate] may use for [role]; the rest are dropped,
  /// e.g. notes or chords outside the role's playable range. A drill can still leave
  /// some out: [generateDrill] says which ones it placed.
  Set<String> keptSkills(Map<String, double> weakSkills, GeneratorRole role) {
    final range = playableRange(role);
    return _parse(weakSkills, range, _pool(range).length).kept;
  }

  static List<int> _pool(PitchRange range) {
    const whites = {0, 2, 4, 5, 7, 9, 11};
    final pool = [
      for (var p = range.low; p <= range.high; p++)
        if (whites.contains(p % 12)) p,
    ];
    return pool.isEmpty ? [for (var p = range.low; p <= range.high; p++) p] : pool;
  }

  static ({
    Map<int, double> notes,
    Map<int, double> intervals,
    Map<String, double> rhythms,
    Map<List<int>, double> chords,
    Set<String> kept,
    Map<Object, String> tags,
  })
  _parse(Map<String, double> weakSkills, PitchRange range, int poolSize) {
    final notes = <int, double>{};
    final intervals = <int, double>{};
    final rhythms = <String, double>{};
    final chords = <List<int>, double>{};
    final kept = <String>{};
    final tags = <Object, String>{};
    for (final tag in weakSkills.keys.toList()..sort()) {
      final w = weakSkills[tag]!;
      if (w <= 0) continue;
      final colon = tag.indexOf(':');
      if (colon < 0) continue;
      final kind = tag.substring(0, colon);
      final value = tag.substring(colon + 1);
      switch (kind) {
        case 'note':
          final p = _tryPitch(value);
          if (p == null || !range.contains(p)) continue;
          notes[p] = w;
          tags[('note', p)] = tag;
        case 'interval':
          final steps = _stepsByInterval[value];
          // Shorter pools have pitches with no room for the interval either way.
          if (steps == null || steps * 2 > poolSize) continue;
          intervals[steps] = w;
          tags[('interval', steps)] = tag;
        case 'rhythm':
          if (!_patterns.containsKey(value)) continue;
          rhythms[value] = w;
          tags[('rhythm', value)] = tag;
        case 'chord':
          final voicing = _voiceChord(value, range);
          if (voicing == null) continue;
          chords[voicing] = w;
          tags[('chord', voicing)] = tag;
        default:
          continue;
      }
      kept.add(tag);
    }
    return (notes: notes, intervals: intervals, rhythms: rhythms, chords: chords, kept: kept, tags: tags);
  }

  Score generate(Map<String, double> weakSkills, GeneratorRole role, int bars, int seed) =>
      generateDrill(weakSkills, role, bars, seed).score;

  /// Like [generate], with the tags of [weakSkills] the drill actually practises.
  ({Score score, Set<String> placed}) generateDrill(
    Map<String, double> weakSkills,
    GeneratorRole role,
    int bars,
    int seed,
  ) {
    final rng = math.Random(seed);
    final range = playableRange(role);
    final pool = _pool(range);

    final (:notes, :intervals, :rhythms, :chords, kept: _, :tags) = _parse(weakSkills, range, pool.length);

    final plan = _plan(bars, rhythms, chords, rng);
    final slots = plan.fold<int>(0, (a, b) => a + (b is _MelodyBar ? _patterns[b.rhythm]!.length : 0));

    final unvisited = notes.keys.toList()..sort((a, b) => notes[b]!.compareTo(notes[a]!));
    final unused = intervals.keys.toList()..sort((a, b) => intervals[b]!.compareTo(intervals[a]!));
    int? cur;
    var used = 0;

    int indexOf(int pitch) {
      var i = 0;
      while (i + 1 < pool.length && pool[i + 1] <= pitch) {
        i++;
      }
      return i;
    }

    int? byInterval(int from, int steps) {
      final i = indexOf(from);
      final up = i + steps < pool.length ? pool[i + steps] : null;
      final down = i - steps >= 0 ? pool[i - steps] : null;
      if (up == null) return down;
      if (down == null) return up;
      return rng.nextBool() ? up : down;
    }

    int nextPitch() {
      final remaining = slots - used;
      final owed = unvisited.length + unused.length;
      final force = owed >= remaining || rng.nextDouble() < 0.4;
      final from = cur;
      if (from == null) {
        if (unvisited.isNotEmpty) return unvisited.removeAt(0);
        return pool[pool.length ~/ 2];
      }
      if (force && unused.isNotEmpty) {
        final p = byInterval(from, unused.first);
        if (p != null) {
          unused.removeAt(0);
          return p;
        }
      }
      if (force && unvisited.isNotEmpty) return unvisited.removeAt(0);
      if (notes.isNotEmpty && rng.nextDouble() < 0.25) {
        return _weighted(notes, rng);
      }
      final steps = intervals.isNotEmpty && rng.nextDouble() < 0.6
          ? _weighted(intervals, rng)
          : _weighted(const {0: 0.1, 1: 0.55, 2: 0.25, 3: 0.1}, rng);
      return byInterval(from, steps) ?? from;
    }

    final b = ScoreBuilder(bpm: bpm, time: time, title: 'Drill');
    b.addPart(
      'Drill',
      staves: [for (var s = 0; s <= role.staff; s++) s == role.staff ? role.clef : Clef.treble],
      id: 'drill',
    );
    final placed = <String>{};
    void place(Object key) {
      final tag = tags[key];
      if (tag != null) placed.add(tag);
    }

    int? prev;
    for (final bar in plan) {
      switch (bar) {
        case _ChordBar(:final pitches):
          b.chord(pitches, 2, staff: role.staff);
          b.chord(pitches, 2, staff: role.staff);
          place(('chord', pitches));
          prev = null;
        case _MelodyBar(:final rhythm):
          place(('rhythm', rhythm));
          for (final q in _patterns[rhythm]!) {
            final p = nextPitch();
            cur = p;
            used++;
            b.note(p, q, staff: role.staff);
            place(('note', p));
            final last = prev;
            if (last != null && pool.contains(last) && pool.contains(p)) {
              place(('interval', (pool.indexOf(p) - pool.indexOf(last)).abs()));
            }
            prev = p;
          }
      }
    }
    final score = b.build();
    return (
      score: score.mapParts((p) => p.copyWith(notes: [for (final n in p.notes) n.copyWith(role: role.id)])),
      placed: placed,
    );
  }

  List<_Bar> _plan(int bars, Map<String, double> rhythms, Map<List<int>, double> chords, math.Random rng) {
    final required = <(_Bar, double)>[
      for (final e in chords.entries) (_ChordBar(e.key), e.value),
      for (final e in rhythms.entries) (_MelodyBar(e.key), e.value),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    final plan = [for (final r in required.take(bars)) r.$1];
    final rhythmPick = rhythms.isEmpty ? const {'quarters': 1.0, 'halves': 0.4} : rhythms;
    final chordShare = chords.isEmpty ? 0.0 : 0.3;
    while (plan.length < bars) {
      if (rng.nextDouble() < chordShare) {
        plan.add(_ChordBar(_weighted(chords, rng)));
      } else {
        plan.add(_MelodyBar(_weighted(rhythmPick, rng)));
      }
    }
    plan.shuffle(rng);
    return plan;
  }

  static int? _tryPitch(String name) {
    try {
      return parsePitchName(name);
    } on FormatException {
      return null;
    }
  }

  /// Triad from a name like `C`, `F#`, `Am`, `Bbm`, `Bdim`, voiced inside [range]
  /// as close to its middle as possible.
  static List<int>? _voiceChord(String name, PitchRange range) {
    final m = RegExp(r'^([A-G])(#|b)?(m|dim)?$').firstMatch(name);
    if (m == null) return null;
    final root =
        (Step.parse(m[1]!).semitone +
            (m[2] == '#'
                ? 1
                : m[2] == 'b'
                ? -1
                : 0)) %
        12;
    final shape = switch (m[3]) {
      'm' => [0, 3, 7],
      'dim' => [0, 3, 6],
      _ => [0, 4, 7],
    };
    final centre = (range.low + range.high) / 2;
    List<int>? best;
    for (var base = range.low - 12; base <= range.high; base++) {
      if (base % 12 != root) continue;
      final triad = [for (final s in shape) base + s];
      for (var inv = 0; inv < 3; inv++) {
        final v = [for (var k = 0; k < 3; k++) k < inv ? triad[k] + 12 : triad[k]]..sort();
        if (!range.contains(v.first) || !range.contains(v.last)) continue;
        final mid = (v.first + v.last) / 2;
        if (best == null || (mid - centre).abs() < ((best.first + best.last) / 2 - centre).abs()) {
          best = v;
        }
      }
    }
    return best;
  }

  static T _weighted<T>(Map<T, double> weights, math.Random rng) {
    final total = weights.values.fold<double>(0, (a, b) => a + b);
    var x = rng.nextDouble() * total;
    for (final e in weights.entries) {
      x -= e.value;
      if (x <= 0) return e.key;
    }
    return weights.keys.last;
  }
}
