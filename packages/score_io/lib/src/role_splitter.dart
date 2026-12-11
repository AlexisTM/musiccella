import 'package:score_model/score_model.dart';

/// Splits one stream of notes between two roles with a split point that
/// follows the music. Notes sounding together in one role never span more
/// than [maxSpan] semitones when any assignment allows it; a held note may
/// change role afterwards when that is what makes a later chord fit.
class RoleSplitter {
  const RoleSplitter();

  List<NoteEvent> split(
    List<NoteEvent> notes, {
    required RoleId upper,
    required RoleId lower,
    required int maxSpan,
    int initialSplit = 60,
    int chordWindow = 0,
  }) {
    final n = notes.length;
    final order = List.generate(n, (i) => i)
      ..sort((a, b) {
        final c = notes[a].start.compareTo(notes[b].start);
        return c != 0 ? c : notes[a].pitch.compareTo(notes[b].pitch);
      });
    final isUpper = List<bool>.filled(n, true);
    final done = <int>[];
    final active = <int>[];
    var upperRef = initialSplit + 7.0;
    var lowerRef = initialSplit - 7.0;

    int span(Iterable<int> pitches) {
      int? lo, hi;
      for (final p in pitches) {
        if (lo == null || p < lo) lo = p;
        if (hi == null || p > hi) hi = p;
      }
      return lo == null ? 0 : hi! - lo;
    }

    bool overlaps(int a, int b) => notes[a].start < notes[b].end && notes[b].start < notes[a].end;

    var i = 0;
    while (i < n) {
      final t = notes[order[i]].start;
      var j = i;
      while (j < n && notes[order[j]].start <= t + chordWindow) {
        j++;
      }
      final group = order.sublist(i, j)..sort((a, b) => notes[a].pitch - notes[b].pitch);
      active.removeWhere((k) => notes[k].end <= t);
      var held0 = t;
      for (final k in active) {
        if (notes[k].start < held0) held0 = notes[k].start;
      }
      // Nothing that ended before the oldest held note began can overlap a later flip candidate.
      done.removeWhere((x) => notes[x].end <= held0);
      final pitches = [for (final k in group) notes[k].pitch];
      final splitPoint = (upperRef + lowerRef) / 2;

      (int, int, double) choose(List<int> heldUpper, List<int> heldLower) {
        var bestK = 0;
        var bestTier = 3;
        var bestCost = double.infinity;
        for (var k = 0; k <= pitches.length; k++) {
          final low = pitches.sublist(0, k);
          final high = pitches.sublist(k);
          final full = span([...heldLower, ...low]) <= maxSpan && span([...heldUpper, ...high]) <= maxSpan;
          final own = span(low) <= maxSpan && span(high) <= maxSpan;
          final tier = full
              ? 0
              : own
              ? 1
              : 2;
          var cost = 0.0;
          for (final p in low) {
            if (p > splitPoint) cost += p - splitPoint;
            cost += 0.1 * (p - lowerRef).abs();
          }
          for (final p in high) {
            if (p < splitPoint) cost += splitPoint - p;
            cost += 0.1 * (p - upperRef).abs();
            for (final h in heldLower) {
              if (p < h) cost += 10 + h - p;
            }
          }
          for (final p in low) {
            for (final h in heldUpper) {
              if (p > h) cost += 10 + p - h;
            }
          }
          if (tier == 2) {
            cost += 100.0 * ((span(low) - maxSpan).clamp(0, 127) + (span(high) - maxSpan).clamp(0, 127));
          }
          if (tier < bestTier || (tier == bestTier && cost < bestCost)) {
            bestK = k;
            bestTier = tier;
            bestCost = cost;
          }
        }
        return (bestK, bestTier, bestCost);
      }

      List<int> held(bool up, [int? flipped]) => [
        for (final k in active)
          if ((k == flipped ? !isUpper[k] : isUpper[k]) == up) notes[k].pitch,
      ];

      var (bestK, tier, cost) = choose(held(true), held(false));
      int? flip;
      for (final h in active) {
        final toUpper = !isUpper[h];
        final fits = done.every(
          (x) =>
              x == h || isUpper[x] != toUpper || !overlaps(x, h) || (notes[x].pitch - notes[h].pitch).abs() <= maxSpan,
        );
        if (!fits) continue;
        final (k, ti, c) = choose(held(true, h), held(false, h));
        final p = notes[h].pitch;
        final penalty = toUpper ? (splitPoint - p).clamp(0, 127) : (p - splitPoint).clamp(0, 127);
        if (ti < tier || (ti == tier && c + penalty < cost)) {
          (bestK, tier, cost) = (k, ti, c + penalty);
          flip = h;
        }
      }
      if (flip != null) isUpper[flip] = !isUpper[flip];

      for (var k = 0; k < group.length; k++) {
        isUpper[group[k]] = k >= bestK;
        active.add(group[k]);
        done.add(group[k]);
      }
      if (bestK > 0) {
        final mean = pitches.sublist(0, bestK).reduce((a, b) => a + b) / bestK;
        lowerRef = (lowerRef + mean) / 2;
      }
      if (bestK < pitches.length) {
        final high = pitches.sublist(bestK);
        upperRef = (upperRef + high.reduce((a, b) => a + b) / high.length) / 2;
      }
      i = j;
    }
    return [for (var k = 0; k < n; k++) notes[k].copyWith(role: isUpper[k] ? upper : lower)];
  }
}
