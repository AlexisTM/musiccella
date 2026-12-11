import 'dart:math' as math;

import 'package:score_model/score_model.dart';

import 'draft.dart';
import 'frac.dart';

class QuantizerOptions {
  const QuantizerOptions({
    this.divisions = 4,
    this.tripletDivisions = 3,
    this.tripletBias = 0.1,
    this.maxVoices = 2,
    this.estimateKey = true,
  });

  /// Straight grid steps per quarter (4 = sixteenths).
  final int divisions;

  /// Triplet grid steps per quarter beat (3 = triplet eighths, 6 = triplet
  /// sixteenths, 0 = never).
  final int tripletDivisions;

  /// Extra error per onset, in straight steps, a triplet reading must beat.
  final double tripletBias;

  /// Voices per staff.
  final int maxVoices;

  /// Guess the key when the source states none.
  final bool estimateKey;
}

class _Measure {
  _Measure(this.start, this.length, this.time, this.key, this.timeChange);
  final int start;
  final int length;
  final TimeSignature time;
  final KeySignature? key;
  final bool timeChange;
  int get end => start + length;
}

class _Window {
  _Window(this.start, this.length, this.measure);
  final int start;
  final int length;
  final int measure;
  int get end => start + length;
}

class _Grid {
  _Grid(List<MeasureInfo> given, this.ppq, this.divisions) {
    var ts = TimeSignature.common;
    for (final m in given) {
      final changed = m.time != null && (measures.isEmpty || m.time != ts);
      ts = m.time ?? ts;
      _add(_Measure(m.start, m.length, ts, m.key, changed || measures.isEmpty));
    }
  }

  final int ppq;
  final int divisions;
  final measures = <_Measure>[];
  final windows = <_Window>[];

  void _add(_Measure m) {
    final mi = measures.length;
    measures.add(m);
    final ts = m.time;
    final wl = math.max(
      1,
      ts.isCompound
          ? ts.beatTicks(ppq)
          : ts.beatType <= 4
          ? ppq
          : ppq * 4 ~/ ts.beatType,
    );
    var w = m.start;
    while (w < m.end) {
      final len = math.min(wl, m.end - w);
      windows.add(_Window(w, len, mi));
      w += len;
    }
  }

  void ensure(int tick) {
    if (measures.isEmpty) {
      _add(_Measure(0, TimeSignature.common.measureTicks(ppq), TimeSignature.common, null, true));
    }
    while (measures.last.end <= tick) {
      final last = measures.last;
      _add(_Measure(last.end, math.max(1, last.time.measureTicks(ppq)), last.time, null, false));
    }
  }

  int windowAt(int tick) {
    ensure(tick);
    var lo = 0, hi = windows.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (windows[mid].start <= tick) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  int measureAt(int tick) => windows[windowAt(tick)].measure;

  List<int> candidates(int wi, bool triplet, int td) {
    final w = windows[wi];
    if (triplet) return [for (var k = 0; k <= td; k++) w.start + (k * w.length / td).round()];
    final step = ppq / divisions;
    final out = <int>[];
    for (var k = 0; ; k++) {
      final off = (k * step).round();
      if (off >= w.length) break;
      out.add(w.start + off);
    }
    out.add(w.end);
    return out;
  }
}

class _Chord {
  _Chord(this.s, this.e, this.notes, this.mean);
  final int s;
  int e;
  final List<int> notes;
  final double mean;
}

class _VoiceLine {
  final chords = <_Chord>[];
  int freeAt = 0;
  double lastPitch = 0;
  double get mean => chords.isEmpty ? 0 : chords.map((c) => c.mean).reduce((a, b) => a + b) / chords.length;
}

/// Builds a readable notation layer from performed notes: grid snapping with
/// triplet detection, voice separation, rests, ties across bars, key
/// estimation and spelling. Performance timing is never changed; only the
/// links to the notation (head, voice) are filled in.
class Quantizer {
  Quantizer([this.options = const QuantizerOptions()]);

  final QuantizerOptions options;

