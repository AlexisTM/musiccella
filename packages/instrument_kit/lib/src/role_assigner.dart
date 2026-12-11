import 'package:score_io/score_io.dart';
import 'package:score_model/score_model.dart';

import 'profile.dart';

/// Assigns roles to every note (5.3). For a two-role profile: staff 1 is the
/// first role and staff 2 the second; two same-instrument MIDI tracks are
/// merged with the higher one on staff 1; a single stream that one role
/// cannot cover is split by [RoleSplitter].
class RoleAssigner {
  const RoleAssigner();

  Score assign(Score s, InstrumentProfile p, {Map<PartId, List<RoleId>>? staffRoles}) {
    var score = s;
    if (p.roles.length >= 2 && s.meta.source == SourceFormat.midi && staffRoles == null) {
      score = _mergeTwinTracks(score);
    }
    return score.mapParts((part) {
      final explicit = staffRoles?[part.id];
      if (explicit != null && explicit.isNotEmpty) {
        return _byStaff(part, explicit);
      }
      if (p.roles.length == 1) {
        return part.copyWith(notes: [for (final n in part.notes) n.copyWith(role: p.roles.first.id)]);
      }
      final ids = [for (final r in p.roles) r.id];
      if (part.staves.length >= 2) return _byStaff(part, ids);
      if (_singleRoleCan(part.notes, p.maxSpan)) {
        final clef = part.staves.isEmpty ? Clef.treble : part.staves.first.clef;
        final id = clef.sign == ClefSign.f ? ids[1] : ids[0];
        return part.copyWith(notes: [for (final n in part.notes) n.copyWith(role: id)]);
      }
      return part.copyWith(
        notes: const RoleSplitter().split(part.notes, upper: ids[0], lower: ids[1], maxSpan: p.maxSpan),
      );
    });
  }

  Part _byStaff(Part part, List<RoleId> roles) =>
      part.copyWith(notes: [for (final n in part.notes) n.copyWith(role: roles[n.staff.clamp(0, roles.length - 1)])]);

  static bool _isPianoProgram(Part p) => p.midiChannel != 9 && (p.midiProgram == null || p.midiProgram! <= 7);

  Score _mergeTwinTracks(Score s) {
    final candidates = [
      for (final p in s.parts)
        if (p.notes.isNotEmpty && _isPianoProgram(p)) p,
    ];
    if (candidates.length != 2) return s;
    if (candidates.any((p) => p.staves.length != 1)) return s;
    double avg(Part p) => p.notes.fold<int>(0, (a, n) => a + n.pitch) / p.notes.length;
    final upper = avg(candidates[0]) >= avg(candidates[1]) ? candidates[0] : candidates[1];
    final lower = identical(upper, candidates[0]) ? candidates[1] : candidates[0];
    final lowerStaff = lower.staves.first;
    final merged = upper.copyWith(
      staves: [
        upper.staves.first,
        Staff(
          index: 1,
          clef: lowerStaff.clef,
          measures: lowerStaff.measures,
          directions: lowerStaff.directions,
          lines: lowerStaff.lines,
        ),
      ],
      notes: [for (final n in upper.notes) n.copyWith(staff: 0), for (final n in lower.notes) n.copyWith(staff: 1)]
        ..sort((a, b) => a.start != b.start ? a.start - b.start : a.pitch - b.pitch),
      controls: [...upper.controls, ...lower.controls]..sort((a, b) => a.at - b.at),
    );
    return s.copyWith(
      parts: [
        for (final p in s.parts)
          if (identical(p, upper)) merged else if (!identical(p, lower)) p,
      ],
    );
  }

  static bool _singleRoleCan(List<NoteEvent> notes, int maxSpan) {
    final active = <NoteEvent>[];
    var i = 0;
    while (i < notes.length) {
      final t = notes[i].start;
      var j = i;
      while (j < notes.length && notes[j].start == t) {
        j++;
      }
      active
        ..addAll(notes.getRange(i, j))
        ..removeWhere((m) => m.end <= t);
      if (active.length > 5) return false;
      for (var k = i; k < j; k++) {
        var lo = notes[k].pitch, hi = notes[k].pitch;
        for (final m in active) {
          if (m.pitch < lo) lo = m.pitch;
          if (m.pitch > hi) hi = m.pitch;
        }
        if (hi - lo > maxSpan) return false;
      }
      i = j;
    }
    return true;
  }
}
