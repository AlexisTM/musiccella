import 'package:score_model/score_model.dart';

import 'frac.dart';
import 'performance_deriver.dart' show HeadSound;
import 'repeat_unroller.dart';
import 'roadmap.dart';

class DraftHead {
  DraftHead(this.spelling, {this.tieStart = false, this.finger, this.stringNumber, this.fret});
  Spelling spelling;
  bool tieStart;
  int? finger;

  /// Fretted position from tablature, string 1 the highest.
  int? stringNumber;
  int? fret;

  /// Semitones the sound differs from the written note (ottava lines).
  int shift = 0;

  /// Sounding pitch that ignores the written note (percussion).
  int? soundingPitch;

  /// Shown but not played (cue notes, notes set not to play).
  bool silent = false;

  /// The head this one is tied to, when the file names it.
  DraftHead? tieTo;
}

class DraftElement {
  DraftElement({
    required this.measure,
    required this.offset,
    required this.length,
    required this.notated,
    List<DraftHead>? heads,
    this.voice = 1,
    this.grace = false,
    this.graceSlash = false,
    Set<Articulation>? articulations,
    this.ornament,
    this.beam,
    this.tuplet,
    this.tupletKey,
    this.tupletShowNumber = true,
    this.hidden = false,
    this.wholeMeasure = false,
    this.stem,
  }) : heads = heads ?? [],
       articulations = articulations ?? {};

  int measure;
  Frac offset;

  /// Time taken on the written timeline in quarters; zero for grace notes.
  Frac length;
  NotatedDuration notated;
  final List<DraftHead> heads;
  int voice;
  bool grace;
  bool graceSlash;
  final Set<Articulation> articulations;
  Ornament? ornament;

  /// Null lets the builder decide (auto beaming or none).
  BeamRole? beam;
  TupletRatio? tuplet;
  Object? tupletKey;
  bool tupletShowNumber;
  bool hidden;
  bool wholeMeasure;
  StemDirection? stem;

  /// Syllables sung on this chord.
  final lyrics = <Lyric>[];

  bool get isRest => heads.isEmpty;
}

class DraftDirection {
  DraftDirection(
    this.measure,
    this.offset,
    this.kind, {
    this.text,
    this.pedal,
    this.pedalKind = ControlKind.sustain,
    this.bpm,
    this.beatUnit,
  });
  int measure;
  Frac offset;
  final DirectionKind kind;
  final String? text;
  final PedalMark? pedal;
  final ControlKind pedalKind;
  final double? bpm;
  final NotatedDuration? beatUnit;
}

class DraftClef {
  DraftClef(this.measure, this.offset, this.clef);
  final int measure;
  final Frac offset;
  final Clef clef;
}

class DraftStaff {
  Clef clef = Clef.treble;
  int lines = 5;
  final elements = <DraftElement>[];
  final directions = <DraftDirection>[];
  final clefs = <DraftClef>[];
}

class DraftPart {
  DraftPart(this.id, this.name);
  String id;
  String name;
  String abbreviation = '';
  int? program;
  int? channel;
  int transpose = 0;
  final staves = <DraftStaff>[];

  DraftStaff staff(int i) {
    while (staves.length <= i) {
      staves.add(DraftStaff());
    }
    return staves[i];
  }
}

class DraftMeasure {
  TimeSignature? time;
  KeySignature? key;
  bool implicit = false;
  String? number;

  /// Explicit length in quarters; otherwise the longest voice decides.
  Frac? length;
}

enum RepeatWord {
  daCapo,
  daCapoAlFine,
  daCapoAlCoda,
  dalSegno,
  dalSegnoAlFine,
  dalSegnoAlCoda,
  fine,
  toCoda,
  coda,
  segno,
}

/// A roadmap instruction read from words, with the numbered label suffix
/// files use for second segnos and codas (`To Coda II`, `D.S.S.`).
class RoadWord {
  const RoadWord(
    this.kind, {
    this.suffix = '',
    this.al = JumpTarget.none,
    this.alSuffix = '',
    this.playRepeats = false,
  });

  /// One of daCapo, dalSegno, fine, toCoda, coda, segno.
  final RepeatWord kind;

