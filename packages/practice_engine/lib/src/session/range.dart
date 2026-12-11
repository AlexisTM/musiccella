import 'package:score_model/score_model.dart';

import '../config/config.dart';

class RangeAdaptation {
  const RangeAdaptation({
    required this.presented,
    required this.originalPitch,
    required this.appPlays,
    this.octaveShift = 0,
  });

  /// A copy of the score as the session shows and judges it.
  final Score presented;

  /// Original pitch of every note of the adapted part.
  final Map<NoteEventId, int> originalPitch;

  /// Notes the app sounds itself and never judges.
  final Set<NoteEventId> appPlays;

  /// Octaves the whole part moved under `transpose`.
  final int octaveShift;
}

/// Fits a part into an instrument range as a session-time transform (10.1).
/// The given score is never changed.
class RangeAdapter {
  /// Only notes of [played] roles are fitted; null fits every role.
  static RangeAdaptation adapt(Score s, PartId part, PitchRange range, OutOfRangePolicy policy, {Set<RoleId>? played}) {
    final p = s.part(part);
    final original = {for (final n in p.notes) n.id: n.pitch};
    final fitted = played == null ? p.notes : p.notes.where((n) => played.contains(n.role)).toList();
    final outside = {
      for (final n in fitted)
        if (!range.contains(n.pitch)) n.id,
    };
    if (outside.isEmpty) {
      return RangeAdaptation(presented: s, originalPitch: original, appPlays: const {});
    }
    switch (policy) {
      case OutOfRangePolicy.appPlays:
        return RangeAdaptation(presented: s, originalPitch: original, appPlays: outside);
      case OutOfRangePolicy.transpose:
        final k = _fittingShift(fitted.map((n) => n.pitch), range);
        if (k == null) {
          return RangeAdaptation(presented: s, originalPitch: original, appPlays: outside);
        }
        final shifts = {for (final n in p.notes) n.id: k * 12};
        return RangeAdaptation(
          presented: _apply(s, p, shifts, allHeads: k * 12),
          originalPitch: original,
          appPlays: const {},
          octaveShift: k,
        );
      case OutOfRangePolicy.fold:
        final shifts = <NoteEventId, int>{};
        final stuck = <NoteEventId>{};
        for (final n in fitted) {
          if (range.contains(n.pitch)) continue;
          var q = n.pitch;
          while (q < range.low) {
            q += 12;
          }
          while (q > range.high) {
            q -= 12;
          }
          if (range.contains(q)) {
            shifts[n.id] = q - n.pitch;
          } else {
            stuck.add(n.id);
          }
        }
        return RangeAdaptation(
          presented: shifts.isEmpty ? s : _apply(s, p, shifts),
          originalPitch: original,
          appPlays: stuck,
        );
    }
  }

  /// Smallest octave shift that fits every pitch, or null.
  static int? _fittingShift(Iterable<int> pitches, PitchRange range) {
    final cover = PitchRange.cover(pitches);
    if (cover == null) return 0;
    for (var d = 0; d <= 10; d++) {
      for (final k in d == 0 ? [0] : [d, -d]) {
        if (range.contains(cover.low + k * 12) && range.contains(cover.high + k * 12)) return k;
      }
    }
    return null;
  }

  static Score _apply(Score s, Part p, Map<NoteEventId, int> shifts, {int? allHeads}) {
    final adapted = shiftOctaves(p, shifts, allHeads: allHeads);
    return s.mapParts((q) => q.id == p.id ? adapted : q);
  }
}
