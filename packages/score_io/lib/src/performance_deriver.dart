import 'package:score_model/score_model.dart';

import 'draft.dart';
import 'repeat_unroller.dart';

const _levels = {
  'pppp': 8,
  'ppp': 16,
  'pp': 33,
  'p': 49,
  'mp': 64,
  'mf': 80,
  'f': 96,
  'ff': 112,
  'fff': 126,
  'ffff': 127,
  'n': 1,
};

const _accents = {
  'sf': 112,
  'sfz': 112,
  'sffz': 120,
  'fz': 112,
  'rf': 104,
  'rfz': 104,
  'sfp': 112,
  'sfpp': 112,
  'fp': 96,
};

const _afterAccent = {'sfp': 49, 'sfpp': 33, 'fp': 49};

/// MIDI velocity for a dynamic mark that sets a level, or null.
int? dynamicLevel(String text) => _levels[text.trim().toLowerCase()];

/// How a head sounds when that is not its written pitch plus the part
/// transposition.
class HeadSound {
  const HeadSound({this.shift = 0, this.pitch, this.silent = false, this.stringNumber, this.fret});

  /// Semitones added to the written pitch (ottava lines).
  final int shift;

  /// Sounding pitch regardless of the written note (percussion).
  final int? pitch;

  /// Written but never played.
  final bool silent;

  /// Fretted position from tablature.
  final int? stringNumber;
  final int? fret;
}

class _Raw {
  _Raw(
    this.pitch,
    this.start,
    this.duration,
    this.head,
    this.chord,
    this.staff,
    this.voice,
    this.pass,
    this.measure,
    this.top,
  );
  final int pitch;
  final int start;
  final int duration;
  final NoteHead head;
  final Chord chord;
  final int staff;
  final int voice;
  final int pass;
  final int measure;
  final bool top;
}

class _Pending {
  _Pending(
    this.pitch,
    this.start,
    this.duration,
    this.velocity,
    this.head,
    this.staff,
    this.voice,
    this.pass,
    this.ornament,
  );
  final int pitch;
  final int start;
  final int duration;
  final int velocity;
  final NoteHeadId? head;
  final int staff;
  final int voice;
  final int pass;
  final bool ornament;
}

/// Builds the performance layer of a notation-only score: unrolls repeats
/// (a playback order already set on the score is kept),
/// merges tied chains, applies articulation lengths and dynamics, expands
/// grace notes and ornaments, reads pedal marks and tempo marks.
class PerformanceDeriver {
  const PerformanceDeriver();