  /// Label suffix of the sign itself or of the segno a D.S. returns to.
  final String suffix;
  final JumpTarget al;
  final String alSuffix;
  final bool playRepeats;
}

String _suffix(String? s) {
  if (s == null || s.isEmpty || s == 'i' || s == '1') return '';
  final n = int.tryParse(s);
  return n == null ? s : 'i' * n;
}

RoadWord? roadWord(String text) {
  final low = text.toLowerCase().replaceAll(r'$', 's');
  final playRepeats = low.contains('with repeat') || low.contains('con rep');
  final t = low.replaceAll(RegExp(r'\(.*?\)'), ' ').replaceAll(RegExp('[^a-z0-9]'), '');
  final jump = RegExp(r'^(dc|dacapo|dss|ds|dalsegnosegno|dalsegno)(i+|\d+)?(?:al(fine|coda)(i+|\d+)?)?$').firstMatch(t);
  if (jump != null) {
    final head = jump[1]!;
    final dc = head.startsWith('d') && head.contains('c') && !head.contains('s');
    final double = head == 'dss' || head == 'dalsegnosegno';
    return RoadWord(
      dc ? RepeatWord.daCapo : RepeatWord.dalSegno,
      suffix: double ? 'ii' : _suffix(jump[2]),
      al: jump[3] == null ? JumpTarget.none : (jump[3] == 'fine' ? JumpTarget.fine : JumpTarget.coda),
      alSuffix: _suffix(jump[4]),
      playRepeats: playRepeats,
    );
  }
  final sign = RegExp(r'^(tocoda|alcoda|dacoda|coda|segno|fine)(i+|\d+)?$').firstMatch(t);
  if (sign == null) return null;
  final kind = switch (sign[1]) {
    'coda' => RepeatWord.coda,
    'segno' => RepeatWord.segno,
    'fine' => RepeatWord.fine,
    _ => RepeatWord.toCoda,
  };
  return RoadWord(kind, suffix: _suffix(sign[2]));
}

RepeatWord? repeatWord(String text) {
  final w = roadWord(text);
  if (w == null) return null;
  return switch ((w.kind, w.al)) {
    (RepeatWord.daCapo, JumpTarget.fine) => RepeatWord.daCapoAlFine,
    (RepeatWord.daCapo, JumpTarget.coda) => RepeatWord.daCapoAlCoda,
    (RepeatWord.dalSegno, JumpTarget.fine) => RepeatWord.dalSegnoAlFine,
    (RepeatWord.dalSegno, JumpTarget.coda) => RepeatWord.dalSegnoAlCoda,
    _ => w.kind,
  };
}

class DraftScore {
  ScoreMeta meta = const ScoreMeta();
  final measures = <DraftMeasure>[];
  final parts = <DraftPart>[];
  final repeats = <RepeatMark>[];

  /// RepeatEnd measures whose pass count came from the file.
  final explicitTimes = <int>{};

  /// Coda signs without a stated role: the last starts the coda, earlier ones jump to it.
  final codaSigns = <int>[];

  /// Tick base the score must be a multiple of (MusicXML divisions).
  int ppqBase = 1;
  int minPpq = 480;
  bool autoBeam = false;

  /// Measure ranges (inclusive) played in this order, each unrolled with its
  /// own repeat marks; set for an ABC part order.
  List<(int, int)>? playRanges;

  /// Labelled markers and jumps when the file names its own targets
  /// (MuseScore labels, numbered codas); null plays the repeat marks.
  List<RoadMarker>? roadMarkers;
  List<RoadJump>? roadJumps;

  /// Measures starting a new section (MuseScore section breaks).
  final sectionStarts = <int>{};

  /// Start measures of voltas drawn without an end hook.
  final hooklessVoltas = <int>{};

  /// Filled by [build]: how heads sound when that differs from their spelling.
  final headSound = <NoteHeadId, HeadSound>{};

  /// Filled by [build]: the head id given to each draft head.
  final headIds = Map<DraftHead, NoteHeadId>.identity();

  DraftMeasure measure(int i) {
    while (measures.length <= i) {
      measures.add(DraftMeasure());
    }
    return measures[i];
  }

