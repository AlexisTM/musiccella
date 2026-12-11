import 'dart:math' as math;

import 'package:score_model/score_model.dart';

import 'fretboard.dart';
import 'profile.dart' show GuitarRoles;

/// Turns any score into something a guitar can play and says where: every note gets a string and fret.
///
/// Pitches outside the neck move by octaves, notes doubled on one pitch merge, and an onset keeps at
/// most one note per string. Positions come from a beam search over onsets that weighs hand stretch,
/// hand moves, height on the neck and open strings, and never puts a new note on a string still ringing
/// unless it has to. Positions a score already gives (tablature) are kept.
class GuitarArranger {
  const GuitarArranger({this.tuning = GuitarTuning.standard, this.maxFret = 20, this.handSpan = 4});

  final GuitarTuning tuning;
  final int maxFret;

  /// Frets one hand position covers without moving.
  final int handSpan;

  static const _beam = 48;
  static const _perGroup = 40;

  int get _low => tuning.open.reduce(math.min);
  int get _high => tuning.open.reduce(math.max) + maxFret;

  Score arrange(Score score) =>
      score.mapParts((p) => p.midiChannel == 9 ? p : p.copyWith(notes: _place(_fit(p.notes))));

  bool _valid(NoteEvent n) {
    final s = n.stringNumber, f = n.fret;
    return s != null &&
        f != null &&
        s >= 1 &&
        s <= tuning.strings &&
        f >= 0 &&
        f <= maxFret &&
        tuning.pitchAt(s, f) == n.pitch;
  }

  List<NoteEvent> _fit(List<NoteEvent> notes) {
    final folded = <NoteEvent>[];
    for (final n in notes) {
      var p = n.pitch;
      while (p < _low) {
        p += 12;
      }
      while (p > _high) {
        p -= 12;
      }
      folded.add(p == n.pitch ? n : n.copyWith(pitch: p, clearPosition: true));
    }
    final byStart = <Tick, List<NoteEvent>>{};
    for (final n in folded) {
      byStart.putIfAbsent(n.start, () => []).add(n);
    }
    final keep = <NoteEvent>{};
    for (final group in byStart.values) {
      final byPitch = <int, NoteEvent>{};
      for (final n in group) {
        final had = byPitch[n.pitch];
        if (had == null || n.duration > had.duration || (n.duration == had.duration && _valid(n) && !_valid(had))) {
          byPitch[n.pitch] = n;
        }
      }
      var chord = byPitch.values.toList()..sort((a, b) => b.pitch - a.pitch);
      if (chord.length > tuning.strings) {
        final top = chord.first, bottom = chord.last;
        final middle = chord.sublist(1, chord.length - 1)
          ..sort((a, b) => b.velocity != a.velocity ? b.velocity - a.velocity : b.duration - a.duration);
        chord = [top, ...middle.take(tuning.strings - 2), bottom];
      }
      keep.addAll(chord);
    }
    return [
      for (final n in folded)
        if (keep.contains(n)) n,
    ];
  }

  List<NoteEvent> _place(List<NoteEvent> notes) {
    if (notes.isEmpty) return notes;
    final groups = <List<NoteEvent>>[];
    final sorted = [...notes]..sort((a, b) => a.start != b.start ? a.start - b.start : b.pitch - a.pitch);
    for (final n in sorted) {
      if (groups.isEmpty || groups.last.first.start != n.start) groups.add([]);
      groups.last.add(n);
    }

    var states = [_State.start(tuning.strings)];
    final history = <List<_State>>[];
    for (final g in groups) {
      final options = _options(g);
      final next = <(int, int), _State>{};
      for (final st in states) {
        for (final o in options) {
          final s = st.then(g, o, handSpan);
          final key = (s.window, s.ringingMask(g.first.start));
          final had = next[key];
          if (had == null || s.cost < had.cost) next[key] = s;
        }
      }
      states = next.values.toList()..sort((a, b) => a.cost.compareTo(b.cost));
      if (states.length > _beam) states = states.sublist(0, _beam);
      history.add(states);
    }

    final placed = <NoteEvent, (int, int)>{};
    for (_State? s = states.first; s != null && s.group != null; s = s.prev) {
      for (var i = 0; i < s.group!.length; i++) {
        placed[s.group![i]] = (s.option!.strings[i], s.option!.frets[i]);
      }
    }
    return [
      for (final n in notes)
        if (placed[n] case (final s, final f)) n.copyWith(stringNumber: s, fret: f) else n,
    ];
  }