  Score buildNotation(Score perf) {
    final ppq = perf.ticksPerQuarter;
    final grid = _Grid(perf.measures, ppq, options.divisions);
    var maxEnd = 0;
    for (final p in perf.parts) {
      for (final n in p.notes) {
        if (n.end > maxEnd) maxEnd = n.end;
      }
    }
    grid.ensure(maxEnd + ppq * 8);

    final givenKeys = perf.measures.any((m) => m.key != null);
    final key0 = givenKeys && perf.measures.first.key != null
        ? perf.measures.first.key!
        : options.estimateKey
        ? estimateKey(perf.parts.where((p) => p.midiChannel != 9).expand((p) => p.notes))
        : KeySignature.cMajor;
    KeySignature keyAt(int mi) {
      var k = key0;
      if (!givenKeys) return k;
      for (var i = 0; i <= mi && i < grid.measures.length; i++) {
        k = grid.measures[i].key ?? k;
      }
      return k;
    }

    final draft = DraftScore()
      ..meta = perf.meta
      ..autoBeam = true;
    final step = ppq / options.divisions;
    final td = options.tripletDivisions;
    var lastTick = 0;
    final headOf = <(int, int), DraftHead>{};
    final voiceOf = <(int, int), int>{};

    for (var pi = 0; pi < perf.parts.length; pi++) {
      final part = perf.parts[pi];
      final dp = DraftPart(part.id, part.name);
      draft.parts.add(dp);
      final notes = part.notes;
      var staffCount = 1;
      for (final n in notes) {
        if (n.staff + 1 > staffCount) staffCount = n.staff + 1;
      }
      for (var si = 0; si < staffCount; si++) {
        final st = dp.staff(si);
        final idx = [
          for (var i = 0; i < notes.length; i++)
            if (notes[i].staff == si) i,
        ];
        if (idx.isNotEmpty) {
          final mean = idx.map((i) => notes[i].pitch).reduce((a, b) => a + b) / idx.length;
          st.clef = part.midiChannel == 9
              ? const Clef(ClefSign.percussion, 3)
              : mean >= 57
              ? Clef.treble
              : Clef.bass;
        } else {
          st.clef = si == 0 ? Clef.treble : Clef.bass;
        }

        int onsetWindow(int t) => grid.windowAt(math.max(0, t + (step / 2).floor()));
        int endWindow(int t) => grid.windowAt(math.max(0, t - (step / 2).ceil()));
        final onsets = <int, List<int>>{};
        for (final i in idx) {
          onsets.putIfAbsent(onsetWindow(notes[i].start), () => []).add(notes[i].start);
        }
        final triplet = <int, bool>{};
        if (td > 0) {
          for (final e in onsets.entries) {
            if (grid.windows[e.key].length != ppq) continue;
            final cs = grid.candidates(e.key, false, td);
            final ct = grid.candidates(e.key, true, td);
            var errS = 0, errT = 0;
            for (final t in e.value) {
              errS += cs.map((c) => (c - t).abs()).reduce(math.min);
              errT += ct.map((c) => (c - t).abs()).reduce(math.min);
            }
            triplet[e.key] = errT + options.tripletBias * step * e.value.length < errS;
          }
        }
        bool trip(int wi) => triplet[wi] ?? false;
        int snap(int t, int wi) {
          final cs = grid.candidates(wi, trip(wi), td);
          var best = cs.first;
          for (final c in cs) {
            if ((c - t).abs() < (best - t).abs()) best = c;
          }
          return best;
        }

        int after(int s) {
          var wi = grid.windowAt(s);
          for (var guard = 0; guard < 4; guard++) {
            for (final c in grid.candidates(wi, trip(wi), td)) {
              if (c > s) return c;
            }
            wi++;
            grid.ensure(grid.windows.last.end + 1);
          }
          return s + step.round();
        }

        final snapped = <int, (int, int)>{};
        for (final i in idx) {
          final n = notes[i];
          final s = snap(n.start, onsetWindow(n.start));
          var e = snap(n.end, endWindow(n.end));
          if (e <= s) e = after(s);
          snapped[i] = (s, e);
        }

        final voices = _separate(idx, notes, snapped, step.round());
        for (final v in voices) {
          final cs = v.chords;
          for (var k = 0; k + 1 < cs.length; k++) {
            final gap = cs[k + 1].s - cs[k].e;
            if (gap > 0 && gap <= step && gap < cs[k].e - cs[k].s) cs[k].e = cs[k + 1].s;
          }
        }
        voices.sort((a, b) => b.mean.compareTo(a.mean));

        final touched = <int>{};
        for (final v in voices) {
          for (final c in v.chords) {
            for (var m = grid.measureAt(c.s); m <= grid.measureAt(c.e - 1); m++) {
              touched.add(m);
            }
            if (c.e > lastTick) lastTick = c.e;
          }
        }

        for (var vi = 0; vi < voices.length; vi++) {
          final vn = vi + 1;
          final line = voices[vi].chords..sort((a, b) => a.s - b.s);
          var cursor = line.isEmpty ? 0 : grid.measures[grid.measureAt(line.first.s)].start;
          for (final c in line) {
            if (vn == 1 && c.s > cursor) {
              _emitRest(st, grid, cursor, c.s, touched, vn, trip, td, (pi, si, vn));
            }
            final pieces = _pieces(grid, c.s, c.e, trip, td, (pi, si, vn));
            final pitches = {for (final i in c.notes) notes[i].pitch}.toList()..sort();
            for (var k = 0; k < pieces.length; k++) {
              final pc = pieces[k];
              final mi = grid.measureAt(pc.start);
              final heads = <DraftHead>[];
              for (final p in pitches) {
                final h = DraftHead(spellInKey(p, keyAt(mi)), tieStart: k < pieces.length - 1);
                heads.add(h);
                if (k == 0) {
                  for (final i in c.notes) {
                    if (notes[i].pitch == p) {
                      headOf[(pi, i)] = h;
                      voiceOf[(pi, i)] = vn;
                    }
                  }
                }
              }
              st.elements.add(
                DraftElement(
                  measure: mi,
                  offset: Frac(pc.start - grid.measures[mi].start, ppq),
                  length: Frac(pc.length, ppq),
                  notated: pc.notated,
                  heads: heads,
                  voice: vn,
                  tuplet: pc.tupletKey == null ? null : TupletRatio.triplet,
                  tupletKey: pc.tupletKey,
                ),
              );
            }
            if (c.e > cursor) cursor = c.e;
          }
          if (vn == 1 && line.isNotEmpty) {
            final mEnd = grid.measures[grid.measureAt(cursor - 1)].end;
            if (cursor < mEnd) {
              _emitRest(st, grid, cursor, mEnd, touched, vn, trip, td, (pi, si, vn));
            }
          }
        }
      }

      if (pi == 0) {
        for (final c in perf.tempoMap.changes) {
          final mi = grid.measureAt(c.at);
          draft.parts[0]
              .staff(0)
              .directions
              .add(
                DraftDirection(
                  mi,
                  Frac(c.at - grid.measures[mi].start, ppq),
                  DirectionKind.tempoMark,
                  bpm: double.parse(c.bpm.toStringAsFixed(2)),
                  beatUnit: const NotatedDuration(NoteValue.quarter),
                ),
              );
        }
      }
      final down = <ControlKind, bool>{};
      for (final c in part.controls) {
        if (c.down == (down[c.kind] ?? false)) continue;
        down[c.kind] = c.down;
        final at = ((c.at / step).round() * step).round();
        final mi = grid.measureAt(at);
        dp
            .staff(staffCount - 1)
            .directions
            .add(
              DraftDirection(
                mi,
                Frac(at - grid.measures[mi].start, ppq),
                DirectionKind.pedal,
                pedal: c.down ? PedalMark.start : PedalMark.stop,
                pedalKind: c.kind,
              ),
            );
      }
    }

    final count = lastTick == 0 ? 1 : grid.measureAt(lastTick - 1) + 1;
    for (var i = 0; i < count; i++) {
      final m = grid.measures[i];
      draft.measure(i)
        ..time = i == 0 || m.timeChange ? m.time : null
        ..key = i == 0 ? keyAt(0) : (givenKeys ? m.key : null)
        ..length = Frac(m.length, ppq)
        ..implicit = m.length != m.time.measureTicks(ppq);
    }
    for (final p in draft.parts) {
      for (final s in p.staves) {
        s.directions.removeWhere((d) => d.measure >= count);
      }
    }

    final notation = draft.build(fixedPpq: ppq);
    final parts = <Part>[];
    for (var pi = 0; pi < perf.parts.length; pi++) {
      final part = perf.parts[pi];
      final built = notation.parts[pi];
      final notes = [
        for (var i = 0; i < part.notes.length; i++)
          part.notes[i].copyWith(
            head: headOf[(pi, i)] == null ? null : draft.headIds[headOf[(pi, i)]!],
            voice: voiceOf[(pi, i)],
          ),
      ];
      parts.add(
        Part(
          id: part.id,
          name: part.name,
          abbreviation: part.abbreviation,
          midiProgram: part.midiProgram,
          midiChannel: part.midiChannel,
          transposeChromatic: part.transposeChromatic,
          staves: built.staves,
          notes: notes,
          controls: part.controls,
        ),
      );
    }
    return Score(
      meta: perf.meta,
      ticksPerQuarter: ppq,
      measures: notation.measures,
      parts: parts,
      tempoMap: perf.tempoMap,
    );
  }