  Score build({int? fixedPpq}) {
    var n = measures.length;
    for (final p in parts) {
      for (final s in p.staves) {
        for (final e in s.elements) {
          if (e.measure + 1 > n) n = e.measure + 1;
        }
        for (final d in s.directions) {
          if (d.measure + 1 > n) n = d.measure + 1;
        }
        for (final c in s.clefs) {
          if (c.measure + 1 > n) n = c.measure + 1;
        }
      }
    }
    if (n == 0) n = 1;
    measure(n - 1);

    final times = <TimeSignature>[];
    final nominal = <Frac>[];
    var ts = measures[0].time ?? TimeSignature.common;
    for (var i = 0; i < n; i++) {
      ts = measures[i].time ?? ts;
      times.add(ts);
      nominal.add(Frac(ts.beats * 4, ts.beatType));
    }
    final content = List.filled(n, Frac.zero);
    for (final p in parts) {
      for (final s in p.staves) {
        for (final e in s.elements) {
          final end = e.offset + e.length;
          if (end > content[e.measure]) content[e.measure] = end;
        }
      }
    }
    final lengths = [
      for (var i = 0; i < n; i++) measures[i].length ?? (content[i].isPositive ? content[i] : nominal[i]),
    ];

    var base = ppqBase < 1 ? 1 : ppqBase;
    void add(Frac f) => base = lcm(base, f.den);
    lengths.forEach(add);
    for (final p in parts) {
      for (final s in p.staves) {
        for (final e in s.elements) {
          add(e.offset);
          add(e.length);
          add(notatedQuarters(e.notated));
        }
        for (final d in s.directions) {
          add(d.offset);
        }
        for (final c in s.clefs) {
          add(c.offset);
        }
      }
    }
    final ppq = fixedPpq ?? (base >= minPpq ? base : base * ((minPpq + base - 1) ~/ base));

    final startQ = <Frac>[];
    var acc = Frac.zero;
    for (var i = 0; i < n; i++) {
      startQ.add(acc);
      acc = acc + lengths[i];
    }
    final startT = [for (final f in startQ) f.ticks(ppq)];
    final lenT = [for (var i = 0; i < n; i++) (i + 1 < n ? startT[i + 1] : acc.ticks(ppq)) - startT[i]];
    final pickup = n > 1 && lengths[0] < nominal[0];
    var key = measures[0].key ?? KeySignature.cMajor;
    final infos = <MeasureInfo>[];
    for (var i = 0; i < n; i++) {
      final m = measures[i];
      KeySignature? k;
      if (i == 0) {
        k = key;
      } else if (m.key != null && m.key != key) {
        k = key = m.key!;
      }
      infos.add(
        MeasureInfo(
          index: i,
          number: m.number ?? '${pickup ? i : i + 1}',
          start: startT[i],
          length: lenT[i],
          time: i == 0 || times[i] != times[i - 1] ? times[i] : null,
          key: k,
          implicit: m.implicit || lengths[i] != nominal[i],
        ),
      );
    }

    headIds.clear();
    headSound.clear();
    var nextHead = 1;
    var nextTuplet = 1;
    final builtParts = <Part>[];
    for (final p in parts) {
      if (p.staves.isEmpty) p.staff(0);
      final tieStop = _resolveTies(p, startQ);
      final staves = <Staff>[];
      for (var si = 0; si < p.staves.length; si++) {
        final st = p.staves[si];
        final voiceNums = st.elements.map((e) => e.voice).toSet().toList()..sort();
        final renum = {for (var i = 0; i < voiceNums.length; i++) voiceNums[i]: i + 1};

        final order = <DraftElement, int>{};
        for (var i = 0; i < st.elements.length; i++) {
          order[st.elements[i]] = i;
        }
        int byTime(DraftElement a, DraftElement b) {
          if (a.measure != b.measure) return a.measure - b.measure;
          final c = a.offset.compareTo(b.offset);
          return c != 0 ? c : order[a]! - order[b]!;
        }

        final sorted = [...st.elements]..sort(byTime);

        final perMeasure = [for (var i = 0; i < n; i++) <int, List<DraftElement>>{}];
        for (final e in sorted) {
          perMeasure[e.measure].putIfAbsent(renum[e.voice]!, () => []).add(e);
        }

        final measuresOut = <StaffMeasure>[];
        var clef = st.clef;
        final clefsByMeasure = <int, List<DraftClef>>{};
        for (final c in st.clefs) {
          if (c.measure == 0 && c.offset.isZero) {
            clef = c.clef;
            continue;
          }
          clefsByMeasure.putIfAbsent(c.measure, () => []).add(c);
        }
        final staffClef = clef;
        for (var mi = 0; mi < n; mi++) {
          final changes = <ClefChange>[];
          final cl = [...?clefsByMeasure[mi]]..sort((a, b) => a.offset.compareTo(b.offset));
          for (final c in cl) {
            if (c.clef == clef) continue;
            clef = c.clef;
            changes.add(ClefChange(c.offset.ticks(ppq), c.clef));
          }
          final voices = <Voice>[];
          final vmap = perMeasure[mi];
          for (final vn in vmap.keys.toList()..sort()) {
            final els = vmap[vn]!;
            final tupletRefs = <DraftElement, TupletRef>{};
            var g = <DraftElement>[];
            Object? gk;
            void flushTuplet() {
              if (g.isEmpty) return;
              final id = nextTuplet++;
              for (var i = 0; i < g.length; i++) {
                final pos = g.length == 1
                    ? TupletPosition.only
                    : i == 0
                    ? TupletPosition.start
                    : i == g.length - 1
                    ? TupletPosition.stop
                    : TupletPosition.middle;
                tupletRefs[g[i]] = TupletRef(
                  id,
                  g[i].tuplet ?? TupletRatio.triplet,
                  pos,
                  showNumber: g[i].tupletShowNumber,
                );
              }
              g = [];
              gk = null;
            }

            for (final e in els) {
              if (e.grace) continue;
              if (e.tupletKey == null) {
                flushTuplet();
              } else if (e.tupletKey == gk) {
                g.add(e);
              } else {
                flushTuplet();
                g = [e];
                gk = e.tupletKey;
              }
            }
            flushTuplet();

            final beams = autoBeam
                ? _autoBeams(els, times[mi], ppq, mi == 0 && pickup ? (nominal[0] - lengths[0]).ticks(ppq) : 0)
                : const <DraftElement, BeamRole>{};

            final out = <Element>[];
            var cursor = 0;
            void fill(int from, int to) {
              var at = from;
              for (final d in exactValues(to - from, ppq)) {
                out.add(Rest(offset: at, duration: d, hidden: true));
                at += d.ticks(ppq);
              }
            }

            for (final e in els) {
              final off = e.offset.ticks(ppq);
              if (!e.grace && off > cursor) fill(cursor, off);
              if (e.isRest) {
                out.add(
                  Rest(
                    offset: off,
                    duration: e.wholeMeasure && lenT[mi] > 0 ? splitTicks(lenT[mi], ppq).first : e.notated,
                    wholeMeasure: e.wholeMeasure,
                    hidden: e.hidden,
                    tuplet: tupletRefs[e],
                  ),
                );
              } else {
                final hs = [...e.heads]..sort((a, b) => a.spelling.pitch.compareTo(b.spelling.pitch));
                final heads = <NoteHead>[];
                for (final h in hs) {
                  final id = nextHead++;
                  headIds[h] = id;
                  if (h.shift != 0 || h.soundingPitch != null || h.silent || h.fret != null) {
                    headSound[id] = HeadSound(
                      shift: h.shift,
                      pitch: h.soundingPitch,
                      silent: h.silent,
                      stringNumber: h.stringNumber,
                      fret: h.fret,
                    );
                  }
                  final start = h.tieStart && !e.grace;
                  final stop = tieStop.contains(h);
                  heads.add(
                    NoteHead(
                      id: id,
                      spelling: h.spelling,
                      tie: start && stop
                          ? TieRole.both
                          : start
                          ? TieRole.start
                          : stop
                          ? TieRole.stop
                          : TieRole.none,
                      finger: h.finger,
                    ),
                  );
                }
                out.add(
                  Chord(
                    offset: off,
                    duration: e.notated,
                    heads: heads,
                    grace: e.grace,
                    graceSlash: e.grace && e.graceSlash,
                    articulations: Set.of(e.articulations),
                    ornament: e.ornament,
                    beam: e.beam ?? beams[e] ?? BeamRole.none,
                    tuplet: tupletRefs[e],
                    stem: e.stem,
                    lyrics: List.of(e.lyrics),
                  ),
                );
              }
              final end = e.wholeMeasure ? lenT[mi] : off + e.length.ticks(ppq);
              if (end > cursor) cursor = end;
            }
            if (cursor < lenT[mi] && els.any((e) => !e.grace)) fill(cursor, lenT[mi]);
            voices.add(Voice(vn, out));
          }
          if (voices.isEmpty) {
            voices.add(
              Voice(1, [
                Rest(offset: 0, duration: splitTicks(lenT[mi] > 0 ? lenT[mi] : ppq, ppq).first, wholeMeasure: true),
              ]),
            );
          }
          measuresOut.add(StaffMeasure(index: mi, voices: voices, clefChanges: changes));
        }

        final dirs = [
          for (final d in st.directions)
            Direction(
              at: startT[d.measure.clamp(0, n - 1)] + d.offset.ticks(ppq),
              kind: d.kind,
              text: d.text,
              pedal: d.pedal,
              pedalKind: d.pedalKind,
              bpm: d.bpm,
              beatUnit: d.beatUnit,
            ),
        ];
        final dirOrder = {for (var i = 0; i < dirs.length; i++) dirs[i]: i};
        dirs.sort((a, b) {
          if (a.at != b.at) return a.at - b.at;
          if (a.kind != b.kind) return a.kind.index - b.kind.index;
          final t = (a.text ?? '').compareTo(b.text ?? '');
          if (t != 0) return t;
          return dirOrder[a]! - dirOrder[b]!;
        });
        staves.add(Staff(index: si, clef: staffClef, measures: measuresOut, directions: dirs, lines: st.lines));
      }
      builtParts.add(
        Part(
          id: p.id,
          name: p.name,
          abbreviation: p.abbreviation,
          midiProgram: p.program,
          midiChannel: p.channel,
          transposeChromatic: p.transpose,
          staves: staves,
          notes: const [],
        ),
      );
    }

    final marks = RepeatStructure(_repeatMarks(n));
    final ranges = playRanges;
    List<int>? seq;
    if (roadMarkers != null || roadJumps != null || sectionStarts.isNotEmpty || hooklessVoltas.isNotEmpty) {
      final road = Roadmap(
        n,
        sectionStarts: sectionStarts,
        repeatStarts: {for (final m in marks.of<RepeatStart>()) m.measure},
        repeatEnds: {for (final m in marks.of<RepeatEnd>()) m.measure: m.times},
        voltas: marks.of<Volta>().toList(),
        hooklessVoltas: hooklessVoltas,
        markers: roadMarkers ?? Roadmap.fromMarks(n, marks).markers,
        jumps: roadJumps ?? Roadmap.fromMarks(n, marks).jumps,
      ).play();
      if (!_sameList(road, const RepeatUnroller().sequence(n, marks))) seq = road;
    }
    if (ranges != null && ranges.isNotEmpty) {
      const unroller = RepeatUnroller();
      seq = [
        for (final (a, b) in ranges)
          if (a >= 0 && b < n && a <= b) ...unroller.sequenceWithin(a, b, marks),
      ];
    }
    if (seq != null) {
      final order = orderOfMeasures(seq, infos);
      final identity = order == Score.identityOrder(infos);
      return Score(
        meta: meta,
        ticksPerQuarter: ppq,
        measures: infos,
        parts: builtParts,
        tempoMap: TempoMap(ppq, const []),
        playbackOrder: order,
        repeats: identity ? RepeatStructure.none : marks,
      );
    }
    return Score(
      meta: meta,
      ticksPerQuarter: ppq,
      measures: infos,
      parts: builtParts,
      tempoMap: TempoMap(ppq, const []),
      repeats: marks,
    );
  }

