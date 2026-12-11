import 'notation.dart';
import 'performance.dart';
import 'pitch.dart';
import 'score.dart';
import 'time.dart';

class _Item {
  _Item(this.heads, this.ticks, this.fingers, this.velocity, this.ornament, this.grace, this.articulations);
  final List<Spelling> heads; // empty = rest
  final Tick ticks;
  final List<int?> fingers;
  final int velocity;
  final bool ornament;
  final bool grace;
  final Set<Articulation> articulations;
}

class _PartDraft {
  _PartDraft(this.id, this.name, this.clefs, this.program);
  final PartId id;
  final String name;
  final List<Clef> clefs;
  final int? program;
  final Map<(int, int), List<_Item>> voices = {};
}

/// Builds both layers of a simple score from sequential notes. Notes that
/// cross a barline are split and tied. No repeats.
class ScoreBuilder {
  ScoreBuilder({
    this.ticksPerQuarter = 480,
    this.time = TimeSignature.common,
    this.key = KeySignature.cMajor,
    this.bpm = 100,
    this.title = '',
    this.pickupTicks = 0,
  });

  final int ticksPerQuarter;
  final TimeSignature time;
  final KeySignature key;
  final double bpm;
  final String title;
  final Tick pickupTicks;
  final _parts = <_PartDraft>[];

  /// Returns the part index.
  int addPart(String name, {List<Clef> staves = const [Clef.treble], int? program, PartId? id}) {
    _parts.add(_PartDraft(id ?? 'P${_parts.length + 1}', name, staves, program));
    return _parts.length - 1;
  }

  List<_Item> _voice(int part, int staff, int voice) => _parts[part].voices.putIfAbsent((staff, voice), () => []);

  /// Appends a chord. [pitches] may be MIDI numbers (spelled in the key) or [Spelling]s.
  void chord(
    List<Object> pitches,
    double quarters, {
    int part = 0,
    int staff = 0,
    int voice = 1,
    List<int?>? fingers,
    int velocity = 80,
    bool ornament = false,
    bool grace = false,
    Set<Articulation> articulations = const {},
  }) {
    if (fingers != null && fingers.length != pitches.length) {
      throw ArgumentError.value(fingers, 'fingers', 'needs one entry per pitch');
    }
    final ticks = grace ? 0 : (quarters * ticksPerQuarter).round();
    if (!grace && ticks <= 0) throw ArgumentError.value(quarters, 'quarters', 'must be at least one tick long');
    final pairs = [
      for (var i = 0; i < pitches.length; i++)
        (
          pitches[i] is Spelling ? pitches[i] as Spelling : Spelling.fromPitch(pitches[i] as int, fifths: key.fifths),
          fingers?[i],
        ),
    ]..sort((a, b) => a.$1.pitch.compareTo(b.$1.pitch));
    _voice(part, staff, voice).add(
      _Item(
        [for (final p in pairs) p.$1],
        ticks,
        [for (final p in pairs) p.$2],
        velocity,
        ornament || grace,
        grace,
        articulations,
      ),
    );
  }

  void note(
    Object pitch,
    double quarters, {
    int part = 0,
    int staff = 0,
    int voice = 1,
    int? finger,
    int velocity = 80,
  }) => chord([pitch], quarters, part: part, staff: staff, voice: voice, fingers: [finger], velocity: velocity);

  void rest(double quarters, {int part = 0, int staff = 0, int voice = 1}) => _voice(
    part,
    staff,
    voice,
  ).add(_Item(const [], (quarters * ticksPerQuarter).round(), const [], 0, false, false, const {}));

