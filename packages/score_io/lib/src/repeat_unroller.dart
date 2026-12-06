import 'package:score_model/score_model.dart';

import 'roadmap.dart';

/// Plays through repeats, voltas and jumps and lists the measures in the
/// order they sound. A segment's pass is how many times its measures have
/// been played so far, so a (head, pass) pair is unique.
///
/// The rules follow common engraving practice as MuseScore implements it:
/// an end repeat goes back to the nearest start repeat (or the beginning),
/// jumps are taken on the last pass through a repeated passage, and after a
/// jump the repeats already played are not played again.
class RepeatUnroller {
  const RepeatUnroller();

  PlaybackOrder unroll(List<MeasureInfo> measures, RepeatStructure repeats) =>
      orderOfMeasures(sequence(measures.length, repeats), measures);

  /// Written measure indices in the order they are played.
  List<int> sequence(int n, RepeatStructure repeats) => Roadmap.fromMarks(n, repeats).play();

  /// Order of the measures played within [first]..[last] only, using the
  /// marks that fall inside that range.
  List<int> sequenceWithin(int first, int last, RepeatStructure repeats) {
    final marks = <RepeatMark>[];
    for (final m in repeats.marks) {
      if (m.measure < first || m.measure > last) continue;
      final at = m.measure - first;
      marks.add(switch (m) {
        RepeatStart() => RepeatStart(at),
        RepeatEnd() => RepeatEnd(at, times: m.times),
        Volta() => Volta(at, (m.lastMeasure > last ? last : m.lastMeasure) - first, m.passes),
        Segno() => Segno(at),
        Coda() => Coda(at),
        Fine() => Fine(at),
        ToCoda() => ToCoda(at),
        DaCapo() => DaCapo(at, al: m.al),
        DalSegno() => DalSegno(at, al: m.al),
      });
    }
    return [for (final m in sequence(last - first + 1, RepeatStructure(marks))) m + first];
  }
}

/// Segments for measures played in [seq] order. A segment's pass counts how
/// many times its measures have been played so far.
PlaybackOrder orderOfMeasures(List<int> seq, List<MeasureInfo> measures) {
  if (measures.isEmpty) return const PlaybackOrder([]);
  final segments = <PlaybackSegment>[];
  final played = List.filled(measures.length, 0);
  var perf = measures.first.start;
  for (final m in seq) {
    played[m]++;
    final pass = played[m];
    final last = segments.isEmpty ? null : segments.last;
    if (last != null && last.lastMeasure == m - 1 && last.pass == pass) {
      segments[segments.length - 1] = PlaybackSegment(
        firstMeasure: last.firstMeasure,
        lastMeasure: m,
        pass: pass,
        performanceStart: last.performanceStart,
      );
    } else {
      segments.add(PlaybackSegment(firstMeasure: m, lastMeasure: m, pass: pass, performanceStart: perf));
    }
    perf += measures[m].length;
  }
  return PlaybackOrder(segments);
}