  /// Tie ends matched to tie starts across the part: same staff and voice
  /// first, then the same staff, then another staff (cross-staff notes).
  Set<DraftHead> _resolveTies(DraftPart p, List<Frac> startQ) {
    final stops = Set<DraftHead>.identity();
    final index = <(int, Frac), List<(DraftHead, int, int)>>{};
    final all = <(DraftElement, int)>[];
    for (var si = 0; si < p.staves.length; si++) {
      for (final e in p.staves[si].elements) {
        if (e.grace || e.isRest) continue;
        all.add((e, si));
      }
    }
    Frac abs(DraftElement e) => startQ[e.measure] + e.offset;
    all.sort((a, b) => abs(a.$1).compareTo(abs(b.$1)));
    for (final (e, si) in all) {
      final at = abs(e);
      for (final h in e.heads) {
        index.putIfAbsent((h.spelling.pitch, at), () => []).add((h, si, e.voice));
      }
    }
    for (final (e, si) in all) {
      final end = abs(e) + e.length;
      for (final h in e.heads) {
        if (!h.tieStart) continue;
        final named = h.tieTo;
        if (named != null) {
          stops.add(named);
          continue;
        }
        final cands = [
          for (final c in index[(h.spelling.pitch, end)] ?? const <(DraftHead, int, int)>[])
            if (!stops.contains(c.$1) && !identical(c.$1, h)) c,
        ];
        if (cands.isEmpty) continue;
        final pick =
            cands.where((c) => c.$2 == si && c.$3 == e.voice).firstOrNull ??
            cands.where((c) => c.$2 == si).firstOrNull ??
            cands.first;
        stops.add(pick.$1);
      }
    }
    return stops;
  }

