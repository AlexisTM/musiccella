import 'dart:convert';

import 'notation.dart';
import 'performance.dart';
import 'pitch.dart';
import 'repeats.dart';
import 'score.dart';
import 'time.dart';

class SchemaMismatch implements Exception {
  SchemaMismatch(this.found);
  final int? found;
  @override
  String toString() => 'Score schema $found, expected ${Score.schemaVersion}';
}

typedef JsonMap = Map<String, Object?>;

/// JSON form of a [Score], used for the on-disk cache and golden files.
abstract final class ScoreCodec {
  static String encodeString(Score s) => jsonEncode(encode(s));
  static Score decodeString(String s) => decode(jsonDecode(s) as JsonMap);

  static JsonMap encode(Score s) => {
    'schema': Score.schemaVersion,
    'meta': _meta(s.meta),
    'ppq': s.ticksPerQuarter,
    'measures': [for (final m in s.measures) encodeMeasure(m)],
    'tempo': s.tempoMap.toJson(),
    'repeats': [for (final r in s.repeats.marks) _repeat(r)],
    'order': s.playbackOrder.toJson(),
    'parts': [for (final p in s.parts) encodePart(p)],
  };

  static Score decode(JsonMap j) {
    final schema = j['schema'] as int?;
    if (schema != Score.schemaVersion) throw SchemaMismatch(schema);
    return Score(
      meta: _metaFrom(j['meta'] as JsonMap),
      ticksPerQuarter: j['ppq'] as int,
      measures: [for (final m in j['measures'] as List) decodeMeasure(m as JsonMap)],
      tempoMap: TempoMap.fromJson(j['tempo'] as JsonMap),
      repeats: RepeatStructure([for (final r in j['repeats'] as List) _repeatFrom(r as JsonMap)]),
      playbackOrder: PlaybackOrder.fromJson(j['order'] as JsonMap),
      parts: [for (final p in j['parts'] as List) decodePart(p as JsonMap)],
    );
  }

  static JsonMap _meta(ScoreMeta m) => {
    'title': m.title,
    'composer': m.composer,
    'arranger': m.arranger,
    'copyright': m.copyright,
    'source': m.source.name,
    'sourceName': m.sourceName,
  };

  static ScoreMeta _metaFrom(JsonMap j) => ScoreMeta(
    title: j['title'] as String? ?? '',
    composer: j['composer'] as String? ?? '',
    arranger: j['arranger'] as String? ?? '',
    copyright: j['copyright'] as String? ?? '',
    source: SourceFormat.values.byName(j['source'] as String),
    sourceName: j['sourceName'] as String?,
  );

  static JsonMap encodeMeasure(MeasureInfo m) => {
    'i': m.index,
    'n': m.number,
    's': m.start,
    'l': m.length,
    if (m.time != null) 'time': m.time!.toJson(),
    if (m.key != null) 'key': m.key!.toJson(),
    if (m.implicit) 'implicit': true,
  };

  static MeasureInfo decodeMeasure(JsonMap j) => MeasureInfo(
    index: j['i'] as int,
    number: j['n'] as String,
    start: j['s'] as int,
    length: j['l'] as int,
    time: j['time'] == null ? null : TimeSignature.fromJson(j['time'] as JsonMap),
    key: j['key'] == null ? null : KeySignature.fromJson(j['key'] as JsonMap),
    implicit: j['implicit'] as bool? ?? false,
  );

  static JsonMap _repeat(RepeatMark r) => switch (r) {
    RepeatStart() => {'t': 'start', 'm': r.measure},
    RepeatEnd() => {'t': 'end', 'm': r.measure, 'times': r.times},
    Volta() => {'t': 'volta', 'm': r.measure, 'last': r.lastMeasure, 'passes': r.passes.toList()..sort()},
    Segno() => {'t': 'segno', 'm': r.measure},
    Coda() => {'t': 'coda', 'm': r.measure},
    Fine() => {'t': 'fine', 'm': r.measure},
    ToCoda() => {'t': 'tocoda', 'm': r.measure},
    DaCapo() => {'t': 'dc', 'm': r.measure, 'al': r.al.name},
    DalSegno() => {'t': 'ds', 'm': r.measure, 'al': r.al.name},
  };