  List<_VoiceLine> _separate(List<int> idx, List<NoteEvent> notes, Map<int, (int, int)> snapped, int step) {
    final order = [...idx]
      ..sort((a, b) {
        final c = snapped[a]!.$1 - snapped[b]!.$1;
        return c != 0 ? c : notes[b].pitch - notes[a].pitch;
      });
    final voices = <_VoiceLine>[];
    var i = 0;
    while (i < order.length) {
      final s = snapped[order[i]]!.$1;
      var j = i;
      while (j < order.length && snapped[order[j]]!.$1 == s) {
        j++;
      }
      final byEnd = <int, List<int>>{};
      for (final k in order.sublist(i, j)) {
        byEnd.putIfAbsent(snapped[k]!.$2, () => []).add(k);
      }
      final clusters = byEnd.entries.toList()
        ..sort((a, b) {
          final ma = a.value.map((k) => notes[k].pitch).reduce(math.max);
          final mb = b.value.map((k) => notes[k].pitch).reduce(math.max);
          return mb - ma;
        });
      for (final cl in clusters) {
        final mean = cl.value.map((k) => notes[k].pitch).reduce((a, b) => a + b) / cl.value.length;
        _VoiceLine? pick;
        var bestCost = double.infinity;
        for (final v in voices) {
          if (v.freeAt - s > step) continue;
          if (v.chords.isNotEmpty && v.chords.last.s == s) continue;
          final cost = (v.lastPitch - mean).abs();
          if (cost < bestCost) {
            bestCost = cost;
            pick = v;
          }
        }
        if (pick == null && voices.length < options.maxVoices) {
          pick = _VoiceLine();
          voices.add(pick);
        }
        if (pick == null) {
          final v = voices.reduce((a, b) => a.freeAt <= b.freeAt ? a : b);
          final last = v.chords.last;
          if (last.s == s) {
            last.notes.addAll(cl.value);
            if (cl.key < last.e) last.e = cl.key;
            v.freeAt = last.e;
            continue;
          }
          pick = v;
        }
        if (pick.chords.isNotEmpty && pick.chords.last.e > s) pick.chords.last.e = s;
        pick.chords.add(_Chord(s, cl.key, [...cl.value], mean));
        pick.freeAt = cl.key;
        pick.lastPitch = mean;
      }
      i = j;
    }
    return voices;
  }

