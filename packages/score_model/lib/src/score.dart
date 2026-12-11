import 'notation.dart';
import 'performance.dart';
import 'pitch.dart';
import 'repeats.dart';
import 'time.dart';

typedef PartId = String;

enum SourceFormat { midi, musicXml, museScore, abc, generated }

class ScoreMeta {
  const ScoreMeta({
    this.title = '',
    this.composer = '',
    this.arranger = '',
    this.copyright = '',
    this.source = SourceFormat.generated,
    this.sourceName,
  });

  final String title;
  final String composer;
  final String arranger;
  final String copyright;
  final SourceFormat source;
  final String? sourceName;

  ScoreMeta copyWith({String? title, String? composer, SourceFormat? source, String? sourceName}) => ScoreMeta(
    title: title ?? this.title,
    composer: composer ?? this.composer,
    arranger: arranger,
    copyright: copyright,
    source: source ?? this.source,
    sourceName: sourceName ?? this.sourceName,
  );
}

class Part {
  const Part({
    required this.id,
    required this.name,
    required this.staves,
    required this.notes,
    this.controls = const [],
    this.abbreviation = '',
    this.midiProgram,
    this.midiChannel,
    this.transposeChromatic = 0,
  });

  final PartId id;
  final String name;
  final String abbreviation;

  /// General MIDI program 0..127 when known.
  final int? midiProgram;
  final int? midiChannel;

  /// Written to sounding interval in semitones (-2 for a B flat instrument).
  final int transposeChromatic;

  final List<Staff> staves;

  /// Sorted by start, then pitch.
  final List<NoteEvent> notes;
  final List<ControlEvent> controls;

  Iterable<RoleId> get roles => notes.map((n) => n.role).toSet();

  Part copyWith({
    PartId? id,
    String? name,
    List<Staff>? staves,
    List<NoteEvent>? notes,
    List<ControlEvent>? controls,
    int? midiProgram,
    int? midiChannel,
    int? transposeChromatic,
  }) => Part(
    id: id ?? this.id,
    name: name ?? this.name,
    abbreviation: abbreviation,
    staves: staves ?? this.staves,
    notes: notes ?? this.notes,
    controls: controls ?? this.controls,
    midiProgram: midiProgram ?? this.midiProgram,
    midiChannel: midiChannel ?? this.midiChannel,
    transposeChromatic: transposeChromatic ?? this.transposeChromatic,
  );
}

class Score {
  Score({
    required this.meta,
    required this.ticksPerQuarter,
    required this.measures,
    required this.parts,
    required this.tempoMap,
    PlaybackOrder? playbackOrder,
    this.repeats = RepeatStructure.none,
  }) : playbackOrder = playbackOrder ?? identityOrder(measures);

  static const schemaVersion = 3;

  final ScoreMeta meta;
  final int ticksPerQuarter;
  final List<MeasureInfo> measures;
  final List<Part> parts;

  /// On the performance timeline.
  final TempoMap tempoMap;
  final RepeatStructure repeats;
  final PlaybackOrder playbackOrder;

  static PlaybackOrder identityOrder(List<MeasureInfo> measures) => PlaybackOrder([
    if (measures.isNotEmpty)
      PlaybackSegment(
        firstMeasure: 0,
        lastMeasure: measures.length - 1,
        pass: 1,
        performanceStart: measures.first.start,
      ),
  ]);

  Part part(PartId id) => parts.firstWhere((p) => p.id == id);

  Part? partOrNull(PartId id) {
    for (final p in parts) {
      if (p.id == id) return p;
    }
    return null;
  }

  Score copyWith({
    ScoreMeta? meta,
    List<MeasureInfo>? measures,
    List<Part>? parts,
    TempoMap? tempoMap,
    RepeatStructure? repeats,
    PlaybackOrder? playbackOrder,
  }) {
    if (measures != null && playbackOrder == null && this.playbackOrder.segments.length > 1) {
      throw ArgumentError('Pass playbackOrder with measures when the score repeats');
    }
    return Score(
      meta: meta ?? this.meta,
      ticksPerQuarter: ticksPerQuarter,
      measures: measures ?? this.measures,
      parts: parts ?? this.parts,
      tempoMap: tempoMap ?? this.tempoMap,
      repeats: repeats ?? this.repeats,
      playbackOrder: playbackOrder ?? (measures == null ? this.playbackOrder : null),
    );
  }

  Score mapParts(Part Function(Part) f) => copyWith(parts: [for (final p in parts) f(p)]);

  late final List<UnrolledMeasure> unrolledMeasures = () {
    final out = <UnrolledMeasure>[];
    for (final seg in playbackOrder.segments) {
      var t = seg.performanceStart;
      for (var m = seg.firstMeasure; m <= seg.lastMeasure; m++) {
        out.add(UnrolledMeasure(measure: m, pass: seg.pass, performanceStart: t, length: measures[m].length));
        t += measures[m].length;
      }
    }
    return out;
  }();

