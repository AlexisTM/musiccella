import 'dart:math' as math;

import 'package:score_model/score_model.dart';

enum Difficulty { easy, medium, hard, veryHard }

/// How hard a score is to play, from 1 (a few slow notes) to 10, with what
/// made it so. Measured on the performance layer, at the written tempo.
class ComplexityReport {
  const ComplexityReport(this.score, this.factors);

  /// 1 to 10, one decimal.
  final double score;

  /// Each factor from 0 to 1, by name, before weighting.
  final Map<String, double> factors;

  Difficulty get difficulty => Complexity.band(score);
}

abstract final class Complexity {
  static const _weights = {
    'speed': 0.20,
    'notes': 0.10,
    'lowerStaff': 0.12,
    'chords': 0.10,
    'range': 0.08,
    'leaps': 0.08,
    'accidentals': 0.08,
    'rhythm': 0.08,
    'fastest': 0.10,
    'key': 0.06,
  };

  /// Upper bounds (exclusive) of easy, medium and hard.
  static const bands = [3.5, 5.0, 6.5];

  static Difficulty band(double score) => score < bands[0]
      ? Difficulty.easy
      : score < bands[1]
      ? Difficulty.medium
      : score < bands[2]
      ? Difficulty.hard
      : Difficulty.veryHard;

  static ComplexityReport of(Score score) {
    final byStaff = <(int, int), List<NoteEvent>>{};
    for (final (i, p) in score.parts.indexed) {
      for (final n in p.notes) {
        if (!n.ornament) (byStaff[(i, n.staff)] ??= []).add(n);
      }
    }
    final notes = [for (final s in byStaff.values) ...s];
    if (notes.isEmpty) return const ComplexityReport(1, {});
    final tempo = score.tempoMap;
    double sec(int tick) => tempo.secondsAt(tick);
    final first = notes.map((n) => n.start).reduce(math.min);
    final last = notes.map((n) => n.start + n.duration).reduce(math.max);
    final seconds = math.max(1.0, sec(last) - sec(first));

    final onsets = <int, List<NoteEvent>>{};
    for (final n in notes) {
      (onsets[n.start] ??= []).add(n);
    }
    final staffOnsets = {
      for (final e in byStaff.entries) e.key: (e.value.map((n) => n.start).toSet().toList()..sort()),
    };

    final speed = onsets.length / seconds;
    final perSecond = notes.length / seconds;
    final stavesPerPart = <int, int>{};
    for (final (part, _) in staffOnsets.keys) {
      stavesPerPart[part] = (stavesPerPart[part] ?? 0) + 1;
    }
    final staffRates = [
      for (final e in staffOnsets.entries)
        if (stavesPerPart[e.key.$1]! > 1) e.value.length / seconds,
    ];
    final lowerStaff = staffRates.isEmpty ? 0.0 : staffRates.reduce(math.min);
    final chordSize = notes.length / onsets.length;

    final pitches = notes.map((n) => n.pitch);
    final range = pitches.reduce(math.max) - pitches.reduce(math.min);

    var leapSum = 0, leapCount = 0;
    for (final staffNotes in byStaff.values) {
      final tops = <int, int>{};
      for (final n in staffNotes) {
        tops[n.start] = math.max(tops[n.start] ?? 0, n.pitch);
      }
      final ordered = tops.keys.toList()..sort();
      for (var i = 1; i < ordered.length; i++) {
        leapSum += (tops[ordered[i]]! - tops[ordered[i - 1]]!).abs();
        leapCount++;
      }
    }
    final meanLeap = leapCount == 0 ? 0.0 : leapSum / leapCount;

    var accidentalCount = 0, fifthsSum = 0;
    for (final n in notes) {
      final measure = score.unrolledAt(n.start)?.measure;
      final fifths = measure == null ? 0 : score.keyAt(measure).fifths;
      fifthsSum += fifths.abs();
      if (!_scale(fifths).contains(n.pitch % 12)) accidentalCount++;
    }
    final accidentals = accidentalCount / notes.length;

    final tpq = score.ticksPerQuarter;
    final durations = notes.map((n) => n.duration).toSet().length;
    final offBeat = onsets.keys.where((t) => t % tpq != 0).length / onsets.length;

    var fastest = double.infinity;
    for (final o in staffOnsets.values) {
      for (var i = 1; i < o.length; i++) {
        fastest = math.min(fastest, sec(o[i]) - sec(o[i - 1]));
      }
    }
    if (fastest == double.infinity) fastest = 1;

    double clamp(double v) => v.clamp(0.0, 1.0);
    final factors = {
      'speed': clamp((speed - 1) / 7),
      'notes': clamp((perSecond - 1.5) / 12),
      'lowerStaff': clamp(lowerStaff / 4),
      'chords': clamp((chordSize - 1) / 2.5),
      'range': clamp((range - 12) / 48),
      'leaps': clamp((meanLeap - 2) / 8),
      'accidentals': clamp(accidentals / 0.3),
      'rhythm': clamp((durations - 1) / 6) * 0.5 + clamp(offBeat / 0.5) * 0.5,
      'fastest': clamp((0.5 - fastest) / 0.42),
      'key': clamp(fifthsSum / notes.length / 6),
    };
    var sum = 0.0;
    for (final e in _weights.entries) {
      sum += e.value * factors[e.key]!;
    }
    return ComplexityReport(((1 + 9 * sum) * 10).round() / 10, factors);
  }

  /// Pitch classes of the major scale with [fifths] sharps (negative: flats).
  static Set<int> _scale(int fifths) {
    final tonic = (fifths * 7) % 12;
    return {for (final s in const [0, 2, 4, 5, 7, 9, 11]) (tonic + s) % 12};
  }
}