  /// Ways to finger one onset, cheapest first. Notes arrive highest first and take strings in the
  /// same order, so a chord never crosses itself.
  List<_Option> _options(List<NoteEvent> group) {
    if (group.every(_valid)) {
      final strings = [for (final n in group) n.stringNumber!], frets = [for (final n in group) n.fret!];
      return [_Option(strings, frets, _local(group, strings, frets))];
    }
    final out = <_Option>[];
    final strings = List<int>.filled(group.length, 0);
    final frets = List<int>.filled(group.length, 0);
    void walk(int i, int minString) {
      if (i == group.length) {
        out.add(_Option(List.of(strings), List.of(frets), _local(group, strings, frets)));
        return;
      }
      final n = group[i];
      if (_valid(n)) {
        if (n.stringNumber! < minString) return;
        strings[i] = n.stringNumber!;
        frets[i] = n.fret!;
        walk(i + 1, n.stringNumber! + 1);
        return;
      }
      for (var s = minString; s <= tuning.strings; s++) {
        final f = n.pitch - tuning.openPitch(s);
        if (f < 0 || f > maxFret) continue;
        strings[i] = s;
        frets[i] = f;
        walk(i + 1, s + 1);
      }
    }

    walk(0, 1);
    if (out.isEmpty) {
      // More notes than strings can order; place each note on its own nearest string.
      final used = <int>{};
      for (var i = 0; i < group.length; i++) {
        final n = group[i];
        var best = 1, bestFret = 0, bestScore = 1 << 30;
        for (var s = 1; s <= tuning.strings; s++) {
          final f = n.pitch - tuning.openPitch(s);
          if (f < 0 || f > maxFret) continue;
          final score = f + (used.contains(s) ? 100 : 0);
          if (score < bestScore) (best, bestFret, bestScore) = (s, f, score);
        }
        used.add(best);
        strings[i] = best;
        frets[i] = bestFret;
      }
      out.add(_Option(List.of(strings), List.of(frets), 50));
    }
    out.sort((a, b) => a.cost.compareTo(b.cost));
    return out.length > _perGroup ? out.sublist(0, _perGroup) : out;
  }

  double _local(List<NoteEvent> group, List<int> strings, List<int> frets) {
    var cost = 0.0, lo = 99, hi = 0, sum = 0, fretted = 0;
    for (var i = 0; i < group.length; i++) {
      final f = frets[i];
      if (f == 0) {
        cost -= 0.6;
      } else {
        lo = math.min(lo, f);
        hi = math.max(hi, f);
        sum += f;
        fretted++;
      }
      final role = group[i].role;
      if (role == GuitarRoles.melody.id && strings[i] >= 5) cost += 0.4;
      if (role == GuitarRoles.bass.id && strings[i] <= 2) cost += 0.4;
    }
    if (fretted > 0) {
      final stretch = hi - lo - (handSpan - 1);
      if (stretch > 0) cost += 8.0 * stretch;
      cost += 0.12 * sum / fretted;
      if (fretted > 4) cost += 3.0 * (fretted - 4);
    }
    return cost;
  }
}

class _Option {
  _Option(this.strings, this.frets, this.cost)
    : lo = frets.where((f) => f > 0).fold(99, math.min),
      hi = frets.where((f) => f > 0).fold(0, math.max);
  final List<int> strings;
  final List<int> frets;
  final double cost;
  final int lo;
  final int hi;
}

class _State {
  _State(this.window, this.ringing, this.cost, this.prev, this.group, this.option);

  _State.start(int strings) : this(0, List<Tick>.filled(strings, 0), 0, null, null, null);

  /// Lowest fret the hand covers; 0 before the first fretted note.
  final int window;

  /// When each string falls silent.
  final List<Tick> ringing;
  final double cost;
  final _State? prev;
  final List<NoteEvent>? group;
  final _Option? option;

  int ringingMask(Tick at) {
    var mask = 0;
    for (var i = 0; i < ringing.length; i++) {
      if (ringing[i] > at) mask |= 1 << i;
    }
    return mask;
  }

  _State then(List<NoteEvent> g, _Option o, int span) {
    var cost = this.cost + o.cost;
    final at = g.first.start;
    final ring = List<Tick>.of(ringing);
    for (var i = 0; i < g.length; i++) {
      final s = o.strings[i] - 1;
      // Cutting a ringing note short is allowed only when nothing else fits.
      if (ring[s] > at) cost += 6;
      ring[s] = g[i].end;
    }
    var w = window;
    if (o.hi > 0 && (w == 0 || o.lo < w || o.hi > w + span - 1)) {
      // The hand sits as low as it can while still covering the notes.
      w = math.min(o.lo, math.max(1, o.hi - span + 1));
      final move = (w - window).abs();
      if (window != 0) cost += 1.0 + 0.7 * move;
    }
    return _State(w, ring, cost, this, g, o);
  }
}