  void _emitRest(
    DraftStaff st,
    _Grid grid,
    int a,
    int b,
    Set<int> touched,
    int voice,
    bool Function(int) trip,
    int td,
    Object key,
  ) {
    for (final pc in _pieces(grid, a, b, trip, td, key, rest: true)) {
      final mi = grid.measureAt(pc.start);
      if (!touched.contains(mi)) continue;
      st.elements.add(
        DraftElement(
          measure: mi,
          offset: Frac(pc.start - grid.measures[mi].start, grid.ppq),
          length: Frac(pc.length, grid.ppq),
          notated: pc.notated,
          voice: voice,
          tuplet: pc.tupletKey == null ? null : TupletRatio.triplet,
          tupletKey: pc.tupletKey,
        ),
      );
    }
  }

  List<({int start, int length, NotatedDuration notated, Object? tupletKey})> _pieces(
    _Grid grid,
    int a,
    int b,
    bool Function(int) trip,
    int td,
    Object? key, {
    bool rest = false,
  }) {
    final ppq = grid.ppq;
    final out = <({int start, int length, NotatedDuration notated, Object? tupletKey})>[];
    var t = a;
    while (t < b) {
      final mi = grid.measureAt(t);
      final segEnd = math.min(b, grid.measures[mi].end);
      while (t < segEnd) {
        final wi = grid.windowAt(t);
        final w = grid.windows[wi];
        if (trip(wi)) {
          final pe = math.min(segEnd, w.end);
          if (t == w.start && pe == w.end) {
            for (final d in splitTicks(w.length, ppq)) {
              out.add((start: t, length: d.ticks(ppq), notated: d, tupletKey: null));
              t += d.ticks(ppq);
            }
          } else {
            final units = ((pe - t) * td / w.length).round();
            var at = t;
            for (final d in splitQuarters(Frac(units, td), tuplet: TupletRatio.triplet)) {
              final len = (notatedQuarters(d) * Frac(w.length, ppq)).ticks(ppq);
              out.add((start: at, length: len, notated: d, tupletKey: (key, wi)));
              at += len;
            }
          }
          t = pe;
        } else {
          var pe = math.min(segEnd, w.end);
          if (t == w.start) {
            var k = wi;
            while (k + 1 < grid.windows.length && grid.windows[k].end < segEnd && !trip(k + 1)) {
              k++;
            }
            pe = math.min(segEnd, grid.windows[k].end);
          }
          var at = t;
          final plain = rest ? _alignedRests(at - grid.measures[mi].start, pe - t, ppq) : splitTicks(pe - t, ppq);
          final exact = plain.fold<int>(0, (s, d) => s + d.ticks(ppq)) == pe - t ? plain : exactValues(pe - t, ppq);
          for (final d in exact) {
            out.add((start: at, length: d.ticks(ppq), notated: d, tupletKey: d.tuplet == null ? null : (key, wi)));
            at += d.ticks(ppq);
          }
          t = pe;
        }
      }
    }
    return out;
  }
}

/// Rests written on the beat grid: each value starts on a multiple of itself.
List<NotatedDuration> _alignedRests(int offset, int length, int ppq) {
  final out = <NotatedDuration>[];
  var at = offset;
  final end = offset + length;
  while (at < end) {
    NotatedDuration? pick;
    for (final v in NoteValue.values) {
      final d = NotatedDuration(v);
      final len = d.ticks(ppq);
      if (len > 0 && len <= end - at && at % len == 0) {
        pick = d;
        break;
      }
    }
    pick ??= splitTicks(end - at, ppq).firstOrNull;
    if (pick == null) break;
    out.add(pick);
    at += pick.ticks(ppq);
  }
  return out;
}

const _major = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88];
const _minor = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17];

