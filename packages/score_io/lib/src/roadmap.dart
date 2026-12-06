import 'package:score_model/score_model.dart';

/// A rehearsal marker a jump can refer to by label: `segno`, `codab` (the
/// coda itself), `coda` (to coda), `fine`, or any label a file defines.
class RoadMarker {
  const RoadMarker(this.measure, this.label, {this.right = false});
  final int measure;
  final String label;

  /// Placed at the end of its measure (fine, to coda).
  final bool right;
}

/// A jump at the end of [measure]: go to [jumpTo] (`start` or a marker label),
/// play until [playUntil] (`end` or a label), then continue at [continueAt].
class RoadJump {
  const RoadJump(
    this.measure, {
    required this.jumpTo,
    required this.playUntil,
    this.continueAt = '',
    this.playRepeats = false,
  });
  final int measure;
  final String jumpTo;
  final String playUntil;
  final String continueAt;
  final bool playRepeats;
}

enum _Type { start, end, voltaStart, voltaEnd, marker, jump, sectionEnd }

class _El {
  _El(this.type, this.measure, {this.times = 1, this.volta, this.marker, this.jump});
  final _Type type;
  final int measure;
  final int times;
  final Volta? volta;
  final RoadMarker? marker;
  final RoadJump? jump;

  /// Passes of a repeat start, or times an end repeat has been reached.
  int count = 0;
}

/// Everything that decides the order measures are played in. Sections play
/// one after the other; repeats and jumps work inside their section.
class Roadmap {
  Roadmap(
    this.measureCount, {
    Set<int> sectionStarts = const {},
    this.repeatStarts = const {},
    this.repeatEnds = const {},
    this.voltas = const [],
    this.hooklessVoltas = const {},
    this.markers = const [],
    this.jumps = const [],
  }) : sectionStarts = {0, ...sectionStarts.where((s) => s > 0 && s < measureCount)};

  final int measureCount;
  final Set<int> sectionStarts;
  final Set<int> repeatStarts;

  /// End repeat measure to total passes.
  final Map<int, int> repeatEnds;
  final List<Volta> voltas;

  /// Start measures of voltas drawn without an end hook: they last until the
  /// next end repeat, start repeat, ending or jump rather than their drawn end.
  final Set<int> hooklessVoltas;
  final List<RoadMarker> markers;
  final List<RoadJump> jumps;

  /// Marks of a [RepeatStructure] expressed with the default labels.
  factory Roadmap.fromMarks(int n, RepeatStructure repeats) {
    final starts = <int>{};
    final ends = <int, int>{};
    final voltas = <Volta>[];
    final markers = <RoadMarker>[];
    final jumps = <RoadJump>[];
    final hasFine = repeats.of<Fine>().isNotEmpty;
    final hasCoda = repeats.of<ToCoda>().isNotEmpty && repeats.of<Coda>().isNotEmpty;
    String until(JumpTarget al) => switch (al) {
      JumpTarget.fine => 'fine',
      JumpTarget.coda => 'coda',
      JumpTarget.none => hasFine ? 'fine' : (hasCoda ? 'coda' : 'end'),
    };
    for (final m in repeats.marks) {
      switch (m) {
        case RepeatStart():
          starts.add(m.measure);
        case RepeatEnd():
          ends[m.measure] = m.times;
        case Volta():
          voltas.add(m);
        case Segno():
          markers.add(RoadMarker(m.measure, 'segno'));
        case Coda():
          markers.add(RoadMarker(m.measure, 'codab'));
        case Fine():
          markers.add(RoadMarker(m.measure, 'fine', right: true));
        case ToCoda():
          markers.add(RoadMarker(m.measure, 'coda', right: true));
        case DaCapo():
          final u = until(m.al);
          jumps.add(RoadJump(m.measure, jumpTo: 'start', playUntil: u, continueAt: u == 'coda' ? 'codab' : ''));
        case DalSegno():
          final u = until(m.al);
          jumps.add(RoadJump(m.measure, jumpTo: 'segno', playUntil: u, continueAt: u == 'coda' ? 'codab' : ''));
      }
    }
    return Roadmap(n, repeatStarts: starts, repeatEnds: ends, voltas: voltas, markers: markers, jumps: jumps);
  }