  static RepeatMark _repeatFrom(JsonMap j) {
    final m = j['m'] as int;
    return switch (j['t']) {
      'start' => RepeatStart(m),
      'end' => RepeatEnd(m, times: j['times'] as int),
      'volta' => Volta(m, j['last'] as int, {for (final p in j['passes'] as List) p as int}),
      'segno' => Segno(m),
      'coda' => Coda(m),
      'fine' => Fine(m),
      'tocoda' => ToCoda(m),
      'dc' => DaCapo(m, al: JumpTarget.values.byName(j['al'] as String)),
      'ds' => DalSegno(m, al: JumpTarget.values.byName(j['al'] as String)),
      final t => throw FormatException('Unknown repeat mark $t'),
    };
  }

  static JsonMap encodePart(Part p) => {
    'id': p.id,
    'name': p.name,
    if (p.abbreviation.isNotEmpty) 'abbr': p.abbreviation,
    if (p.midiProgram != null) 'program': p.midiProgram,
    if (p.midiChannel != null) 'channel': p.midiChannel,
    if (p.transposeChromatic != 0) 'transpose': p.transposeChromatic,
    'staves': [for (final s in p.staves) encodeStaff(s)],
    'notes': [for (final n in p.notes) n.toJson()],
    'controls': [for (final c in p.controls) c.toJson()],
  };

  static Part decodePart(JsonMap j) => Part(
    id: j['id'] as String,
    name: j['name'] as String,
    abbreviation: j['abbr'] as String? ?? '',
    midiProgram: j['program'] as int?,
    midiChannel: j['channel'] as int?,
    transposeChromatic: j['transpose'] as int? ?? 0,
    staves: [for (final s in j['staves'] as List) decodeStaff(s as JsonMap)],
    notes: [for (final n in j['notes'] as List) NoteEvent.fromJson(n as JsonMap)],
    controls: [for (final c in j['controls'] as List) ControlEvent.fromJson(c as JsonMap)],
  );

  static JsonMap encodeStaff(Staff s) => {
    'i': s.index,
    'clef': s.clef.toJson(),
    if (s.lines != 5) 'lines': s.lines,
    'measures': [
      for (final m in s.measures)
        {
          'i': m.index,
          if (m.clefChanges.isNotEmpty)
            'clefs': [
              for (final c in m.clefChanges) {'o': c.offset, 'clef': c.clef.toJson()},
            ],
          'voices': [
            for (final v in m.voices)
              {
                'n': v.number,
                'e': [for (final e in v.elements) encodeElement(e)],
              },
          ],
        },
    ],
    'directions': [for (final d in s.directions) _direction(d)],
  };

  static Staff decodeStaff(JsonMap j) => Staff(
    index: j['i'] as int,
    clef: Clef.fromJson(j['clef'] as JsonMap),
    lines: j['lines'] as int? ?? 5,
    measures: [
      for (final m in (j['measures'] as List).cast<JsonMap>())
        StaffMeasure(
          index: m['i'] as int,
          clefChanges: [
            for (final c in (m['clefs'] as List? ?? const []).cast<JsonMap>())
              ClefChange(c['o'] as int, Clef.fromJson(c['clef'] as JsonMap)),
          ],
          voices: [
            for (final v in (m['voices'] as List).cast<JsonMap>())
              Voice(v['n'] as int, [for (final e in v['e'] as List) decodeElement(e as JsonMap)]),
          ],
        ),
    ],
    directions: [for (final d in j['directions'] as List) _directionFrom(d as JsonMap)],
  );

