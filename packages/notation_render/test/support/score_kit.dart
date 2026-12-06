import 'package:score_model/score_model.dart';

/// One written measure: per staff, one token string per voice.
///
/// Tokens: `C4/4`, chords `C4+E4+G4/2`, rests `r/8`, whole-measure rest `R`,
/// dots `C4/4.`, grace prefix `g`, accidentals `#`, `b`, `x`, `bb`, `n`.
/// Suffixes: `[` `=` `]` beam begin/middle/end, `~` tie, `'` staccato,
/// `>` accent, `_` tenuto, `^` marcato, `F` fermata, `T` trill, `!` force
/// accidental, `?` hide accidental, `u`/`d` stem, `@135` fingers low to high.
/// Tuplets: `3{ ... }`.
class KitMeasure {
  const KitMeasure(this.staves, {this.time, this.key, this.clefChanges = const {}});

  final List<List<String>> staves;
  final TimeSignature? time;
  final KeySignature? key;
  final Map<int, List<ClefChange>> clefChanges;
}

final _token = RegExp(
  r'^(g)?([A-G](?:bb|b|#|x|n)?-?\d(?:\+[A-G](?:bb|b|#|x|n)?-?\d)*|r|R)'
  r'(?:/(\d+))?(\.*)(.*)$',
);
final _pitch = RegExp(r'^([A-G])(bb|b|#|x|n)?(-?\d)$');

Score kitScore(
  List<KitMeasure> measures, {
  List<Clef> clefs = const [Clef.treble],
  int tpq = 480,
  List<RoleId>? roles,
}) {
  final infos = <MeasureInfo>[];
  var start = 0;
  var time = TimeSignature.common;
  for (var i = 0; i < measures.length; i++) {
    final m = measures[i];
    if (m.time != null) time = m.time!;
    final len = time.measureTicks(tpq);
    infos.add(
      MeasureInfo(
        index: i,
        start: start,
        length: len,
        time: i == 0 ? (m.time ?? TimeSignature.common) : m.time,
        key: i == 0 ? (m.key ?? KeySignature.cMajor) : m.key,
      ),
    );
    start += len;
  }

  var headId = 1;
  var eventId = 1;
  var tupletGroup = 1;
  final events = <NoteEvent>[];
  final staffMeasures = [for (final _ in clefs) <StaffMeasure>[]];
  final pendingTies = <(int, int, int), int>{};

  for (var mi = 0; mi < measures.length; mi++) {
    final info = infos[mi];
    for (var s = 0; s < clefs.length; s++) {
      final voiceStrings = s < measures[mi].staves.length ? measures[mi].staves[s] : const <String>[];
      final voices = <Voice>[];
      for (var vi = 0; vi < voiceStrings.length; vi++) {
        final voiceNo = vi + 1;
        final els = <Element>[];
        var cursor = 0;
        TupletRatio? ratio;
        var tupletEls = <int>[];
        final tokens = voiceStrings[vi].split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
        for (final tok in tokens) {
          final open = RegExp(r'^(\d+)\{$').firstMatch(tok);
          if (open != null) {
            final actual = int.parse(open[1]!);
            var normal = 1;
            while (normal * 2 < actual) {
              normal *= 2;
            }
            ratio = TupletRatio(actual, normal);
            tupletEls = [];
            continue;
          }
          if (tok == '}') {
            final g = tupletGroup++;
            final r = ratio!;
            for (var k = 0; k < tupletEls.length; k++) {
              final pos = tupletEls.length == 1
                  ? TupletPosition.only
                  : k == 0
                  ? TupletPosition.start
                  : k == tupletEls.length - 1
                  ? TupletPosition.stop
                  : TupletPosition.middle;
              final ref = TupletRef(g, r, pos);
              final e = els[tupletEls[k]];
              els[tupletEls[k]] = e is Chord
                  ? e.copyWith(tuplet: ref)
                  : Rest(offset: e.offset, duration: e.duration, tuplet: ref);
            }
            ratio = null;
            continue;
          }
          final m = _token.firstMatch(tok);
          if (m == null) throw FormatException('Bad token', tok);
          final grace = m[1] != null;
          final body = m[2]!;
          final mods = m[5]!;
          if (body == 'R') {
            els.add(Rest(offset: 0, duration: splitTicks(info.length, tpq).first, wholeMeasure: true));
            cursor = info.length;
            continue;
          }
          final value = switch (int.parse(m[3] ?? '4')) {
            1 => NoteValue.whole,
            2 => NoteValue.half,
            4 => NoteValue.quarter,
            8 => NoteValue.eighth,
            16 => NoteValue.sixteenth,
            32 => NoteValue.thirtySecond,
            _ => NoteValue.sixtyFourth,
          };
          final duration = NotatedDuration(value, dots: m[4]!.length, tuplet: grace ? null : ratio);
          final ticks = grace ? 0 : duration.ticks(tpq);
          if (body == 'r') {
            if (ratio != null) tupletEls.add(els.length);
            els.add(Rest(offset: cursor, duration: duration));
            cursor += ticks;
            continue;
          }
          final show = mods.contains('!') ? true : (mods.contains('?') ? false : null);
          final spellings = [
            for (final p in body.split('+'))
              () {
                final pm = _pitch.firstMatch(p)!;
                final alter = switch (pm[2]) {
                  'bb' => -2,
                  'b' => -1,
                  '#' => 1,
                  'x' => 2,
                  _ => 0,
                };
                return Spelling(Step.parse(pm[1]!), int.parse(pm[3]!), alter, show);
              }(),
          ];
          final fingerMatch = RegExp(r'@(\d+)').firstMatch(mods);
          final fingers = fingerMatch == null ? null : fingerMatch[1]!.split('').map(int.parse).toList();
          final tieForward = mods.contains('~');
          final heads = <NoteHead>[];
          for (var h = 0; h < spellings.length; h++) {
            final sp = spellings[h];
            final key = (s, voiceNo, sp.pitch);
            final prev = pendingTies.remove(key);
            final tie = switch ((prev != null, tieForward)) {
              (true, true) => TieRole.both,
              (true, false) => TieRole.stop,
              (false, true) => TieRole.start,
              (false, false) => TieRole.none,
            };
            final id = headId++;
            heads.add(
              NoteHead(
                id: id,
                spelling: sp,
                tie: tie,
                finger: fingers != null && h < fingers.length ? fingers[h] : null,
              ),
            );
            int index;
            if (prev != null) {
              events[prev] = events[prev].copyWith(duration: events[prev].duration + ticks);
              index = prev;
            } else {
              index = events.length;
              events.add(
                NoteEvent(
                  id: eventId++,
                  pitch: sp.pitch,
                  start: info.start + cursor,
                  duration: grace ? tpq ~/ 8 : ticks,
                  head: id,
                  staff: s,
                  voice: voiceNo,
                  ornament: grace,
                  role: roles == null ? unassignedRole : roles[s],
                ),
              );
            }
            if (tieForward) pendingTies[key] = index;
          }
          final arts = <Articulation>{
            if (mods.contains("'")) Articulation.staccato,
            if (mods.contains('>')) Articulation.accent,
            if (mods.contains('_')) Articulation.tenuto,
            if (mods.contains('^')) Articulation.marcato,
            if (mods.contains('F')) Articulation.fermata,
          };
          if (ratio != null && !grace) tupletEls.add(els.length);
          els.add(
            Chord(
              offset: cursor,
              duration: duration,
              heads: heads,
              grace: grace,
              articulations: arts,
              ornament: mods.contains('T') ? Ornament.trill : null,
              beam: mods.contains('[')
                  ? BeamRole.begin
                  : mods.contains('=')
                  ? BeamRole.middle
                  : mods.contains(']')
                  ? BeamRole.end
                  : BeamRole.none,
              stem: mods.contains('u')
                  ? StemDirection.up
                  : mods.contains('d')
                  ? StemDirection.down
                  : null,
            ),
          );
          cursor += ticks;
        }
        if (els.isNotEmpty) voices.add(Voice(voiceNo, els));
      }
      if (voices.isEmpty) {
        voices.add(Voice(1, [Rest(offset: 0, duration: splitTicks(info.length, tpq).first, wholeMeasure: true)]));
      }
      staffMeasures[s].add(
        StaffMeasure(index: mi, voices: voices, clefChanges: measures[mi].clefChanges[s] ?? const []),
      );
    }
  }

  events.sort((a, b) => a.start != b.start ? a.start - b.start : a.pitch - b.pitch);
  return Score(
    meta: const ScoreMeta(title: 'kit'),
    ticksPerQuarter: tpq,
    measures: infos,
    parts: [
      Part(
        id: 'P1',
        name: 'Kit',
        staves: [for (var s = 0; s < clefs.length; s++) Staff(index: s, clef: clefs[s], measures: staffMeasures[s])],
        notes: events,
      ),
    ],
    tempoMap: TempoMap.constant(tpq, 100),
  );
}