  Map<DraftElement, BeamRole> _autoBeams(List<DraftElement> els, TimeSignature ts, int ppq, int shift) {
    final out = <DraftElement, BeamRole>{};
    final beat = ts.beatTicks(ppq);
    if (beat <= 0) return out;
    var group = <DraftElement>[];
    var groupBeat = -1;
    void flush() {
      if (group.length >= 2) {
        for (var i = 0; i < group.length; i++) {
          out[group[i]] = i == 0
              ? BeamRole.begin
              : i == group.length - 1
              ? BeamRole.end
              : BeamRole.middle;
        }
      }
      group = [];
      groupBeat = -1;
    }

    for (final e in els) {
      if (e.grace) continue;
      if (e.isRest || e.notated.value.beams == 0) {
        flush();
        continue;
      }
      final off = e.offset.ticks(ppq) + shift;
      final len = e.length.ticks(ppq);
      final b = off ~/ beat;
      final endB = (off + (len > 0 ? len : 1) - 1) ~/ beat;
      if (b != endB) {
        flush();
        continue;
      }
      if (b != groupBeat) flush();
      group.add(e);
      groupBeat = b;
    }
    flush();
    return out;
  }

  List<RepeatMark> _repeatMarks(int n) {
    final marks = <RepeatMark>[...repeats];
    for (var i = 0; i < codaSigns.length; i++) {
      marks.add(i == codaSigns.length - 1 ? Coda(codaSigns[i]) : ToCoda(codaSigns[i]));
    }
    final voltas = marks.whereType<Volta>().toList()..sort((a, b) => a.measure - b.measure);
    final groups = <List<Volta>>[];
    for (final v in voltas) {
      if (groups.isNotEmpty && groups.last.last.lastMeasure + 1 == v.measure) {
        groups.last.add(v);
      } else {
        groups.add([v]);
      }
    }
    final out = <RepeatMark>[];
    final seen = <String>{};
    for (var m in marks) {
      if (m.measure < 0 || m.measure >= n) continue;
      if (m is RepeatEnd && !explicitTimes.contains(m.measure)) {
        var times = m.times;
        for (final g in groups) {
          if (m.measure >= g.first.measure && m.measure <= g.last.lastMeasure) {
            for (final v in g) {
              for (final p in v.passes) {
                if (p > times) times = p;
              }
            }
          }
        }
        m = RepeatEnd(m.measure, times: times);
      }
      if (m is Volta && (m.lastMeasure >= n || m.lastMeasure < m.measure)) {
        m = Volta(m.measure, n - 1, m.passes);
      }
      if (seen.add(_markKey(m))) out.add(m);
    }
    out.sort((a, b) => a.measure != b.measure ? a.measure - b.measure : _rank(a) - _rank(b));
    return out;
  }