  Score build() {
    var total = 0;
    for (final p in _parts) {
      for (final items in p.voices.values) {
        // A trailing grace note needs a bar to sit in.
        final len = items.fold<int>(0, (a, i) => a + i.ticks) + (items.isNotEmpty && items.last.grace ? 1 : 0);
        if (len > total) total = len;
      }
    }
    final measureLen = time.measureTicks(ticksPerQuarter);
    final measures = <MeasureInfo>[];
    var t = 0;
    if (pickupTicks > 0) {
      measures.add(
        MeasureInfo(index: 0, number: '0', start: 0, length: pickupTicks, time: time, key: key, implicit: true),
      );
      t = pickupTicks;
    }
    while (t < total || measures.isEmpty) {
      final i = measures.length;
      measures.add(
        MeasureInfo(
          index: i,
          number: '${pickupTicks > 0 ? i : i + 1}',
          start: t,
          length: measureLen,
          time: i == 0 ? time : null,
          key: i == 0 ? key : null,
        ),
      );
      t += measureLen;
    }

    var headId = 1, eventId = 1;
    final parts = <Part>[];
    for (final draft in _parts) {
      final staffMeasures = [
        for (var s = 0; s < draft.clefs.length; s++) [for (var m = 0; m < measures.length; m++) <Voice>[]],
      ];
      final events = <NoteEvent>[];
      final voiceKeys = draft.voices.keys.toList()..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
      for (final (staff, voiceNo) in voiceKeys) {
        final perMeasure = [for (final _ in measures) <Element>[]];
        // Real content end per measure, slack included, so padding starts where the events end.
        final ends = List<int>.filled(measures.length, 0);
        var cursor = 0;
        for (final item in draft.voices[(staff, voiceNo)]!) {
          var remaining = item.ticks;
          var at = cursor;
          final firstIds = <int>[];
          var first = true;
          if (item.grace) {
            final mi = _measureAt(measures, at);
            final heads = [
              for (var h = 0; h < item.heads.length; h++)
                NoteHead(id: headId++, spelling: item.heads[h], finger: item.fingers[h]),
            ];
            perMeasure[mi].add(
              Chord(
                offset: at - measures[mi].start,
                duration: const NotatedDuration(NoteValue.eighth),
                heads: heads,
                grace: true,
              ),
            );
            ends[mi] = at - measures[mi].start;
            for (final h in heads) {
              events.add(
                NoteEvent(
                  id: eventId++,
                  pitch: h.spelling.pitch,
                  start: at,
                  duration: ticksPerQuarter ~/ 8,
                  velocity: item.velocity,
                  head: h.id,
                  ornament: true,
                  staff: staff,
                  voice: voiceNo,
                ),
              );
            }
            continue;
          }
          while (remaining > 0) {
            final mi = _measureAt(measures, at);
            final room = measures[mi].end - at;
            final take = remaining < room ? remaining : room;
            final parts = splitTicks(take, ticksPerQuarter);
            if (parts.isEmpty && item.heads.isEmpty) {
              at += take;
              remaining -= take;
              continue;
            }
            if (parts.isEmpty) throw ArgumentError('Cannot notate $take ticks at $ticksPerQuarter ppq');
            // Ticks no plain value covers ride on the last piece.
            final slack = take - parts.fold<int>(0, (a, d) => a + d.ticks(ticksPerQuarter));
            for (var k = 0; k < parts.length; k++) {
              final piece = parts[k];
              final pieceTicks = piece.ticks(ticksPerQuarter) + (k == parts.length - 1 ? slack : 0);
              final more = remaining - pieceTicks > 0;
              if (item.heads.isEmpty) {
                perMeasure[mi].add(Rest(offset: at - measures[mi].start, duration: piece));
              } else {
                final heads = <NoteHead>[];
                for (var h = 0; h < item.heads.length; h++) {
                  final tie = switch ((first, more)) {
                    (true, true) => TieRole.start,
                    (true, false) => TieRole.none,
                    (false, true) => TieRole.both,
                    (false, false) => TieRole.stop,
                  };
                  final id = headId++;
                  if (first) firstIds.add(id);
                  heads.add(
                    NoteHead(id: id, spelling: item.heads[h], tie: tie, finger: first ? item.fingers[h] : null),
                  );
                }
                perMeasure[mi].add(
                  Chord(
                    offset: at - measures[mi].start,
                    duration: piece,
                    heads: heads,
                    articulations: first ? item.articulations : const {},
                  ),
                );
              }
              first = false;
              at += pieceTicks;
              remaining -= pieceTicks;
              ends[mi] = at - measures[mi].start;
            }
          }
          for (var h = 0; h < item.heads.length; h++) {
            events.add(
              NoteEvent(
                id: eventId++,
                pitch: item.heads[h].pitch + 0,
                start: cursor,
                duration: item.ticks,
                velocity: item.velocity,
                head: firstIds[h],
                ornament: item.ornament,
                staff: staff,
                voice: voiceNo,
              ),
            );
          }
          cursor += item.ticks;
        }
        for (var m = 0; m < measures.length; m++) {
          final els = perMeasure[m];
          if (els.isEmpty && voiceNo == 1) {
            els.add(Rest(offset: 0, duration: _wholeRest(measures[m].length), wholeMeasure: true));
          } else if (ends[m] < measures[m].length && els.isNotEmpty) {
            var off = ends[m];
            for (final d in splitTicks(measures[m].length - ends[m], ticksPerQuarter)) {
              els.add(Rest(offset: off, duration: d, hidden: voiceNo != 1));
              off += d.ticks(ticksPerQuarter);
            }
          }
          if (els.isNotEmpty) staffMeasures[staff][m].add(Voice(voiceNo, els));
        }
      }
      events.sort((a, b) => a.start != b.start ? a.start - b.start : a.pitch - b.pitch);
      parts.add(
        Part(
          id: draft.id,
          name: draft.name,
          midiProgram: draft.program,
          staves: [
            for (var s = 0; s < draft.clefs.length; s++)
              Staff(
                index: s,
                clef: draft.clefs[s],
                measures: [
                  for (var m = 0; m < measures.length; m++)
                    StaffMeasure(
                      index: m,
                      voices: staffMeasures[s][m].isEmpty
                          ? [
                              Voice(1, [Rest(offset: 0, duration: _wholeRest(measures[m].length), wholeMeasure: true)]),
                            ]
                          : staffMeasures[s][m],
                    ),
                ],
              ),
          ],
          notes: events,
        ),
      );
    }
    return Score(
      meta: ScoreMeta(title: title),
      ticksPerQuarter: ticksPerQuarter,
      measures: measures,
      parts: parts,
      tempoMap: TempoMap.constant(ticksPerQuarter, bpm),
    );
  }

  NotatedDuration _wholeRest(Tick length) {
    final fit = splitTicks(length, ticksPerQuarter);
    return fit.length == 1 ? fit.first : const NotatedDuration(NoteValue.whole);
  }

  static int _measureAt(List<MeasureInfo> measures, Tick t) {
    var lo = 0, hi = measures.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (measures[mid].start <= t) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }
}

/// Splits a tick length into written durations (longest first), using dots
/// where they fit. Lengths that are not a sum of plain values fall back to
/// the closest 128th.
List<NotatedDuration> splitTicks(Tick ticks, int ticksPerQuarter) {
  final out = <NotatedDuration>[];
  var rest = ticks;
  final values = NoteValue.values;
  while (rest > 0) {
    NotatedDuration? best;
    for (final v in values) {
      for (var dots = 2; dots >= 0; dots--) {
        final d = NotatedDuration(v, dots: dots);
        if (d.ticks(ticksPerQuarter) <= rest &&
            (best == null || d.ticks(ticksPerQuarter) > best.ticks(ticksPerQuarter))) {
          best = d;
        }
      }
    }
    if (best == null || best.ticks(ticksPerQuarter) == 0) break;
    out.add(best);
    rest -= best.ticks(ticksPerQuarter);
  }
  return out;
}