  static JsonMap encodeElement(Element e) => switch (e) {
    Chord() => {
      'o': e.offset,
      'd': e.duration.toJson(),
      'h': [
        for (final h in e.heads)
          {
            'id': h.id,
            's': h.spelling.step.name,
            'oct': h.spelling.octave,
            if (h.spelling.alter != 0) 'alt': h.spelling.alter,
            if (h.spelling.showAccidental != null) 'acc': h.spelling.showAccidental,
            if (h.tie != TieRole.none) 'tie': h.tie.name,
            if (h.finger != null) 'f': h.finger,
          },
      ],
      if (e.grace) 'grace': true,
      if (e.graceSlash) 'slash': true,
      if (e.articulations.isNotEmpty) 'art': [for (final a in e.articulations) a.name]..sort(),
      if (e.ornament != null) 'orn': e.ornament!.name,
      if (e.beam != BeamRole.none) 'beam': e.beam.name,
      if (e.tuplet != null) 'tup': e.tuplet!.toJson(),
      if (e.stem != null) 'stem': e.stem!.name,
      if (e.lyrics.isNotEmpty) 'lyr': [for (final l in e.lyrics) l.toJson()],
    },
    Rest() => {
      'rest': true,
      'o': e.offset,
      'd': e.duration.toJson(),
      if (e.wholeMeasure) 'whole': true,
      if (e.hidden) 'hidden': true,
      if (e.tuplet != null) 'tup': e.tuplet!.toJson(),
    },
  };

  static Element decodeElement(JsonMap j) {
    final offset = j['o'] as int;
    final duration = NotatedDuration.fromJson(j['d'] as JsonMap);
    final tup = j['tup'] == null ? null : TupletRef.fromJson(j['tup'] as JsonMap);
    if (j['rest'] == true) {
      return Rest(
        offset: offset,
        duration: duration,
        wholeMeasure: j['whole'] as bool? ?? false,
        hidden: j['hidden'] as bool? ?? false,
        tuplet: tup,
      );
    }
    return Chord(
      offset: offset,
      duration: duration,
      heads: [
        for (final h in (j['h'] as List).cast<JsonMap>())
          NoteHead(
            id: h['id'] as int,
            spelling: Spelling(
              Step.values.byName(h['s'] as String),
              h['oct'] as int,
              h['alt'] as int? ?? 0,
              h['acc'] as bool?,
            ),
            tie: h['tie'] == null ? TieRole.none : TieRole.values.byName(h['tie'] as String),
            finger: h['f'] as int?,
          ),
      ],
      grace: j['grace'] as bool? ?? false,
      graceSlash: j['slash'] as bool? ?? false,
      articulations: {for (final a in j['art'] as List? ?? const []) Articulation.values.byName(a as String)},
      ornament: j['orn'] == null ? null : Ornament.values.byName(j['orn'] as String),
      beam: j['beam'] == null ? BeamRole.none : BeamRole.values.byName(j['beam'] as String),
      tuplet: tup,
      stem: j['stem'] == null ? null : StemDirection.values.byName(j['stem'] as String),
      lyrics: [for (final l in (j['lyr'] as List? ?? const []).cast<JsonMap>()) Lyric.fromJson(l)],
    );
  }

  static JsonMap _direction(Direction d) => {
    'at': d.at,
    'k': d.kind.name,
    if (d.text != null) 'text': d.text,
    if (d.pedal != null) 'pedal': d.pedal!.name,
    if (d.pedalKind != ControlKind.sustain) 'pedalKind': d.pedalKind.name,
    if (d.bpm != null) 'bpm': d.bpm,
    if (d.beatUnit != null) 'unit': d.beatUnit!.toJson(),
  };

  static Direction _directionFrom(JsonMap j) => Direction(
    at: j['at'] as int,
    kind: DirectionKind.values.byName(j['k'] as String),
    text: j['text'] as String?,
    pedal: j['pedal'] == null ? null : PedalMark.values.byName(j['pedal'] as String),
    pedalKind: j['pedalKind'] == null ? ControlKind.sustain : ControlKind.values.byName(j['pedalKind'] as String),
    bpm: (j['bpm'] as num?)?.toDouble(),
    beatUnit: j['unit'] == null ? null : NotatedDuration.fromJson(j['unit'] as JsonMap),
  );
}