  static String _markKey(RepeatMark m) => switch (m) {
    RepeatStart() => 'start${m.measure}',
    RepeatEnd() => 'end${m.measure}',
    Volta() => 'volta${m.measure}-${m.lastMeasure}-${(m.passes.toList()..sort()).join(',')}',
    Segno() => 'segno${m.measure}',
    Coda() => 'coda${m.measure}',
    Fine() => 'fine${m.measure}',
    ToCoda() => 'tocoda${m.measure}',
    DaCapo() => 'dc${m.measure}',
    DalSegno() => 'ds${m.measure}',
  };

  static int _rank(RepeatMark m) => switch (m) {
    RepeatStart() => 0,
    Segno() => 1,
    Coda() => 2,
    Volta() => 3,
    Fine() => 4,
    ToCoda() => 5,
    RepeatEnd() => 6,
    DaCapo() => 7,
    DalSegno() => 8,
  };
}

/// Replaces the content of [target] with a copy of [source] (measure repeat signs).
void repeatMeasureContent(DraftStaff st, int source, int target) {
  st.elements.removeWhere((e) => e.measure == target);
  final copies = <DraftElement>[];
  for (final e in st.elements) {
    if (e.measure != source) continue;
    copies.add(
      DraftElement(
        measure: target,
        offset: e.offset,
        length: e.length,
        notated: e.notated,
        heads: [
          for (final h in e.heads)
            DraftHead(h.spelling, tieStart: h.tieStart, finger: h.finger, stringNumber: h.stringNumber, fret: h.fret)
              ..shift = h.shift
              ..soundingPitch = h.soundingPitch
              ..silent = h.silent,
        ],
        voice: e.voice,
        grace: e.grace,
        graceSlash: e.graceSlash,
        articulations: {...e.articulations},
        ornament: e.ornament,
        beam: e.beam,
        tuplet: e.tuplet,
        tupletKey: e.tupletKey == null ? null : (e.tupletKey, target),
        tupletShowNumber: e.tupletShowNumber,
        hidden: e.hidden,
        wholeMeasure: e.wholeMeasure,
        stem: e.stem,
      ),
    );
  }
  st.elements.addAll(copies);
}

