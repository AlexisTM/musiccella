import 'notation.dart';
import 'performance.dart';
import 'score.dart';

/// [p] with notes moved by [shifts] semitones and their engraved heads with them; [allHeads] moves every head.
Part shiftOctaves(Part p, Map<NoteEventId, int> shifts, {int? allHeads}) {
  final headShift = <NoteHeadId, int>{};
  final notes = <NoteEvent>[];
  for (final n in p.notes) {
    final d = shifts[n.id] ?? 0;
    if (d != 0 && n.head != null) headShift[n.head!] = d;
    notes.add(d == 0 ? n : n.copyWith(pitch: n.pitch + d));
  }
  notes.sort((a, b) => a.start != b.start ? a.start - b.start : a.pitch - b.pitch);
  return p.copyWith(notes: notes, staves: _staves(p, headShift, allHeads));
}

/// [p] with only the engraved [heads] moved by semitones, as when a part is written away from where it sounds.
Part shiftHeads(Part p, Map<NoteHeadId, int> heads) => p.copyWith(staves: _staves(p, heads, null));

List<Staff> _staves(Part p, Map<NoteHeadId, int> headShift, int? all) => [
  for (final st in p.staves)
    Staff(
      index: st.index,
      clef: st.clef,
      directions: st.directions,
      lines: st.lines,
      measures: _shiftStaff(st, headShift, all),
    ),
];

/// Shifts heads by octaves; tie continuations follow the head they continue.
List<StaffMeasure> _shiftStaff(Staff st, Map<NoteHeadId, int> headShift, int? all) {
  final pending = <(int, int), int>{};
  final out = <StaffMeasure>[];
  for (final m in st.measures) {
    final voices = <Voice>[];
    for (final v in m.voices) {
      final els = <Element>[];
      for (final e in v.elements) {
        if (e is! Chord) {
          els.add(e);
          continue;
        }
        final heads = <NoteHead>[];
        for (final h in e.heads) {
          final key = (v.number, h.spelling.pitch);
          var d = all ?? headShift[h.id] ?? 0;
          if (all == null && d == 0 && h.tiedBackward) d = pending[key] ?? 0;
          if (h.tiedForward) {
            pending[key] = d;
          } else {
            pending.remove(key);
          }
          heads.add(d == 0 ? h : h.copyWith(spelling: h.spelling.copyWith(octave: h.spelling.octave + d ~/ 12)));
        }
        heads.sort((a, b) => a.spelling.pitch - b.spelling.pitch);
        els.add(e.copyWith(heads: heads));
      }
      voices.add(Voice(v.number, els));
    }
    out.add(StaffMeasure(index: m.index, voices: voices, clefChanges: m.clefChanges));
  }
  return out;
}