/// Krumhansl-Kessler key finding on duration-weighted pitch classes.
KeySignature estimateKey(Iterable<NoteEvent> notes) {
  final hist = List<double>.filled(12, 0);
  for (final n in notes) {
    hist[n.pitch % 12] += n.duration <= 0 ? 1 : n.duration.toDouble();
  }
  if (hist.every((h) => h == 0)) return KeySignature.cMajor;
  double corr(List<double> profile, int tonic) {
    final xs = [for (var i = 0; i < 12; i++) hist[(i + tonic) % 12]];
    final mx = xs.reduce((a, b) => a + b) / 12;
    final my = profile.reduce((a, b) => a + b) / 12;
    var num = 0.0, dx = 0.0, dy = 0.0;
    for (var i = 0; i < 12; i++) {
      num += (xs[i] - mx) * (profile[i] - my);
      dx += (xs[i] - mx) * (xs[i] - mx);
      dy += (profile[i] - my) * (profile[i] - my);
    }
    return dx == 0 || dy == 0 ? 0 : num / math.sqrt(dx * dy);
  }

  var best = -2.0;
  var bestKey = KeySignature.cMajor;
  for (var tonic = 0; tonic < 12; tonic++) {
    for (final minor in [false, true]) {
      final r = corr(minor ? _minor : _major, tonic);
      if (r > best + 1e-9) {
        best = r;
        var f = ((minor ? tonic + 3 : tonic) * 7) % 12;
        if (f > 6) f -= 12;
        bestKey = KeySignature(f, minor ? KeyMode.minor : KeyMode.major);
      }
    }
  }
  return bestKey;
}