  Score derive(Score s, {Map<NoteHeadId, HeadSound> sound = const {}}) {
    final ppq = s.ticksPerQuarter;
    final order = s.playbackOrder != Score.identityOrder(s.measures)
        ? s.playbackOrder
        : const RepeatUnroller().unroll(s.measures, s.repeats);
    final unrolled = s.copyWith(playbackOrder: order).unrolledMeasures;
    final measures = s.measures;

    int measureOf(int tick) {
      var lo = 0, hi = measures.length - 1;
      while (lo < hi) {
        final mid = (lo + hi + 1) >> 1;
        if (measures[mid].start <= tick) {
          lo = mid;
        } else {
          hi = mid - 1;
        }
      }
      return lo;
    }

    final tempoBy = <int, List<(int, int)>>{};
    for (final p in s.parts) {
      for (final st in p.staves) {
        for (final d in st.directions) {
          final bpm = d.bpm;
          if (d.kind != DirectionKind.tempoMark || bpm == null || bpm <= 0) continue;
          final mi = measureOf(d.at);
          final q = d.beatUnit?.quarters ?? 1.0;
          tempoBy.putIfAbsent(mi, () => []).add((d.at - measures[mi].start, (60000000 / (bpm * q)).round()));
        }
      }
    }
    final tempo = [
      for (final u in unrolled)
        for (final (off, mpq) in tempoBy[u.measure] ?? const <(int, int)>[]) TempoChange(u.performanceStart + off, mpq),
    ];
    final tempoMap = tempo.isEmpty ? s.tempoMap : TempoMap(ppq, tempo);

    var nextId = 1;
    final parts = <Part>[];
    for (final part in s.parts) {
      final dynBy = <int, List<(int, String)>>{};
      final pedalBy = <int, List<(int, PedalMark, ControlKind)>>{};
      for (final st in part.staves) {
        for (final d in st.directions) {
          final mi = measureOf(d.at);
          final off = d.at - measures[mi].start;
          if (d.kind == DirectionKind.dynamic && d.text != null) {
            dynBy.putIfAbsent(mi, () => []).add((off, d.text!.trim().toLowerCase()));
          } else if (d.kind == DirectionKind.pedal && d.pedal != null) {
            pedalBy.putIfAbsent(mi, () => []).add((off, d.pedal!, d.pedalKind));
          }
        }
      }
      for (final l in dynBy.values) {
        _stableSort(l, (a, b) => a.$1 - b.$1);
      }
      for (final l in pedalBy.values) {
        _stableSort(l, (a, b) => a.$1 - b.$1);
      }

      final dynTicks = <int>[];
      final dynLevel = <int>[];
      final accentAt = <int, int>{};
      var level = 80;
      final controls = <ControlEvent>[];
      for (final u in unrolled) {
        for (final (off, text) in dynBy[u.measure] ?? const <(int, String)>[]) {
          final at = u.performanceStart + off;
          final acc = _accents[text];
          if (acc != null) accentAt[at] = acc;
          level = _levels[text] ?? _afterAccent[text] ?? level;
          dynTicks.add(at);
          dynLevel.add(level);
        }
        for (final (off, mark, kind) in pedalBy[u.measure] ?? const <(int, PedalMark, ControlKind)>[]) {
          final at = u.performanceStart + off;
          switch (mark) {
            case PedalMark.start:
              controls.add(ControlEvent(at, kind, 127));
            case PedalMark.stop:
              controls.add(ControlEvent(at, kind, 0));
            case PedalMark.change:
              controls.add(ControlEvent(at, kind, 0));
              controls.add(ControlEvent(at, kind, 127));
          }
        }
      }
      int levelAt(int tick) {
        var lo = 0, hi = dynTicks.length - 1, found = -1;
        while (lo <= hi) {
          final mid = (lo + hi) >> 1;
          if (dynTicks[mid] <= tick) {
            found = mid;
            lo = mid + 1;
          } else {
            hi = mid - 1;
          }
        }
        return found < 0 ? 80 : dynLevel[found];
      }

      int velocityAt(int tick) => accentAt[tick] ?? levelAt(tick);

      final raws = <_Raw>[];
      final out = <_Pending>[];
      void graces(List<Chord> gs, int at, int staff, int voice, int pass) {
        final k = gs.length;
        var g = gs.every((c) => c.graceSlash) ? ppq ~/ 16 : ppq ~/ 8;
        if (g < 1) g = 1;
        var first = at - k * g;
        if (first < 0) {
          final squeezed = at ~/ k;
          if (squeezed >= 1) {
            g = squeezed;
            first = at - k * g;
          } else {
            first = at;
          }
        }
        final v = velocityAt(at);
        for (var i = 0; i < k; i++) {
          for (final h in gs[i].heads) {
            final hs = sound[h.id];
            if (hs != null && hs.silent) continue;
            out.add(
              _Pending(
                hs?.pitch ?? h.spelling.pitch + part.transposeChromatic + (hs?.shift ?? 0),
                first + i * g,
                g,
                v,
                h.id,
                staff,
                voice,
                pass,
                true,
              ),
            );
          }
        }
      }

      for (var si = 0; si < part.staves.length; si++) {
        final staff = part.staves[si];
        for (final u in unrolled) {
          if (u.measure >= staff.measures.length) continue;
          for (final voice in staff.measures[u.measure].voices) {
            var pending = <Chord>[];
            for (final el in voice.elements) {
              if (el is Chord && el.grace) {
                pending.add(el);
                continue;
              }
              final start = u.performanceStart + el.offset;
              if (pending.isNotEmpty) {
                graces(pending, start, si, voice.number, u.pass);
                pending = [];
              }
              if (el is Chord) {
                final top = el.heads.isEmpty ? null : el.heads.last;
                for (final h in el.heads) {
                  final hs = sound[h.id];
                  if (hs != null && hs.silent) continue;
                  raws.add(
                    _Raw(
                      hs?.pitch ?? h.spelling.pitch + part.transposeChromatic + (hs?.shift ?? 0),
                      start,
                      el.ticks(ppq),
                      h,
                      el,
                      si,
                      voice.number,
                      u.pass,
                      u.measure,
                      identical(h, top),
                    ),
                  );
                }
              }
            }
            if (pending.isNotEmpty) {
              graces(pending, u.performanceEnd, si, voice.number, u.pass);
            }
          }
        }
      }

      raws.sort((a, b) {
        if (a.start != b.start) return a.start - b.start;
        if (a.pitch != b.pitch) return a.pitch - b.pitch;
        if (a.staff != b.staff) return a.staff - b.staff;
        return a.voice - b.voice;
      });
      final index = <(int, int), List<_Raw>>{};
      final byPitch = <int, List<_Raw>>{};
      for (final r in raws) {
        index.putIfAbsent((r.pitch, r.start), () => []).add(r);
        byPitch.putIfAbsent(r.pitch, () => []).add(r);
      }
      final used = Set<_Raw>.identity();
      for (final r in raws) {
        if (!used.add(r)) continue;
        var total = r.duration;
        var cur = r;
        while (cur.head.tiedForward) {
          final cands = index[(cur.pitch, cur.start + cur.duration)] ?? const <_Raw>[];
          _Raw? pick;
          for (final c in cands) {
            if (!used.contains(c) && c.head.tiedBackward && c.staff == cur.staff && c.voice == cur.voice) {
              pick = c;
              break;
            }
          }
          pick ??= cands.where((c) => !used.contains(c) && c.head.tiedBackward && c.staff == cur.staff).firstOrNull;
          pick ??= cands.where((c) => !used.contains(c) && c.head.tiedBackward).firstOrNull;
          if (pick == null) {
            final want = cur.start + cur.duration;
            final slack = ppq ~/ 32;
            for (final c in byPitch[cur.pitch] ?? const <_Raw>[]) {
              if (!used.contains(c) && c.head.tiedBackward && (c.start - want).abs() <= slack) {
                pick = c;
                break;
              }
            }
          }
          if (pick == null) break;
          used.add(pick);
          total += pick.duration;
          cur = pick;
        }
        final arts = r.chord.articulations;
        var dur = total;
        if (arts.contains(Articulation.staccatissimo)) {
          dur = (total / 4).round();
        } else if (arts.contains(Articulation.staccato)) {
          dur = arts.contains(Articulation.tenuto) ? (total * 3 / 4).round() : (total / 2).round();
        }
        if (dur < 1 && total > 0) dur = 1;
        var vel = velocityAt(r.start);
        if (arts.contains(Articulation.marcato)) {
          vel += 24;
        } else if (arts.contains(Articulation.accent)) {
          vel += 16;
        }
        vel = vel.clamp(1, 127);
        final orn = r.top ? r.chord.ornament : null;
        if (orn == null) {
          out.add(_Pending(r.pitch, r.start, dur, vel, r.head.id, r.staff, r.voice, r.pass, false));
        } else {
          final fifths = s.keyAt(r.measure).fifths;
          final shift = sound[r.head.id]?.shift ?? 0;
          final pieces = _ornament(
            orn,
            r.pitch,
            dur,
            ppq,
            _neighbour(r.head.spelling, 1, fifths) + part.transposeChromatic + shift,
            _neighbour(r.head.spelling, -1, fifths) + part.transposeChromatic + shift,
          );
          var at = r.start;
          for (var i = 0; i < pieces.length; i++) {
            final (pitch, len) = pieces[i];
            out.add(_Pending(pitch, at, len, vel, i == 0 ? r.head.id : null, r.staff, r.voice, r.pass, i > 0));
            at += len;
          }
        }
      }

      out.sort((a, b) {
        if (a.start != b.start) return a.start - b.start;
        if (a.pitch != b.pitch) return a.pitch - b.pitch;
        if (a.duration != b.duration) return a.duration - b.duration;
        if (a.ornament != b.ornament) return a.ornament ? 1 : -1;
        if (a.staff != b.staff) return a.staff - b.staff;
        return a.voice - b.voice;
      });
      final notes = [
        for (final e in out)
          NoteEvent(
            id: nextId++,
            pitch: e.pitch,
            start: e.start,
            duration: e.duration,
            velocity: e.velocity,
            head: e.head,
            pass: e.pass,
            ornament: e.ornament,
            staff: e.staff,
            voice: e.voice,
            stringNumber: e.head == null ? null : sound[e.head]?.stringNumber,
            fret: e.head == null ? null : sound[e.head]?.fret,
          ),
      ];
      parts.add(part.copyWith(notes: notes, controls: controls));
    }
    return s.copyWith(parts: parts, tempoMap: tempoMap, playbackOrder: order);
  }