  /// Written measure indices in playing order.
  List<int> play() {
    if (measureCount <= 0) return const [];
    final sections = _collect();
    final out = <int>[];
    final taken = <(RoadJump, int)>{};
    RoadJump? activeJump;

    int lastEnding(Volta v) => v.passes.isEmpty ? 0 : v.passes.reduce((a, b) => a > b ? a : b);
    int firstEnding(Volta v) => v.passes.isEmpty ? 0 : v.passes.reduce((a, b) => a < b ? a : b);

    (int, int)? find(String label, int s, int i) {
      final els = sections[s];
      if (label == 'start') return (s, 0);
      if (label == 'end') return (s, els.length - 1);
      bool hit(_El e) => e.type == _Type.marker && e.marker!.label == label;
      for (var k = i - 1; k >= 0; k--) {
        if (hit(els[k])) return (s, k);
      }
      for (var k = i + 1; k < els.length; k++) {
        if (hit(els[k])) return (s, k);
      }
      for (var t = s - 1; t >= 0; t--) {
        for (var k = sections[t].length - 1; k >= 0; k--) {
          if (hit(sections[t][k])) return (t, k);
        }
      }
      for (var t = s + 1; t < sections.length; t++) {
        for (var k = 0; k < sections[t].length; k++) {
          if (hit(sections[t][k])) return (t, k);
        }
      }
      return null;
    }

    for (var s = 0; s < sections.length; s++) {
      var els = sections[s];
      var playback = 1;
      var startRef = els[0];
      Volta? activeVolta;
      (int, int)? playUntil;
      (int, int)? continueAt;
      var forceFinal = false;
      List<int>? rs = [els[0].measure];
      var rsCount = playback;

      void push() {
        if (rs != null && rs.isNotEmpty) out.addAll(rs);
      }

      void jumpTo((int, int) target, bool withRepeats) {
        s = target.$1;
        els = sections[s];
        activeVolta = null;
        startRef = els[0];
        for (var k = 0; k < target.$2; k++) {
          final e = els[k];
          if (e.type == _Type.voltaStart) activeVolta = e.volta;
          if (e.type == _Type.voltaEnd) activeVolta = null;
          if (e.type == _Type.start) startRef = e;
        }
        final v = activeVolta;
        if (withRepeats) {
          playback = v == null ? 1 : (firstEnding(v) == 0 ? 1 : firstEnding(v));
        } else {
          playback = v == null ? startRef.count : (lastEnding(v) == 0 ? startRef.count : lastEnding(v));
        }
      }

      bool finalPass() => playback >= startRef.count || (activeVolta != null && playback == lastEnding(activeVolta!));

      var i = 1;
      while (i < els.length) {
        final e = els[i];
        if (rs != null && rs.isNotEmpty) {
          for (var m = rs.last + 1; m <= e.measure; m++) {
            rs.add(m);
          }
        }
        switch (e.type) {
          case _Type.sectionEnd:
            push();
            rs = null;
          case _Type.voltaStart:
            activeVolta = e.volta;
            if (!e.volta!.passes.contains(playback)) {
              if (rs != null && rs.isNotEmpty) rs.removeLast();
              push();
              do {
                i++;
              } while (els[i].type != _Type.voltaEnd);
              activeVolta = null;
              final next = els[i].measure + 1;
              rs = next <= els.last.measure ? [next] : null;
              rsCount = playback;
            }
          case _Type.voltaEnd:
            activeVolta = null;
          case _Type.start:
            if (rs == null) {
              rs = [e.measure];
              rsCount = playback;
            } else {
              final desired = forceFinal ? e.count : 1;
              if (rsCount != desired) {
                if (rs.isNotEmpty) rs.removeLast();
                push();
                playback = desired;
                rs = [e.measure];
                rsCount = playback;
              }
              startRef = e;
            }
          case _Type.end:
            e.count++;
            if (playback < startRef.count && e.count < e.times) {
              push();
              rs = null;
              do {
                i--;
                if (els[i].type == _Type.voltaStart) activeVolta = null;
                if (els[i].type == _Type.voltaEnd) activeVolta = els[i].volta;
              } while (!identical(els[i], startRef));
              playback++;
              continue;
            }
          case _Type.jump:
            final j = e.jump!;
            if (identical(activeJump, j)) forceFinal = false;
            if (finalPass() && taken.add((j, playback))) {
              final target = find(j.jumpTo, s, i);
              final until = find(j.playUntil, s, i);
              final cont = j.continueAt.isEmpty ? null : find(j.continueAt, s, i);
              if (target != null) {
                push();
                rs = null;
                activeJump = j;
                jumpTo(target, j.playRepeats);
                i = target.$2;
                playUntil = until;
                continueAt = cont;
                forceFinal = !j.playRepeats;
                if (until != null) {
                  for (var k = i + 1; k < els.length; k++) {
                    final r = els[k];
                    if (r.type == _Type.end && r.count != 0) r.count = forceFinal ? r.times : 0;
                  }
                }
                if (activeVolta != null && playback < startRef.count) {
                  var k = els.indexOf(startRef) + 1;
                  Volta? ref;
                  var processed = 1;
                  while (k < els.length && els[k].type != _Type.start && processed < startRef.count) {
                    final r = els[k];
                    if (r.type == _Type.voltaStart) {
                      ref = lastEnding(r.volta!) < playback ? null : r.volta;
                    } else if (r.type == _Type.end) {
                      if (ref != null) {
                        final remaining = ref.passes.where((p) => p >= playback).length;
                        r.count = r.times - remaining - 1;
                      }
                      processed += r.times - 1;
                    }
                    k++;
                  }
                }
                rs = [els[i].measure];
                rsCount = playback;
              }
            }
          case _Type.marker:
            final pu = playUntil;
            if (pu != null && pu.$1 == s && pu.$2 == i && finalPass()) {
              push();
              rs = null;
              playUntil = null;
              forceFinal = false;
              final cont = continueAt;
              if (cont != null) {
                jumpTo(cont, true);
                i = cont.$2;
                if (startRef.measure != els[i].measure) startRef = els[i];
                rs = [els[i].measure];
                rsCount = playback;
                continueAt = null;
              } else {
                i = els.length;
                continue;
              }
            }
        }
        i++;
      }
    }
    return out;
  }