  late final Tick performanceEnd = () {
    var end = unrolledMeasures.isEmpty ? 0 : unrolledMeasures.last.performanceEnd;
    for (final p in parts) {
      for (final n in p.notes) {
        if (n.end > end) end = n.end;
      }
    }
    return end;
  }();

  double get durationSeconds => tempoMap.secondsAt(performanceEnd);

  late final List<TimeSignature> _times = () {
    var t = TimeSignature.common;
    return [for (final m in measures) t = m.time ?? t];
  }();

  late final List<KeySignature> _keys = () {
    var k = KeySignature.cMajor;
    return [for (final m in measures) k = m.key ?? k];
  }();

  TimeSignature timeAt(int measureIndex) => measureIndex < 0 ? TimeSignature.common : _times[measureIndex];

  KeySignature keyAt(int measureIndex) => measureIndex < 0 ? KeySignature.cMajor : _keys[measureIndex];

  /// Unrolled measure covering a performance tick, or null past the end.
  UnrolledMeasure? unrolledAt(num tick) {
    final list = unrolledMeasures;
    var lo = 0, hi = list.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final m = list[mid];
      if (tick < m.performanceStart) {
        hi = mid - 1;
      } else if (tick >= m.performanceEnd) {
        lo = mid + 1;
      } else {
        return m;
      }
    }
    return null;
  }

  /// Beat grid on the performance timeline, for metronome and count-in.
  Iterable<({Tick at, bool downbeat})> beats() sync* {
    for (final u in unrolledMeasures) {
      final ts = timeAt(u.measure);
      final counted = ts.beatTicks(ticksPerQuarter);
      final beat = counted > 0 ? counted : 1;
      // A pickup counts back from the barline and has no downbeat; later short bars count forward.
      final pickup = u.length < ts.measureTicks(ticksPerQuarter) && u.measure == 0;
      for (var t = pickup ? u.length % beat : 0; t < u.length; t += beat) {
        yield (at: u.performanceStart + t, downbeat: !pickup && t == 0);
      }
    }
  }

  PitchRange? pitchRange({PartId? part, Set<RoleId>? roles}) => PitchRange.cover([
    for (final p in parts)
      if (part == null || p.id == part)
        for (final n in p.notes)
          if (roles == null || roles.contains(n.role)) n.pitch,
  ]);

  late final ScoreIndex index = ScoreIndex._(this);
}

/// Where a note head lives in the notation layer.
class HeadLocation {
  const HeadLocation(this.part, this.staff, this.measure, this.voice, this.element, this.head);
  final int part;
  final int staff;
  final int measure;
  final int voice;
  final int element;
  final int head;
}

class ScoreIndex {
  ScoreIndex._(this._score);
  final Score _score;

  late final Map<NoteHeadId, HeadLocation> _heads = () {
    final out = <NoteHeadId, HeadLocation>{};
    final parts = _score.parts;
    for (var p = 0; p < parts.length; p++) {
      final staves = parts[p].staves;
      for (var s = 0; s < staves.length; s++) {
        final measures = staves[s].measures;
        for (var m = 0; m < measures.length; m++) {
          final voices = measures[m].voices;
          for (var v = 0; v < voices.length; v++) {
            final els = voices[v].elements;
            for (var e = 0; e < els.length; e++) {
              final el = els[e];
              if (el is Chord) {
                for (var h = 0; h < el.heads.length; h++) {
                  out[el.heads[h].id] = HeadLocation(p, s, m, v, e, h);
                }
              }
            }
          }
        }
      }
    }
    return out;
  }();

  late final Map<NoteHeadId, List<NoteEvent>> _eventsByHead = () {
    final out = <NoteHeadId, List<NoteEvent>>{};
    for (final p in _score.parts) {
      for (final n in p.notes) {
        if (n.head != null) (out[n.head!] ??= []).add(n);
      }
    }
    return out;
  }();

  HeadLocation? locate(NoteHeadId id) => _heads[id];

  NoteHead? head(NoteHeadId id) {
    final loc = _heads[id];
    if (loc == null) return null;
    final el =
        _score.parts[loc.part].staves[loc.staff].measures[loc.measure].voices[loc.voice].elements[loc.element] as Chord;
    return el.heads[loc.head];
  }

  Chord? chordOf(NoteHeadId id) {
    final loc = _heads[id];
    if (loc == null) return null;
    return _score.parts[loc.part].staves[loc.staff].measures[loc.measure].voices[loc.voice].elements[loc.element]
        as Chord;
  }

  /// Performance events (one per pass) sounding this head.
  List<NoteEvent> eventsOf(NoteHeadId id) => _eventsByHead[id] ?? const [];
}