  static int _neighbour(Spelling s, int dir, int fifths) {
    var idx = s.step.index + dir;
    var octave = s.octave;
    if (idx > 6) {
      idx = 0;
      octave++;
    } else if (idx < 0) {
      idx = 6;
      octave--;
    }
    final step = Step.values[idx];
    return Spelling(step, octave, keyAlter(fifths, step)).pitch;
  }

  static List<(int, int)> _ornament(Ornament o, int principal, int dur, int ppq, int upper, int lower) {
    var sub = ppq ~/ 8;
    if (sub < 1) sub = 1;
    switch (o) {
      case Ornament.trill:
        final n = dur ~/ sub;
        if (n < 2) return [(principal, dur)];
        return [for (var i = 0; i < n; i++) (i.isEven ? principal : upper, i == n - 1 ? dur - (n - 1) * sub : sub)];
      case Ornament.mordent:
      case Ornament.invertedMordent:
        final s = sub < dur ~/ 4 ? sub : dur ~/ 4;
        if (s < 1) return [(principal, dur)];
        final n = o == Ornament.mordent ? lower : upper;
        return [(principal, s), (n, s), (principal, dur - 2 * s)];
      case Ornament.turn:
      case Ornament.invertedTurn:
        final s = sub < dur ~/ 5 ? sub : dur ~/ 5;
        if (s < 1) return [(principal, dur)];
        final a = o == Ornament.turn ? upper : lower;
        final b = o == Ornament.turn ? lower : upper;
        return [(principal, s), (a, s), (principal, s), (b, s), (principal, dur - 4 * s)];
    }
  }
}

void _stableSort<T>(List<T> l, int Function(T, T) cmp) {
  final idx = {for (var i = 0; i < l.length; i++) i: l[i]};
  final keys = idx.keys.toList()
    ..sort((a, b) {
      final c = cmp(idx[a] as T, idx[b] as T);
      return c != 0 ? c : a - b;
    });
  final copy = [for (final k in keys) idx[k] as T];
  l
    ..clear()
    ..addAll(copy);
}
