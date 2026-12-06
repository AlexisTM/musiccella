import 'package:score_model/score_model.dart';

/// Expected notes that start together (a chord), judged as one step in wait mode.
class NoteGroup {
  NoteGroup(this.index, this.notes)
    : start = notes.map((n) => n.start).reduce((a, b) => a < b ? a : b),
      end = notes.map((n) => n.end).reduce((a, b) => a > b ? a : b),
      pitches = {for (final n in notes) n.pitch};

  final int index;

  /// Earliest start among [notes].
  final Tick start;

  /// Latest end among [notes].
  final Tick end;

  /// Sorted by pitch, one note per pitch.
  final List<NoteEvent> notes;
  final Set<int> pitches;

  @override
  String toString() => 'NoteGroup($index @$start $pitches)';
}

/// Notes starting within [window] of the first note of a group join it.
/// Unison doubles keep the longest note; the others go to [dropped].
List<NoteGroup> buildGroups(
  Iterable<NoteEvent> notes,
  TempoMap tempo, {
  Duration window = const Duration(milliseconds: 30),
  List<NoteEvent>? dropped,
}) {
  final sorted = notes.toList()..sort((a, b) => a.start != b.start ? a.start - b.start : a.pitch - b.pitch);
  final limit = window.inMicroseconds / 1e6 + 1e-9;
  final groups = <NoteGroup>[];
  var i = 0;
  while (i < sorted.length) {
    final first = tempo.secondsAt(sorted[i].start);
    final byPitch = <int, NoteEvent>{};
    while (i < sorted.length && tempo.secondsAt(sorted[i].start) - first <= limit) {
      final n = sorted[i++];
      final had = byPitch[n.pitch];
      if (had == null) {
        byPitch[n.pitch] = n;
      } else if (n.duration > had.duration) {
        byPitch[n.pitch] = n;
        dropped?.add(had);
      } else {
        dropped?.add(n);
      }
    }
    groups.add(NoteGroup(groups.length, byPitch.values.toList()..sort((a, b) => a.pitch - b.pitch)));
  }
  return groups;
}