  List<List<_El>> _collect() {
    final starts = sectionStarts.toList()..sort();
    final queue = _mergeOverlaps();
    var qi = 0;
    final sections = <List<_El>>[];
    for (var si = 0; si < starts.length; si++) {
      final a = starts[si];
      final b = si + 1 < starts.length ? starts[si + 1] - 1 : measureCount - 1;
      final els = <_El>[_El(_Type.start, a)..count = 1];
      var startRef = els.first;
      Volta? open;
      var openNoHook = false;
      while (qi < queue.length && queue[qi].$1.measure < a) {
        qi++;
      }
      for (var m = a; m <= b; m++) {
        if (qi < queue.length && queue[qi].$1.measure == m) {
          if (open != null) els.add(_El(_Type.voltaEnd, m - 1, volta: open));
          open = queue[qi].$1;
          openNoHook = queue[qi].$2;
          qi++;
          els.add(_El(_Type.voltaStart, m, volta: open));
        }
        if (repeatStarts.contains(m)) {
          if (open != null && open.measure != m) {
            els.add(_El(_Type.voltaEnd, m - 1, volta: open));
            open = null;
          }
          startRef = _El(_Type.start, m)..count = 1;
          els.add(startRef);
        }
        for (final right in [false, true]) {
          for (final mk in markers) {
            if (mk.measure == m && mk.right == right) els.add(_El(_Type.marker, m, marker: mk));
          }
        }
        final times = repeatEnds[m];
        for (final j in jumps) {
          if (j.measure != m) continue;
          els.add(_El(_Type.jump, m, jump: j));
          final v = open;
          if (v != null && times == null && (v.lastMeasure < m || (v.lastMeasure == m && openNoHook))) {
            els.add(_El(_Type.voltaEnd, m, volta: v));
            open = null;
          }
        }
        if (times != null) {
          els.add(_El(_Type.end, m, times: times));
          startRef.count += times - 1;
          if (open != null) {
            els.add(_El(_Type.voltaEnd, m, volta: open));
            open = null;
          }
        }
        if (open != null && !openNoHook && open.lastMeasure == m) {
          els.add(_El(_Type.voltaEnd, m, volta: open));
          open = null;
        }
      }
      if (open != null) els.add(_El(_Type.voltaEnd, b, volta: open));
      els.add(_El(_Type.sectionEnd, b));
      sections.add(els);
    }
    return sections;
  }

  /// Splits overlapping voltas into consecutive pieces whose endings are the
  /// intersection of the voltas covering them. Each piece keeps whether it
  /// is open (no end hook).
  List<(Volta, bool)> _mergeOverlaps() {
    final sorted = [...voltas]..sort((a, b) => a.measure - b.measure);
    final out = <(Volta, bool)>[];
    bool hookless(Volta v) => hooklessVoltas.contains(v.measure);
    for (final original in sorted) {
      final cur = (original, hookless(original));
      if (out.isEmpty) {
        out.add(cur);
        continue;
      }
      final toMerge = <(Volta, bool)>[];
      while (out.isNotEmpty && cur.$1.measure <= out.last.$1.lastMeasure) {
        toMerge.add(out.removeLast());
      }
      (Volta, bool)? current = cur;
      while (toMerge.isNotEmpty && current != null) {
        var c = current;
        var rem = toMerge.last;
        if (c.$1.measure != rem.$1.measure) {
          out.add((Volta(rem.$1.measure, c.$1.measure - 1, rem.$1.passes), rem.$2));
          rem = (Volta(c.$1.measure, rem.$1.lastMeasure, rem.$1.passes), rem.$2);
        }
        toMerge.removeLast();
        if (c.$1.lastMeasure < rem.$1.lastMeasure) {
          final t = c;
          c = rem;
          rem = t;
        }
        rem = (Volta(rem.$1.measure, rem.$1.lastMeasure, rem.$1.passes.where(c.$1.passes.contains).toSet()), rem.$2);
        out.add(rem);
        if (c.$1.lastMeasure != rem.$1.lastMeasure) {
          current = (Volta(rem.$1.lastMeasure + 1, c.$1.lastMeasure, c.$1.passes), c.$2);
        } else {
          out.addAll(toMerge);
          toMerge.clear();
          current = null;
        }
      }
      if (current != null) out.add(current);
    }
    return out;
  }
}