/// Repeats written measures [first]..[last] once, giving the second pass its
/// own events, as a performance deriver would.
Score withRepeat(Score s, int first, int last) {
  final m = s.measures;
  final sectionLen = m[last].end - m[first].start;
  final segments = <PlaybackSegment>[
    PlaybackSegment(firstMeasure: 0, lastMeasure: last, pass: 1, performanceStart: 0),
    PlaybackSegment(firstMeasure: first, lastMeasure: last, pass: 2, performanceStart: m[last].end),
    if (last + 1 < m.length)
      PlaybackSegment(
        firstMeasure: last + 1,
        lastMeasure: m.length - 1,
        pass: 1,
        performanceStart: m[last].end + sectionLen,
      ),
  ];
  final parts = [
    for (final p in s.parts)
      () {
        var nextId = p.notes.fold(0, (a, n) => n.id > a ? n.id : a) + 1;
        final notes = <NoteEvent>[];
        for (final n in p.notes) {
          if (n.start >= m[last].end) {
            notes.add(n.copyWith(start: n.start + sectionLen));
          } else {
            notes.add(n);
          }
          if (n.start >= m[first].start && n.start < m[last].end) {
            notes.add(n.copyWith(id: nextId++, start: n.start + sectionLen, pass: 2));
          }
        }
        notes.sort((a, b) => a.start != b.start ? a.start - b.start : a.pitch - b.pitch);
        return p.copyWith(notes: notes);
      }(),
  ];
  return s.copyWith(
    parts: parts,
    repeats: RepeatStructure([RepeatStart(first), RepeatEnd(last)]),
    playbackOrder: PlaybackOrder(segments),
  );
}
