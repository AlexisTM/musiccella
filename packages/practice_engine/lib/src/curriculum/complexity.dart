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

    final partOnsets = <int, Set<int>>{};
    for (final e in byStaff.entries) {
      (partOnsets[e.key.$1] ??= {}).addAll(e.value.map((n) => n.start));
    }
    final onsetCount = partOnsets.values.fold<int>(0, (a, o) => a + o.length);
    final onsetTicks = {for (final o in partOnsets.values) ...o};
    final staffOnsets = {
      for (final e in byStaff.entries) e.key: (e.value.map((n) => n.start).toSet().toList()..sort()),
    };

    final speed = partOnsets.values.map((o) => o.length).reduce(math.max) / seconds;
    final perSecond = notes.length / seconds;
    // One-staff parts of the same GM keyed instrument (programs 0-7, 16-23) are one player split in two.
    Object instrumentOf(int part) {
      final p = score.parts[part];
      final program = p.midiProgram;
      final keyed = program != null && (program < 8 || (program >= 16 && program < 24));
      return p.staves.length <= 1 && keyed ? ('keyed', program) : part;
    }

    final stavesPerInstrument = <Object, int>{};
    for (final (part, _) in staffOnsets.keys) {
      final k = instrumentOf(part);
      stavesPerInstrument[k] = (stavesPerInstrument[k] ?? 0) + 1;
    }
    final staffRates = [
      for (final e in staffOnsets.entries)
        if (stavesPerInstrument[instrumentOf(e.key.$1)]! > 1) e.value.length / seconds,
    ];
    final lowerStaff = staffRates.isEmpty ? 0.0 : staffRates.reduce(math.min);
    final chordSize = notes.length / onsetCount;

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

    final keys = <KeySignature>[];
    for (final m in score.measures) {
      keys.add(m.key ?? (keys.isEmpty ? KeySignature.cMajor : keys.last));
    }
    final scales = <KeySignature, Set<int>>{};
    // Measure keys come from a concert-pitch part; with none, from the first part's written key.
    final keyShift = score.parts.any((p) => p.transposeChromatic == 0) ? 0 : score.parts.first.transposeChromatic;
    var accidentalCount = 0, fifthsSum = 0;
    for (final n in notes) {
      final measure = score.unrolledAt(n.start)?.measure;
      final key = measure == null ? KeySignature.cMajor : keys[measure];
      fifthsSum += key.fifths.abs();
      if (!scales.putIfAbsent(key, () => _scale(key)).contains((n.pitch - keyShift) % 12)) accidentalCount++;
    }
    final accidentals = accidentalCount / notes.length;

    final tpq = score.ticksPerQuarter;
    final durations = notes.map((n) => n.duration).toSet().length;
    bool isOffBeat(int t) {
      final u = score.unrolledAt(t);
      if (u == null) return t % tpq != 0;
      final ts = score.timeAt(u.measure);
      final beat = math.max(1, ts.beatTicks(tpq));
      final pickup = u.length < ts.measureTicks(tpq) && (u.measure == 0 || score.measures[u.measure].implicit);
      return (t - u.performanceStart - (pickup ? u.length % beat : 0)) % beat != 0;
    }

    final offBeat = onsetTicks.where(isOffBeat).length / onsetTicks.length;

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

  /// Pitch classes of [key]'s scale; minor keys also allow the raised 6th and 7th.
  static Set<int> _scale(KeySignature key) {
    final major = (key.fifths * 7) % 12;
    return {
      for (final s in const [0, 2, 4, 5, 7, 9, 11]) (major + s) % 12,
      if (key.mode == KeyMode.minor) ...[(key.tonic + 9) % 12, (key.tonic + 11) % 12],
    };
  }
}
