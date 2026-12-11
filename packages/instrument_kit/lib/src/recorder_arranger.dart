import 'package:score_model/score_model.dart';

/// Keeps one playable line of a part for a single-note instrument, moved by octaves into its range.
class RecorderArranger {
  const RecorderArranger();

  /// Notes of [part] off the line get [accompaniment], so the app plays them.
  Score arrange(Score score, PartId part, PitchRange range, {RoleId accompaniment = 'acc'}) => score.mapParts((p) {
    if (p.id != part) return p;
    final line = _skyline([
      for (final n in p.notes)
        if (n.role != accompaniment) n,
    ]);
    final onLine = {for (final n in line.values) (n.start, n.pitch)};
    // A unison double of a line note sounds once, from the player.
    final notes = [
      for (final n in p.notes)
        if (line[n.id] case final on?)
          on
        else if (!onLine.contains((n.start, n.pitch)))
          n.role == accompaniment ? n : n.copyWith(role: accompaniment),
    ];
    final kept = line.values.toList();
    final block = _blockShift(kept, range);
    final shifts = <NoteEventId, int>{};
    for (final n in kept) {
      var q = n.pitch + block;
      while (q > range.high) {
        q -= 12;
      }
      while (q < range.low) {
        q += 12;
      }
      if (q != n.pitch) shifts[n.id] = q - n.pitch;
    }
    final placed = shiftOctaves(p.copyWith(notes: notes), shifts);
    // Soprano recorder parts are written an octave below where they sound.
    return shiftHeads(placed, {
      for (final n in kept)
        if (n.head != null) n.head!: -12,
    });
  });

  /// The highest note at each moment, each cut where the next one starts.
  static Map<NoteEventId, NoteEvent> _skyline(List<NoteEvent> notes) {
    final byStart = <Tick, NoteEvent>{};
    for (final n in notes) {
      final top = byStart[n.start];
      if (top == null || n.pitch > top.pitch) byStart[n.start] = n;
    }
    final starts = byStart.keys.toList()..sort();
    final out = <NoteEventId, NoteEvent>{};
    NoteEvent? held;
    for (final t in starts) {
      final n = byStart[t]!;
      if (held != null && held.end > t) {
        // A lower note under a held one is harmony, not the line.
        if (n.pitch <= held.pitch) continue;
        out[held.id] = held.copyWith(duration: t - held.start);
      }
      out[n.id] = n;
      held = n;
    }
    return out;
  }

  /// Whole octaves that put the most of [line] in [range], the smallest move on a tie.
  static int _blockShift(List<NoteEvent> line, PitchRange range) {
    var best = 0, bestIn = -1;
    for (final k in [0, 12, -12, 24, -24, 36, -36]) {
      final inside = line.where((n) => range.contains(n.pitch + k)).length;
      if (inside > bestIn) {
        best = k;
        bestIn = inside;
      }
    }
    return best;
  }
}