/// Alteration a key signature gives to a step.
int keyAlter(int fifths, Step step) {
  const sharps = [Step.f, Step.c, Step.g, Step.d, Step.a, Step.e, Step.b];
  if (fifths > 0) return sharps.indexOf(step) < fifths ? 1 : 0;
  if (fifths < 0) return sharps.reversed.toList().indexOf(step) < -fifths ? -1 : 0;
  return 0;
}

/// Spelling of a MIDI pitch read in a key: diatonic notes first, then the
/// raised leading tone in minor, then sharps or flats by key side.
Spelling spellInKey(int pitch, KeySignature key) {
  final pc = pitch % 12;
  for (final step in Step.values) {
    final alter = keyAlter(key.fifths, step);
    if ((step.semitone + alter) % 12 == pc) return _spell(pitch, step, alter);
  }
  if (key.mode == KeyMode.minor) {
    final tonic = key.tonic;
    final leading = (tonic + 11) % 12;
    final sixth = (tonic + 9) % 12;
    if (pc == leading || pc == sixth) {
      for (final step in Step.values) {
        final alter = keyAlter(key.fifths, step) + 1;
        if ((step.semitone + alter) % 12 == pc) return _spell(pitch, step, alter);
      }
    }
  }
  final s = Spelling.fromPitch(pitch, fifths: key.fifths);
  return s;
}

Spelling _spell(int pitch, Step step, int alter) {
  final octave = (pitch - step.semitone - alter) ~/ 12 - 1;
  return Spelling(step, octave, alter);
}

bool _sameList(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
