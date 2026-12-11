import 'dart:math' as math;

import 'package:score_model/score_model.dart';

import 'engraving.dart';
import 'layout_types.dart';
import 'smufl.dart';

const graceScale = 0.65;
const _clefChangeScale = 0.8;

/// Space between a barline and the key or time change drawn after it.
const _changePad = 0.7;

/// Space on each side of a clef change drawn before a barline.
const _clefPad = 0.5;
const _numberScale = 0.5;
const _tupletScale = 0.7;
const _fingerScale = 0.85;
const _stemT = Smufl.stemThickness;
const _up = StemDirection.up;
const _down = StemDirection.down;

/// Staff-space y of a staff position (half spaces above the bottom line),
/// measured down from the top line.
double _y(num pos) => (8 - pos) / 2;

/// Staff spaces per quarter so the shortest common note value of [part]
/// fits a head plus an accidental.
double spacesPerQuarterFor(Part part, int ticksPerQuarter, NoteNames names) {
  final lengths = <int>[];
  for (final staff in part.staves) {
    for (final m in staff.measures) {
      for (final v in m.voices) {
        for (final e in v.elements) {
          if (e is Chord && !e.grace) lengths.add(e.ticks(ticksPerQuarter));
        }
      }
    }
  }
  if (lengths.isEmpty) return 4;
  lengths.sort();
  // Tenth percentile, so a stray ornament does not stretch the whole piece.
  final shortest = math.max(1, lengths[lengths.length ~/ 10]) / ticksPerQuarter;
  final named = names != NoteNames.off;
  final head = shortest >= 4
      ? (named ? 1.944 : Smufl.noteheadWhole.width)
      : (named ? 1.432 : Smufl.noteheadBlack.width);
  return ((head + Smufl.accidentalSharp.width + 0.9) / shortest).clamp(2.5, 30.0);
}

Glyph clefGlyph(Clef clef) => switch (clef.sign) {
  ClefSign.g => switch (clef.octaveChange) {
    -1 => Smufl.gClef8vb,
    1 => Smufl.gClef8va,
    -2 => Smufl.gClef15mb,
    2 => Smufl.gClef15ma,
    _ => Smufl.gClef,
  },
  ClefSign.f => switch (clef.octaveChange) {
    -1 => Smufl.fClef8vb,
    1 => Smufl.fClef8va,
    -2 => Smufl.fClef15mb,
    2 => Smufl.fClef15ma,
    _ => Smufl.fClef,
  },
  ClefSign.c => clef.octaveChange == -1 ? Smufl.cClef8vb : Smufl.cClef,
  ClefSign.percussion => Smufl.unpitchedPercussionClef1,
};

double clefY(Clef clef) => clef.sign == ClefSign.percussion ? 2 : _y((clef.line - 1) * 2);

/// Key signature staff positions in order of appearance.
List<int> keyPositions(Clef clef, bool sharps) {
  final bottom = clef.bottomLineDiatonic - clef.octaveChange * 7;
  var shift = (30 - bottom) % 7;
  if (shift > 3) shift -= 7;
  final base = sharps ? const [8, 5, 9, 6, 3, 7, 4] : const [4, 7, 3, 6, 2, 5, 1];
  final out = [for (final p in base) p + shift];
  if (sharps && shift == 1) {
    out[0] -= 7;
    out[2] -= 7;
  }
  return out;
}

typedef Placed = (Glyph, double, double);

/// Naturals cancelling [from] then the accidentals of [to]; x from 0.
({List<Placed> glyphs, double width}) keySignature(Clef clef, int from, int to) {
  if (clef.sign == ClefSign.percussion) return (glyphs: const <Placed>[], width: 0.0);
  final out = <Placed>[];
  var x = 0.0;
  var width = 0.0;
  if (from != 0) {
    final pos = keyPositions(clef, from > 0);
    final keep = (to != 0 && to.sign == from.sign) ? to.abs() : 0;
    for (var i = keep; i < from.abs() && i < 7; i++) {
      out.add((Smufl.accidentalNatural, x, _y(pos[i])));
      width = x + Smufl.accidentalNatural.width;
      x += Smufl.accidentalNatural.width + 0.12;
    }
    if (out.isNotEmpty) x += 0.3;
  }
  if (to != 0) {
    final pos = keyPositions(clef, to > 0);
    final g = to > 0 ? Smufl.accidentalSharp : Smufl.accidentalFlat;
    for (var i = 0; i < to.abs() && i < 7; i++) {
      out.add((g, x, _y(pos[i])));
      width = x + g.width;
      x += g.width + 0.1;
    }
  }
  return (glyphs: out, width: width);
}

const _timeDigits = [
  Smufl.timeSig0,
  Smufl.timeSig1,
  Smufl.timeSig2,
  Smufl.timeSig3,
  Smufl.timeSig4,
  Smufl.timeSig5,
  Smufl.timeSig6,
  Smufl.timeSig7,
  Smufl.timeSig8,
  Smufl.timeSig9,
];

const _tupletDigits = [
  Smufl.tuplet0,
  Smufl.tuplet1,
  Smufl.tuplet2,
  Smufl.tuplet3,
  Smufl.tuplet4,
  Smufl.tuplet5,
  Smufl.tuplet6,
  Smufl.tuplet7,
  Smufl.tuplet8,
  Smufl.tuplet9,
];

const _fingerDigits = [
  Smufl.fingering0,
  Smufl.fingering1,
  Smufl.fingering2,
  Smufl.fingering3,
  Smufl.fingering4,
  Smufl.fingering5,
  Smufl.fingering6,
  Smufl.fingering7,
  Smufl.fingering8,
  Smufl.fingering9,
];

List<Glyph> _digits(String text, List<Glyph> set) => [
  for (final c in text.codeUnits)
    if (c >= 48 && c <= 57) set[c - 48],
];

({List<Placed> glyphs, double width}) timeSignature(TimeSignature ts) {
  final top = _digits('${ts.beats}', _timeDigits);
  final bottom = _digits('${ts.beatType}', _timeDigits);
  double w(List<Glyph> gs) => gs.fold(0.0, (a, g) => a + g.advance);
  final width = math.max(w(top), w(bottom));
  final out = <Placed>[];
  for (final (gs, y) in [(top, 1.0), (bottom, 3.0)]) {
    var x = (width - w(gs)) / 2;
    for (final g in gs) {
      out.add((g, x, y));
      x += g.advance;
    }
  }
  return (glyphs: out, width: width);
}

Glyph _restGlyph(NoteValue v) => switch (v) {
  NoteValue.breve => Smufl.restDoubleWhole,
  NoteValue.whole => Smufl.restWhole,
  NoteValue.half => Smufl.restHalf,
  NoteValue.quarter => Smufl.restQuarter,
  NoteValue.eighth => Smufl.rest8th,
  NoteValue.sixteenth => Smufl.rest16th,
  NoteValue.thirtySecond => Smufl.rest32nd,
  NoteValue.sixtyFourth => Smufl.rest64th,
  NoteValue.hundredTwentyEighth => Smufl.rest128th,
  NoteValue.twoHundredFiftySixth => Smufl.rest256th,
  NoteValue.fiveHundredTwelfth => Smufl.rest512th,
  NoteValue.thousandTwentyFourth => Smufl.rest1024th,
};

Glyph _flagGlyph(int beams, bool up) => switch (beams) {
  1 => up ? Smufl.flag8thUp : Smufl.flag8thDown,
  2 => up ? Smufl.flag16thUp : Smufl.flag16thDown,
  3 => up ? Smufl.flag32ndUp : Smufl.flag32ndDown,
  4 => up ? Smufl.flag64thUp : Smufl.flag64thDown,
  5 => up ? Smufl.flag128thUp : Smufl.flag128thDown,
  6 => up ? Smufl.flag256thUp : Smufl.flag256thDown,
  7 => up ? Smufl.flag512thUp : Smufl.flag512thDown,
  _ => up ? Smufl.flag1024thUp : Smufl.flag1024thDown,
};

Glyph _accidentalGlyph(Accidental a) => switch (a) {
  Accidental.doubleFlat => Smufl.accidentalDoubleFlat,
  Accidental.flat => Smufl.accidentalFlat,
  Accidental.natural => Smufl.accidentalNatural,
  Accidental.sharp => Smufl.accidentalSharp,
  Accidental.doubleSharp => Smufl.accidentalDoubleSharp,
};

double _stemLength(int beams) => switch (beams) {
  <= 2 => 3.5,
  3 => 4.25,
  4 => 5.0,
  _ => 5.75,
};

const _solfege = ['Do', 'Re', 'Mi', 'Fa', 'So', 'La', 'Si'];

class _Job {
  _Job(this.chord, this.voiceNo, this.order, this.tick, this.clef, this.forced, this.glyphs)
    : pos = [for (final h in chord.heads) h.spelling.diatonicIndex - clef.bottomLineDiatonic];

  final Chord chord;
  final int voiceNo;
  final int order;
  final Tick tick;
  final Clef clef;
  final StemDirection? forced;
  final List<Glyph> glyphs;
  final List<int> pos;
  late final List<Accidental?> acc;

  StemDirection dir = _up;
  double base = 0;

  // Geometry relative to [base].
  List<double> headDx = const [];
  List<double> accDx = const [];
  double headLeft = 0;
  double headRight = 0;
  double left = 0;
  double right = 0;
  double dotX = 0;
  bool hasStem = false;
  double stemDx = 0;
  double stemStartY = 0;
  double stemEndY = 0;
  int beamLine = -1;

  int chordIndex = -1;
  List<int> headIndices = const [];

  Tick get offset => chord.offset;
  bool get grace => chord.grace;
  double get scale => grace ? graceScale : 1.0;
  int get beams => chord.duration.value.beams;
  double get width => glyphs.fold(0.0, (a, g) => math.max(a, g.width)) * scale;
  int get highPos => pos.reduce(math.max);
  int get lowPos => pos.reduce(math.min);
}

class _HeadRec {
  _HeadRec({
    required this.head,
    required this.event,
    required this.role,
    required this.staff,
    required this.voice,
    required this.measure,
    required this.pass,
    required this.tick,
    required this.end,
    required this.pos,
    required this.accidental,
    required this.grace,
    required this.dx,
    required this.y,
    required this.halfWidth,
    required this.tieStartDx,
    required this.tieUp,
  });

  final NoteHead head;
  NoteEventId? event;
  RoleId role;
  final int staff;
  final int voice;
  final int measure;
  final int pass;
  final Tick tick;
  final Tick end;
  final int pos;
  final Accidental? accidental;
  final bool grace;
  final double dx;
  double y;
  final double halfWidth;
  final double tieStartDx;
  final bool tieUp;
}

class _HeaderDraft {
  _HeaderDraft(this.at, this.clefs, this.key, this.time);
  final Tick at;
  final List<Clef> clefs;
  final KeySignature key;
  final TimeSignature time;
}

/// Turns one part of a [Score] into positioned items along the unrolled
/// performance timeline.
class Engraver {
  Engraver(this.score, PartId partId, this.noteNames, this.fingering, [this.tab])
    : part = score.part(partId),
      tpq = score.ticksPerQuarter;

  final Score score;
  final Part part;
  final NoteNames noteNames;
  final bool fingering;
  final TabStaff? tab;

  /// Space between tab lines, wider than staff lines so numbers fit.
  static const tabGap = 1.5;
  final int tpq;

  int get _staves => part.staves.length;
  final _items = <Item>[];
  final _beams = <BeamLine>[];
  final _beamSizes = <int>[];
  final _heads = <_HeadRec>[];
  final _chords = <List<int>>[];
  late final _minY = List<double>.filled(_staves, 0);
  late final _maxY = List<double>.filled(_staves, 4);
  late final List<Map<int, StaffMeasure>> _byMeasure;
  late final List<List<Clef>> _clefStart;
  late final List<List<Clef>> _clefEnd;
  late final List<KeySignature> _keys;
  late final List<TimeSignature> _times;

  /// Whole-measure rests waiting for the next barline: staff, tick, y, glyph.
  final _wholeRests = <(int, num, double, Glyph)>[];
  final _barlines = <(Tick, double)>[];

  /// Room made for an inline change: tick and staff spaces.
  final _gaps = <(Tick, double)>[];
  final _drafts = <_HeaderDraft>[];

  Engraving build() {
    _prepare();
    final unrolled = score.unrolledMeasures;
    var clefs = <Clef>[];
    var key = KeySignature.cMajor;
    var time = TimeSignature.common;
    for (var i = 0; i < unrolled.length; i++) {
      final u = unrolled[i];
      final startClefs = [for (var s = 0; s < _staves; s++) _clefStart[s][u.measure]];
      final k = _keys[u.measure];
      final ts = _times[u.measure];
      final rests = [..._wholeRests];
      _wholeRests.clear();
      var restShift = 0.0;
      final midClefs = <(Tick, int, Clef)>[];
      var lead = 0.0;
      for (var s = 0; s < _staves; s++) {
        lead = math.max(lead, _staffMeasure(u, s, midClefs));
      }
      var barDx = -(math.max(lead, 0.6) + 0.8);
      if (i == 0) {
        _drafts.add(_HeaderDraft(u.performanceStart, startClefs, k, ts));
      } else {
        final clefChange = [for (var s = 0; s < _staves; s++) startClefs[s] != clefs[s] ? startClefs[s] : null];
        final keyChange = k.fifths != key.fifths;
        final timeChange = ts != time;
        if (keyChange || timeChange || clefChange.any((c) => c != null)) {
          final (bar, room) = _inlineChange(
            u.performanceStart,
            barDx,
            clefChange,
            startClefs,
            keyChange ? key : null,
            k,
            timeChange ? ts : null,
          );
          _gaps.add((u.performanceStart, room));
          // A clef change pushes the barline right; keep a whole rest centred.
          restShift = (room - (barDx - bar)) / 2;
          barDx = bar;
          _drafts.add(_HeaderDraft(u.performanceStart, startClefs, k, ts));
        }
        _barlines.add((u.performanceStart, barDx));
        _measureNumber(u, barDx);
      }
      _emitWholeRests(rests, restShift);
      midClefs.sort((a, b) => a.$1.compareTo(b.$1));
      var current = startClefs;
      for (final (t, s, c) in midClefs) {
        final room = clefGlyph(c).width * _clefChangeScale + 0.4 + _clefPad;
        if (_gaps.isNotEmpty && _gaps.last.$1 == t) {
          _gaps[_gaps.length - 1] = (t, math.max(_gaps.last.$2, room));
        } else {
          _gaps.add((t, room));
        }
        current = [...current]..[s] = c;
        final draft = _HeaderDraft(t, current, k, ts);
        if (_drafts.last.at == t) {
          _drafts[_drafts.length - 1] = draft;
        } else {
          _drafts.add(draft);
        }
      }
      clefs = [for (var s = 0; s < _staves; s++) _clefEnd[s][u.measure]];
      key = k;
      time = ts;
    }
    _emitWholeRests([..._wholeRests], 0);
    _ties();
    return _finish(unrolled);
  }

  void _prepare() {
    _byMeasure = [
      for (final st in part.staves) {for (final m in st.measures) m.index: m},
    ];
    _keys = [];
    _times = [];
    var key = KeySignature.cMajor;
    var time = TimeSignature.common;
    for (final m in score.measures) {
      key = m.key ?? key;
      time = m.time ?? time;
      _keys.add(key);
      _times.add(time);
    }
    _clefStart = [];
    _clefEnd = [];
    for (var s = 0; s < _staves; s++) {
      final starts = <Clef>[];
      final ends = <Clef>[];
      var c = part.staves[s].clef;
      for (var m = 0; m < score.measures.length; m++) {
        final changes = [...?_byMeasure[s][m]?.clefChanges]..sort((a, b) => a.offset.compareTo(b.offset));
        for (final ch in changes) {
          if (ch.offset <= 0) c = ch.clef;
        }
        starts.add(c);
        // A change at the very end belongs to the next measure's barline.
        var end = c;
        for (final ch in changes) {
          if (ch.offset < score.measures[m].length) end = ch.clef;
          c = ch.clef;
        }
        ends.add(end);
      }
      _clefStart.add(starts);
      _clefEnd.add(ends);
    }
  }

  // ---------------------------------------------------------------- items

  void _track(int staff, double top, double bottom) {
    if (staff < 0) return;
    if (top < _minY[staff]) _minY[staff] = top;
    if (bottom > _maxY[staff]) _maxY[staff] = bottom;
  }

  /// Glyph whose left edge (not origin) sits at [left].
  void _glyphAt(
    int staff,
    num t,
    double left,
    double y,
    Glyph g, {
    double scale = 1,
    ItemInk ink = ItemInk.plain,
    int ref = -1,
  }) {
    _items.add(Item.glyph(staff, t, left - g.left * scale, y, g, scale: scale, ink: ink, ref: ref));
    _track(staff, y - g.top * scale, y - g.bottom * scale);
  }

  void _line(
    int staff,
    num t0,
    double dx0,
    double y0,
    num t1,
    double dx1,
    double y1,
    double thickness, {
    ItemInk ink = ItemInk.plain,
    int ref = -1,
    bool clip = false,
  }) {
    _items.add(Item.line(staff, t0, dx0, y0, t1, dx1, y1, thickness, ink: ink, ref: ref, flag: clip));
    _track(staff, math.min(y0, y1), math.max(y0, y1));
  }

  Glyph _headGlyph(NoteValue v, Spelling sp, bool grace) {
    if (noteNames != NoteNames.off && !grace && v != NoteValue.breve) {
      final kind = switch (v) {
        NoteValue.whole => 'Whole',
        NoteValue.half => 'Half',
        _ => 'Black',
      };
      final name = noteNames == NoteNames.letters
          ? 'note${sp.step.letter}${switch (sp.alter) {
              -1 => 'Flat',
              1 => 'Sharp',
              _ => '',
            }}$kind'
          : 'note${_solfege[sp.step.index]}$kind';
      final g = Smufl.named[name];
      if (g != null) return g;
    }
    return switch (v) {
      NoteValue.breve => Smufl.noteheadDoubleWhole,
      NoteValue.whole => Smufl.noteheadWhole,
      NoteValue.half => Smufl.noteheadHalf,
      _ => Smufl.noteheadBlack,
    };
  }

  // -------------------------------------------------------- staff measure

  /// Engraves one staff of one unrolled measure. Returns how far its first
  /// beat reaches left of the measure start, in staff spaces.
  double _staffMeasure(UnrolledMeasure u, int s, List<(Tick, int, Clef)> midClefs) {
    final sm = _byMeasure[s][u.measure];
    if (sm == null) return 0;
    final start = u.performanceStart;
    final length = score.measures[u.measure].length;
    final changes = sm.clefChanges.where((c) => c.offset > 0 && c.offset < length).toList()
      ..sort((a, b) => a.offset.compareTo(b.offset));
    Clef clefAt(Tick off) {
      var c = _clefStart[s][u.measure];
      for (final ch in changes) {
        if (ch.offset <= off) c = ch.clef;
      }
      return c;
    }

    final voices = [...sm.voices]..sort((a, b) => a.number.compareTo(b.number));
    final shown = [
      for (final v in voices)
        if (v.elements.any((e) => e is Chord || (e is Rest && !e.hidden))) v,
    ];
    final multi = shown.length >= 2;
    StemDirection? forcedOf(Voice v) => !multi ? null : (identical(v, shown.first) ? _up : _down);

    final byVoice = <List<_Job>>[];
    final all = <_Job>[];
    var order = 0;
    for (final v in voices) {
      final list = <_Job>[];
      for (final e in v.elements) {
        if (e is! Chord || e.heads.isEmpty) continue;
        final glyphs = [for (final h in e.heads) _headGlyph(e.duration.value, h.spelling, e.grace)];
        final j = _Job(e, v.number, order++, start + e.offset, clefAt(e.offset), forcedOf(v), glyphs);
        list.add(j);
        all.add(j);
      }
      byVoice.add(list);
    }

    _accidentals(all, _keys[u.measure]);
    final groups = [for (final list in byVoice) ..._groups(list)];
    for (final j in all) {
      if (!j.grace) _layout(j);
    }
    if (multi) _collisions(all);
    for (final list in byVoice) {
      _placeGraces(list);
    }
    for (final g in groups) {
      _beam(g, s);
    }
    for (final j in all) {
      _emitChord(j, s, u);
    }
    for (final g in groups) {
      _emitBeams(g);
    }

    var lead = 0.0;
    for (final j in all) {
      if (j.offset == 0) lead = math.max(lead, -(j.base + j.left));
    }
    for (var vi = 0; vi < voices.length; vi++) {
      final v = voices[vi];
      final forced = forcedOf(v);
      for (final e in v.elements) {
        if (e is Rest) {
          final reach = _rest(e, forced, u, s);
          if (e.offset == 0 && !e.wholeMeasure) lead = math.max(lead, reach);
        }
      }
      _tuplets(v, byVoice[vi], forced, u, s);
    }

    for (final ch in changes) {
      var left = -0.6;
      for (final j in all) {
        if (j.offset == ch.offset) left = math.min(left, j.base + j.left);
      }
      final g = clefGlyph(ch.clef);
      _glyphAt(
        s,
        start + ch.offset,
        left - 0.4 - g.width * _clefChangeScale,
        clefY(ch.clef),
        g,
        scale: _clefChangeScale,
      );
      midClefs.add((start + ch.offset, s, ch.clef));
    }
    return lead;
  }

  void _accidentals(List<_Job> jobs, KeySignature key) {
    final keyAlter = List<int>.filled(7, 0);
    const sharpOrder = [3, 0, 4, 1, 5, 2, 6];
    const flatOrder = [6, 2, 5, 1, 4, 0, 3];
    for (var i = 0; i < key.fifths.abs() && i < 7; i++) {
      if (key.fifths > 0) {
        keyAlter[sharpOrder[i]] = 1;
      } else {
        keyAlter[flatOrder[i]] = -1;
      }
    }
    final sorted = [...jobs]
      ..sort((a, b) {
        if (a.offset != b.offset) return a.offset.compareTo(b.offset);
        if (a.grace != b.grace) return a.grace ? -1 : 1;
        if (a.voiceNo != b.voiceNo) return a.voiceNo.compareTo(b.voiceNo);
        return a.order.compareTo(b.order);
      });
    final state = <int, int>{};
    for (final j in sorted) {
      j.acc = [
        for (final h in j.chord.heads)
          () {
            final sp = h.spelling;
            final expected = state[sp.diatonicIndex] ?? keyAlter[sp.step.index];
            final show = sp.showAccidental ?? (!h.tiedBackward && sp.alter != expected);
            if (show) state[sp.diatonicIndex] = sp.alter;
            return show ? Accidental.ofAlter(sp.alter) : null;
          }(),
      ];
    }
  }

  List<List<_Job>> _groups(List<_Job> jobs) {
    final groups = <List<_Job>>[];
    var main = <_Job>[];
    var grace = <_Job>[];
    void close(bool g) {
      final cur = g ? grace : main;
      if (cur.length >= 2) groups.add(cur);
      if (g) {
        grace = [];
      } else {
        main = [];
      }
    }

    for (final j in jobs) {
      final c = j.chord;
      if (j.beams == 0 || c.beam == BeamRole.none) {
        close(j.grace);
        continue;
      }
      if (c.beam == BeamRole.begin) close(j.grace);
      (j.grace ? grace : main).add(j);
      if (c.beam == BeamRole.end) close(j.grace);
    }
    close(false);
    close(true);

    final grouped = <_Job>{};
    for (final g in groups) {
      final dir = _direction(g);
      for (final j in g) {
        j.dir = dir;
        grouped.add(j);
      }
    }
    for (final j in jobs) {
      if (!grouped.contains(j)) j.dir = _direction([j]);
    }
    return groups;
  }

  StemDirection _direction(List<_Job> g) {
    for (final j in g) {
      final st = j.chord.stem;
      if (st != null) return st;
    }
    if (g.first.grace) return _up;
    final forced = g.first.forced;
    if (forced != null) return forced;
    var high = -1000, low = 1000;
    for (final j in g) {
      high = math.max(high, j.highPos);
      low = math.min(low, j.lowPos);
    }
    return (4 - low) > (high - 4) ? _up : _down;
  }

  void _collisions(List<_Job> all) {
    final byOffset = <Tick, List<_Job>>{};
    for (final j in all) {
      if (!j.grace) byOffset.putIfAbsent(j.offset, () => []).add(j);
    }
    for (final list in byOffset.values) {
      for (final d in list.where((j) => j.dir == _down)) {
        for (final up in list.where((j) => j.dir == _up && j.voiceNo != d.voiceNo)) {
          var clash = false;
          for (final p in d.pos) {
            for (final q in up.pos) {
              if ((p - q).abs() <= 1) clash = true;
            }
          }
          if (!clash) continue;
          final unison =
              d.pos.length == up.pos.length &&
              d.pos.toSet().containsAll(up.pos) &&
              d.glyphs.first == up.glyphs.first &&
              d.chord.duration.dots == up.chord.duration.dots;
          if (unison) continue;
          d.base = math.max(d.base, up.base + up.headRight - d.left);
        }
      }
    }
  }

  void _layout(_Job j) {
    final c = j.chord;
    final sc = j.scale;
    final w = j.width;
    final n = c.heads.length;
    final byPos = List<int>.generate(n, (i) => i)..sort((a, b) => j.pos[a].compareTo(j.pos[b]));
    j.hasStem = c.duration.value.hasStem;
    final shift = w - (j.hasStem ? _stemT * sc : 0);
    j.headDx = List<double>.filled(n, 0);
    final up = j.dir == _up || !j.hasStem;
    final walk = up ? byPos : byPos.reversed.toList();
    int? prev;
    var prevShifted = false;
    for (final i in walk) {
      if (prev != null && (j.pos[i] - prev).abs() <= 1 && !prevShifted) {
        j.headDx[i] = up ? shift : -shift;
        prevShifted = true;
      } else {
        prevShifted = false;
      }
      prev = j.pos[i];
    }
    j.headLeft = j.headDx.reduce(math.min) - w / 2;
    j.headRight = j.headDx.reduce(math.max) + w / 2;

    j.accDx = List<double>.filled(n, double.nan);
    final columns = <List<int>>[];
    for (final i in byPos.reversed) {
      if (j.acc[i] == null) continue;
      var placed = false;
      for (final col in columns) {
        if (col.every((o) => (j.pos[o] - j.pos[i]).abs() >= 6)) {
          col.add(i);
          placed = true;
          break;
        }
      }
      if (!placed) columns.add([i]);
    }
    var right = j.headLeft - 0.18 * sc;
    var left = j.headLeft;
    for (final col in columns) {
      var colW = 0.0;
      for (final i in col) {
        colW = math.max(colW, _accidentalGlyph(j.acc[i]!).width * sc);
      }
      for (final i in col) {
        j.accDx[i] = right - _accidentalGlyph(j.acc[i]!).width * sc;
      }
      left = right - colW;
      right = left - 0.12 * sc;
    }
    j.left = math.min(j.headLeft, left);

    final dots = c.duration.dots;
    j.dotX = j.headRight + 0.25 * sc;
    j.right = dots > 0 ? j.dotX + dots * 0.5 * sc : j.headRight;

    if (j.hasStem) {
      final g = j.glyphs.first;
      final len = _stemLength(j.beams) * sc;
      final extend = !j.grace && j.forced == null;
      if (j.dir == _up) {
        j.stemDx = w / 2 - _stemT * sc / 2;
        j.stemStartY = _y(j.lowPos) - (g.stemUp?.$2 ?? 0.168) * sc;
        j.stemEndY = _y(j.highPos) - len;
        if (extend) j.stemEndY = math.min(j.stemEndY, 2);
      } else {
        j.stemDx = -w / 2 + _stemT * sc / 2;
        j.stemStartY = _y(j.highPos) - (g.stemDown?.$2 ?? -0.168) * sc;
        j.stemEndY = _y(j.lowPos) + len;
        if (extend) j.stemEndY = math.max(j.stemEndY, 2);
      }
    }
  }

  void _placeGraces(List<_Job> jobs) {
    var i = 0;
    while (i < jobs.length) {
      if (!jobs[i].grace) {
        i++;
        continue;
      }
      final first = i;
      while (i < jobs.length && jobs[i].grace) {
        i++;
      }
      final graces = jobs.sublist(first, i);
      final main = i < jobs.length && jobs[i].offset == graces.last.offset ? jobs[i] : null;
      var cursor = main == null ? -0.6 : main.base + main.left - 0.3;
      for (final g in graces.reversed) {
        _layout(g);
        g.base = cursor - g.right;
        cursor = g.base + g.left - 0.25;
      }
    }
  }

  void _beam(List<_Job> g, int s) {
    final up = g.first.dir == _up;
    final sc = g.first.scale;
    final maxBeams = g.map((j) => j.beams).reduce(math.max);
    final ideal = math.max(3.5, 3.0 + 0.75 * (maxBeams - 1)) * sc;
    double near(_Job j) => up ? _y(j.highPos) : _y(j.lowPos);
    final t0 = g.first.tick, t1 = g.last.tick;
    final x0 = g.first.base, x1 = g.last.base;
    double frac(_Job j) => t1 != t0
        ? (j.tick - t0) / (t1 - t0)
        : x1 == x0
        ? 0
        : (j.base - x0) / (x1 - x0);
    final yA = near(g.first), yB = near(g.last);
    var rise = (yB - yA).clamp(-2.0, 2.0) * 0.5 * sc;
    final inner = g.sublist(1, g.length - 1);
    if (inner.any((j) => up ? near(j) < math.min(yA, yB) : near(j) > math.max(yA, yB))) rise = 0;
    final extend = !g.first.grace && g.first.forced == null;
    double b0;
    if (up) {
      b0 = g.map((j) => near(j) - ideal - rise * frac(j)).reduce(math.min);
      if (extend) b0 = math.min(b0, g.map((j) => 2 - rise * frac(j)).reduce(math.min));
    } else {
      b0 = g.map((j) => near(j) + ideal - rise * frac(j)).reduce(math.max);
      if (extend) b0 = math.max(b0, g.map((j) => 2 - rise * frac(j)).reduce(math.max));
    }
    final half = _stemT * sc / 2;
    final li = _beams.length;
    _beams.add(
      BeamLine(
        s,
        t0.toDouble(),
        g.first.base + g.first.stemDx - half,
        b0,
        t1.toDouble(),
        g.last.base + g.last.stemDx + half,
        b0 + rise,
      ),
    );
    _beamSizes.add(g.length);
    for (final j in g) {
      j.beamLine = li;
      j.stemEndY = b0 + rise * frac(j);
    }
    final depth = (maxBeams - 1) * 0.75 * sc + Smufl.beamThickness * sc;
    final lo = math.min(b0, b0 + rise), hi = math.max(b0, b0 + rise);
    if (up) {
      _track(s, lo, hi + depth);
    } else {
      _track(s, lo - depth, hi);
    }
  }

  void _emitBeams(List<_Job> g) {
    final up = g.first.dir == _up;
    final sc = g.first.scale;
    final ref = _chords.length;
    _chords.add([for (final j in g) ...j.headIndices]);
    final li = g.first.beamLine;
    final th = Smufl.beamThickness * sc;
    final half = _stemT * sc / 2;
    final step = 0.75 * sc * (up ? 1 : -1);
    double sx(_Job j) => j.base + j.stemDx;
    _items.add(
      Item.beam(-1, g.first.tick, sx(g.first) - half, g.last.tick, sx(g.last) + half, 0, th, li, up, ref: ref),
    );
    final maxBeams = g.map((j) => j.beams).reduce(math.max);
    for (var level = 2; level <= maxBeams; level++) {
      final off = step * (level - 1);
      var i = 0;
      while (i < g.length) {
        if (g[i].beams < level) {
          i++;
          continue;
        }
        var k = i;
        while (k + 1 < g.length && g[k + 1].beams >= level) {
          k++;
        }
        if (k > i) {
          _items.add(Item.beam(-1, g[i].tick, sx(g[i]) - half, g[k].tick, sx(g[k]) + half, off, th, li, up, ref: ref));
        } else {
          final leftHook = i == g.length - 1 || (i > 0 && g[i - 1].chord.duration.dots > 0);
          final x = sx(g[i]);
          final len = 1.1 * sc;
          _items.add(
            leftHook
                ? Item.beam(-1, g[i].tick, x - len, g[i].tick, x + half, off, th, li, up, ref: ref)
                : Item.beam(-1, g[i].tick, x - half, g[i].tick, x + len, off, th, li, up, ref: ref),
          );
        }
        i = k + 1;
      }
    }
  }

  NoteEvent? _eventFor(NoteHead h, UnrolledMeasure u, Tick tick) {
    NoteEvent? best;
    var bestScore = 0;
    for (final e in score.index.eventsOf(h.id)) {
      final cost = (e.pass == u.pass ? 0 : 1 << 40) + (e.start - tick).abs();
      if (best == null || cost < bestScore) {
        best = e;
        bestScore = cost;
      }
    }
    return best;
  }

  void _emitChord(_Job j, int s, UnrolledMeasure u) {
    final c = j.chord;
    final sc = j.scale;
    final w = j.width;
    final t = j.tick;
    final n = c.heads.length;
    final chordIndex = _chords.length;
    final headIndices = <int>[];
    _chords.add(headIndices);
    j.chordIndex = chordIndex;
    j.headIndices = headIndices;

    final byPos = List<int>.generate(n, (i) => i)..sort((a, b) => j.pos[a].compareTo(j.pos[b]));
    final rank = List<int>.filled(n, 0);
    for (var r = 0; r < n; r++) {
      rank[byPos[r]] = r;
    }
    bool tieUp(int i) {
      if (j.forced != null) return j.forced == _up;
      if (n.isOdd && rank[i] == n ~/ 2) return j.dir == _down;
      if (n > 1) return rank[i] >= n / 2;
      return j.dir == _down;
    }

    final ext = Smufl.legerLineExtension * sc;
    final ledgerT = Smufl.legerLineThickness * math.max(sc, 0.8);
    void ledger(int line, bool Function(int pos) covers) {
      var l = double.infinity, r = double.negativeInfinity;
      for (var i = 0; i < n; i++) {
        if (!covers(j.pos[i])) continue;
        l = math.min(l, j.base + j.headDx[i] - w / 2);
        r = math.max(r, j.base + j.headDx[i] + w / 2);
      }
      _line(s, t, l - ext, _y(line), t, r + ext, _y(line), ledgerT, ink: ItemInk.chordMuted, ref: chordIndex);
    }

    for (var line = 10; line <= j.highPos; line += 2) {
      ledger(line, (p) => p >= line);
    }
    for (var line = -2; line >= j.lowPos; line -= 2) {
      ledger(line, (p) => p <= line);
    }

    final dots = c.duration.dots;
    final dottedPositions = <int>{};
    final end = t + c.duration.ticks(tpq);
    for (var i = 0; i < n; i++) {
      final h = c.heads[i];
      final dx = j.base + j.headDx[i];
      final y = _y(j.pos[i]);
      final ev = h.tiedBackward ? null : _eventFor(h, u, t);
      final hi = _heads.length;
      _heads.add(
        _HeadRec(
          head: h,
          event: ev?.id,
          role: ev?.role ?? unassignedRole,
          staff: s,
          voice: j.voiceNo,
          measure: u.measure,
          pass: u.pass,
          tick: t,
          end: end,
          pos: j.pos[i],
          accidental: j.acc[i],
          grace: j.grace,
          dx: dx,
          y: y,
          halfWidth: w / 2,
          tieStartDx: dots > 0 ? j.base + j.right + 0.1 : dx + w / 2 + 0.12,
          tieUp: tieUp(i),
        ),
      );
      headIndices.add(hi);
      final g = j.glyphs[i];
      _glyphAt(s, t, dx - g.width * sc / 2, y, g, scale: sc, ink: ItemInk.head, ref: hi);
      final a = j.acc[i];
      if (a != null) {
        _glyphAt(s, t, j.base + j.accDx[i], y, _accidentalGlyph(a), scale: sc, ink: ItemInk.head, ref: hi);
      }
      if (dots > 0) {
        var dp = j.pos[i];
        if (dp.isEven) dp += j.forced == _down ? -1 : 1;
        if (dottedPositions.add(dp)) {
          for (var k = 0; k < dots; k++) {
            _glyphAt(
              s,
              t,
              j.base + j.dotX + k * 0.5 * sc,
              _y(dp),
              Smufl.augmentationDot,
              scale: sc,
              ink: ItemInk.head,
              ref: hi,
            );
          }
        }
      }
    }

    if (j.hasStem) {
      _items.add(
        Item.stem(s, t, j.base + j.stemDx, j.stemStartY, j.stemEndY, _stemT * sc, beam: j.beamLine, ref: chordIndex),
      );
      _track(s, math.min(j.stemStartY, j.stemEndY), math.max(j.stemStartY, j.stemEndY));
      if (j.beamLine < 0 && j.beams > 0) {
        final up = j.dir == _up;
        final g = _flagGlyph(j.beams, up);
        final anchor = (up ? g.stemUp : g.stemDown) ?? (0.0, 0.0);
        final x = j.base + j.stemDx - _stemT * sc / 2;
        _items.add(
          Item.glyph(
            s,
            t,
            x - anchor.$1 * sc,
            j.stemEndY + anchor.$2 * sc,
            g,
            scale: sc,
            ink: ItemInk.chord,
            ref: chordIndex,
          ),
        );
        final oy = j.stemEndY + anchor.$2 * sc;
        _track(s, oy - g.top * sc, oy - g.bottom * sc);
      }
      if (j.grace && j.chord.graceSlash) {
        final x = j.base + j.stemDx;
        final up = j.dir == _up;
        final yLow = j.stemEndY + (up ? 1.6 : -0.4) * sc;
        final yHigh = j.stemEndY + (up ? 0.4 : -1.6) * sc;
        _line(s, t, x - 0.8 * sc, yLow, t, x + 0.9 * sc, yHigh, _stemT * sc, ink: ItemInk.chord, ref: chordIndex);
      }
    }

    final marks = _marks(j, s, chordIndex);
    if (fingering) _fingering(j, s, chordIndex, marks);
  }

  /// Articulations and ornaments. Returns the outermost y used above and below.
  (double, double) _marks(_Job j, int s, int ref) {
    final c = j.chord;
    final sc = j.scale;
    final stemUp = j.hasStem && j.dir == _up;
    final stemDown = j.hasStem && j.dir == _down;
    var top = math.min(_y(j.highPos) - 0.5 * sc, stemUp ? j.stemEndY : double.infinity);
    var bottom = math.max(_y(j.lowPos) + 0.5 * sc, stemDown ? j.stemEndY : double.negativeInfinity);
    if (c.articulations.isEmpty && c.ornament == null) return (top, bottom);
    final above = j.forced != null ? j.forced == _up : (j.hasStem ? !stemUp : j.dir == _down);
    const order = [
      Articulation.staccato,
      Articulation.staccatissimo,
      Articulation.tenuto,
      Articulation.accent,
      Articulation.marcato,
    ];
    var y = above ? top - 0.35 * sc : bottom + 0.35 * sc;
    for (final a in order) {
      if (!c.articulations.contains(a)) continue;
      final g = switch (a) {
        Articulation.staccato => above ? Smufl.articStaccatoAbove : Smufl.articStaccatoBelow,
        Articulation.staccatissimo => above ? Smufl.articStaccatissimoAbove : Smufl.articStaccatissimoBelow,
        Articulation.tenuto => above ? Smufl.articTenutoAbove : Smufl.articTenutoBelow,
        Articulation.accent => above ? Smufl.articAccentAbove : Smufl.articAccentBelow,
        _ => above ? Smufl.articMarcatoAbove : Smufl.articMarcatoBelow,
      };
      final h = (g.top - g.bottom) * sc;
      if (a == Articulation.staccato || a == Articulation.tenuto) {
        var centre = above ? y - h / 2 : y + h / 2;
        if (centre > 0 && centre < 4) {
          centre = above ? (centre - 0.5).floorToDouble() + 0.5 : (centre - 0.5).ceilToDouble() + 0.5;
          if (centre < 0.5) centre = above ? -0.5 : 0.5;
          y = above ? centre + h / 2 : centre - h / 2;
        }
      }
      final originY = above ? y + g.bottom * sc : y + g.top * sc;
      _glyphAt(s, j.tick, j.base - g.width / 2 * sc, originY, g, scale: sc, ink: ItemInk.chord, ref: ref);
      y = above ? y - h - 0.25 * sc : y + h + 0.25 * sc;
    }
    final orn = c.ornament;
    if (orn != null) {
      final g = switch (orn) {
        Ornament.trill => Smufl.ornamentTrill,
        Ornament.mordent => Smufl.ornamentMordent,
        Ornament.invertedMordent => Smufl.ornamentShortTrill,
        Ornament.turn => Smufl.ornamentTurn,
        Ornament.invertedTurn => Smufl.ornamentTurnInverted,
      };
      final h = (g.top - g.bottom) * sc;
      final oAbove = j.forced != _down;
      final edge = oAbove ? math.min(above ? y : top - 0.35, -0.6) : math.max(above ? bottom + 0.35 : y, 4.6);
      final originY = oAbove ? edge + g.bottom * sc : edge + g.top * sc;
      _glyphAt(s, j.tick, j.base - g.width / 2 * sc, originY, g, scale: sc, ink: ItemInk.chord, ref: ref);
      if (oAbove) {
        top = math.min(top, edge - h);
      } else {
        bottom = math.max(bottom, edge + h);
      }
    }
    if (c.articulations.contains(Articulation.fermata)) {
      final fAbove = j.forced != _down;
      final g = fAbove ? Smufl.fermataAbove : Smufl.fermataBelow;
      final h = (g.top - g.bottom) * sc;
      final edge = fAbove
          ? math.min(math.min(above ? y : top - 0.35, top - 0.35), -0.6)
          : math.max(math.max(above ? bottom + 0.35 : y, bottom + 0.35), 4.6);
      final originY = fAbove ? edge + g.bottom * sc : edge + g.top * sc;
      _glyphAt(s, j.tick, j.base - g.width / 2 * sc, originY, g, scale: sc, ink: ItemInk.chord, ref: ref);
      if (fAbove) {
        top = math.min(top, edge - h);
      } else {
        bottom = math.max(bottom, edge + h);
      }
    }
    if (above) {
      top = math.min(top, y);
    } else {
      bottom = math.max(bottom, y);
    }
    return (top, bottom);
  }

  void _fingering(_Job j, int s, int ref, (double, double) marks) {
    final c = j.chord;
    final fingered = [
      for (var i = 0; i < c.heads.length; i++)
        if (c.heads[i].finger != null) i,
    ]..sort((a, b) => j.pos[a].compareTo(j.pos[b]));
    if (fingered.isEmpty) return;
    final above = _staves >= 2 ? s == 0 : j.forced != _down;
    final fs = _fingerScale * j.scale;
    var y = above ? marks.$1 - 0.3 : marks.$2 + 0.3;
    for (final i in above ? fingered : fingered.reversed) {
      final digits = _digits('${c.heads[i].finger}', _fingerDigits);
      final w = digits.fold(0.0, (a, g) => a + g.advance) * fs;
      final h = 1.02 * fs;
      final originY = above ? y : y + h;
      var x = j.base - w / 2;
      for (final g in digits) {
        _items.add(Item.glyph(s, j.tick, x, originY, g, scale: fs, ink: ItemInk.chordMuted, ref: ref));
        x += g.advance * fs;
      }
      _track(s, originY - h, originY);
      y = above ? y - h - 0.1 : y + h + 0.1;
    }
  }

  /// Draws a rest; returns how far it reaches left of its tick.
  double _rest(Rest r, StemDirection? forced, UnrolledMeasure u, int s) {
    if (r.hidden) return 0;
    if (r.wholeMeasure) {
      final g = u.length >= 8 * tpq ? Smufl.restDoubleWhole : Smufl.restWhole;
      var y = g == Smufl.restWhole ? 1.0 : 2.0;
      if (forced == _up) y -= 1;
      if (forced == _down) y += 2;
      _wholeRests.add((s, u.performanceStart + u.length / 2, y, g));
      return 0;
    }
    final v = r.duration.value;
    final g = _restGlyph(v);
    final y = _restY(v, forced);
    final t = u.performanceStart + r.offset;
    _glyphAt(s, t, -g.width / 2, y, g);
    final dotY = y == y.roundToDouble() ? y - 0.5 : y;
    for (var k = 0; k < r.duration.dots; k++) {
      _glyphAt(s, t, g.width / 2 + 0.3 + k * 0.5, dotY, Smufl.augmentationDot);
    }
    return g.width / 2;
  }

  void _emitWholeRests(List<(int, num, double, Glyph)> rests, double shift) {
    for (final (s, t, y, g) in rests) {
      _glyphAt(s, t, shift - g.width / 2, y, g);
    }
  }

  double _restY(NoteValue v, StemDirection? forced) {
    final long = v == NoteValue.whole || v == NoteValue.half || v == NoteValue.breve;
    if (forced == _up) return long ? 0 : 1;
    if (forced == _down) return v == NoteValue.half ? 4 : 3;
    return v == NoteValue.whole ? 1 : 2;
  }

  void _tuplets(Voice v, List<_Job> jobs, StemDirection? forced, UnrolledMeasure u, int s) {
    final jobOf = <Chord, _Job>{for (final j in jobs) j.chord: j};
    TupletRef? refOf(Element e) => switch (e) {
      Chord(grace: false, :final tuplet) => tuplet,
      Rest(hidden: false, :final tuplet) => tuplet,
      _ => null,
    };
    final els = v.elements;
    var i = 0;
    while (i < els.length) {
      final ref = refOf(els[i]);
      if (ref == null) {
        i++;
        continue;
      }
      final group = <Element>[];
      while (i < els.length) {
        final e = els[i];
        if (e is Chord && e.grace) {
          i++;
          continue;
        }
        if (e is Rest && e.hidden && e.tuplet?.group == ref.group) {
          i++;
          final p = e.tuplet!.position;
          if (p == TupletPosition.stop || p == TupletPosition.only) break;
          continue;
        }
        final r = refOf(e);
        if (r == null || r.group != ref.group) break;
        group.add(e);
        i++;
        if (r.position == TupletPosition.stop || r.position == TupletPosition.only) break;
      }
      _tuplet(group, ref, jobOf, forced, u, s);
    }
  }

  void _tuplet(
    List<Element> group,
    TupletRef ref,
    Map<Chord, _Job> jobOf,
    StemDirection? forced,
    UnrolledMeasure u,
    int s,
  ) {
    if (!ref.showNumber || group.isEmpty) return;
    final js = [
      for (final e in group)
        if (e is Chord) jobOf[e],
    ].whereType<_Job>().toList();
    final ups = js.where((j) => j.dir == _up).length;
    final above = forced != null ? forced == _up : (js.isEmpty || ups * 2 >= js.length);
    var edge = above ? double.infinity : double.negativeInfinity;
    for (final e in group) {
      double top, bottom;
      if (e is Chord) {
        final j = jobOf[e];
        if (j == null) continue;
        final stemUp = j.hasStem && j.dir == _up;
        final stemDown = j.hasStem && j.dir == _down;
        top = math.min(_y(j.highPos) - 0.5, stemUp ? j.stemEndY : double.infinity);
        bottom = math.max(_y(j.lowPos) + 0.5, stemDown ? j.stemEndY : double.negativeInfinity);
      } else {
        final g = _restGlyph(e.duration.value);
        final ry = _restY(e.duration.value, forced);
        top = ry - g.top;
        bottom = ry - g.bottom;
      }
      edge = above ? math.min(edge, top) : math.max(edge, bottom);
    }
    if (!edge.isFinite) return;
    final y = above ? edge - 0.9 : edge + 0.9;
    final beamed =
        js.length == group.length &&
        js.first.beamLine >= 0 &&
        js.every((j) => j.beamLine == js.first.beamLine) &&
        _beamSizes[js.first.beamLine] == js.length;
    double dxOf(Element e) => e is Chord ? (jobOf[e]?.base ?? 0) : 0;
    final tA = u.performanceStart + group.first.offset;
    final tB = u.performanceStart + group.last.offset;
    final dA = dxOf(group.first), dB = dxOf(group.last);
    final pseudo = js.isEmpty ? -1 : _chords.length;
    if (js.isNotEmpty) _chords.add([for (final j in js) ...j.headIndices]);
    final ink = js.isEmpty ? ItemInk.plain : ItemInk.chord;

    final digits = _digits('${ref.ratio.actual}', _tupletDigits);
    final w = digits.fold(0.0, (a, g) => a + g.advance) * _tupletScale;
    final tm = (tA + tB) / 2;
    final dm = (dA + dB) / 2;
    final originY = y + 0.75 * _tupletScale;
    var x = dm - w / 2;
    for (final g in digits) {
      _items.add(Item.glyph(s, tm, x, originY, g, scale: _tupletScale, ink: ink, ref: pseudo));
      x += g.advance * _tupletScale;
    }
    _track(s, originY - 1.5 * _tupletScale, originY);
    if (beamed) return;
    final hook = above ? 0.6 : -0.6;
    final l = dA - 0.7, r = dB + 0.7;
    const th = Smufl.tupletBracketThickness;
    _line(s, tA, l, y + hook, tA, l, y, th, ink: ink, ref: pseudo);
    _line(s, tA, l, y, tm, dm - w / 2 - 0.3, y, th, ink: ink, ref: pseudo, clip: true);
    _line(s, tm, dm + w / 2 + 0.3, y, tB, r, y, th, ink: ink, ref: pseudo, clip: true);
    _line(s, tB, r, y, tB, r, y + hook, th, ink: ink, ref: pseudo);
  }

  void _measureNumber(UnrolledMeasure u, double barDx) {
    if (_staves == 0) return;
    final digits = _digits(score.measures[u.measure].number, _tupletDigits);
    if (digits.isEmpty) return;
    final w = digits.fold(0.0, (a, g) => a + g.advance) * _numberScale;
    var x = barDx - 0.3 - w;
    for (final g in digits) {
      _items.add(Item.glyph(0, u.performanceStart, x, -1.3, g, scale: _numberScale, ink: ItemInk.faint));
      x += g.advance * _numberScale;
    }
    _track(0, -1.3 - 1.5 * _numberScale, -1.3);
  }

  /// Draws a small clef, the barline's place, then key and time ending at
  /// [right]. Returns the barline dx and the room all of it takes.
  (double, double) _inlineChange(
    Tick t,
    double right,
    List<Clef?> clefChange,
    List<Clef> clefs,
    KeySignature? from,
    KeySignature to,
    TimeSignature? time,
  ) {
    var clefW = 0.0;
    for (final c in clefChange) {
      if (c != null) clefW = math.max(clefW, clefGlyph(c).width * _clefChangeScale);
    }
    final keyW = from == null
        ? 0.0
        : clefs.fold(0.0, (w, c) => math.max(w, keySignature(c, from.fifths, to.fifths).width));
    final timeW = time == null ? 0.0 : timeSignature(time).width;
    const gap = 0.6;
    final after = keyW + timeW + (keyW > 0 && timeW > 0 ? gap : 0);
    var x = right - after;
    final bar = after > 0 ? x - _changePad : right;
    var room = right - bar;
    if (clefW > 0) {
      final left = bar - _clefPad - clefW;
      for (var s = 0; s < _staves; s++) {
        final c = clefChange[s];
        if (c == null) continue;
        _glyphAt(s, t, left, clefY(c), clefGlyph(c), scale: _clefChangeScale);
      }
      room += clefW + 2 * _clefPad;
    }
    if (keyW > 0) {
      for (var s = 0; s < _staves; s++) {
        for (final (g, dx, y) in keySignature(clefs[s], from!.fifths, to.fifths).glyphs) {
          _glyphAt(s, t, x + dx, y, g);
        }
      }
      x += keyW + gap;
    }
    if (time != null) {
      for (var s = 0; s < _staves; s++) {
        if (clefs[s].sign == ClefSign.percussion && part.staves[s].lines == 1) continue;
        for (final (g, dx, y) in timeSignature(time).glyphs) {
          _glyphAt(s, t, x + dx, y, g);
        }
      }
    }
    return (bar, room);
  }

  /// Extra width ramps up from the last thing placed before each change, so
  /// nothing is anchored inside a ramp and x stays continuous.
  List<(double, double)> _breakpoints() {
    if (_gaps.isEmpty) return const [];
    final anchors = <double>[
      for (final it in _items) ...[it.t0, it.t1],
    ]..sort();
    final out = <(double, double)>[];
    var extra = 0.0;
    for (final (t, room) in _gaps) {
      var lo = 0, hi = anchors.length;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (anchors[mid] < t) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      final from = lo > 0 ? anchors[lo - 1] : t - 1.0;
      if (out.isEmpty || out.last.$1 < from) out.add((from, extra));
      extra += room;
      out.add((t.toDouble(), extra));
    }
    return out;
  }

  void _ties() {
    final order = List<int>.generate(_heads.length, (i) => i)
      ..sort((a, b) {
        final ha = _heads[a], hb = _heads[b];
        if (ha.tick != hb.tick) return ha.tick.compareTo(hb.tick);
        if (ha.grace != hb.grace) return ha.grace ? -1 : 1;
        return a.compareTo(b);
      });
    final pending = <(int, int, int), int>{};
    void stub(int hi) {
      final h = _heads[hi];
      _items.add(
        Item.tie(
          h.staff,
          h.tick,
          h.tieStartDx,
          h.y + (h.tieUp ? -0.6 : 0.6),
          h.tick,
          h.tieStartDx + 1.8,
          h.y + (h.tieUp ? -0.6 : 0.6),
          h.tieUp,
          ref: hi,
        ),
      );
    }

    for (final hi in order) {
      final h = _heads[hi];
      final pitch = h.head.spelling.pitch;
      var key = (h.staff, h.voice, pitch);
      var prev = pending[key];
      bool joins(int p) => h.tick <= _heads[p].end + tpq ~/ 8 && h.tick > _heads[p].tick;
      if (prev == null && h.head.tiedBackward) {
        for (final e in pending.entries) {
          if (e.key.$1 == h.staff && e.key.$3 == pitch && joins(e.value)) {
            key = e.key;
            prev = e.value;
            break;
          }
        }
      }
      // A same-pitch grace before the tie target must not break the tie.
      final passing = h.grace && !h.head.tiedBackward;
      if (prev != null && !passing) {
        final p = _heads[prev];
        if (h.head.tiedBackward && joins(prev)) {
          final dy = p.tieUp ? -0.6 : 0.6;
          _items.add(
            Item.tie(
              p.staff,
              p.tick,
              p.tieStartDx,
              p.y + dy,
              h.tick,
              h.dx - h.halfWidth - 0.12,
              h.y + dy,
              p.tieUp,
              ref: prev,
            ),
          );
          h.event ??= p.event;
          h.role = p.event == h.event ? p.role : h.role;
          pending.remove(key);
        } else if (h.tick > p.tick) {
          stub(prev);
          pending.remove(key);
        }
      }
      if (h.head.tiedForward) {
        if (passing && prev != null) stub(prev);
        pending[(h.staff, h.voice, pitch)] = hi;
      }
    }
    for (final hi in pending.values) {
      stub(hi);
    }
  }

  Engraving _finish(List<UnrolledMeasure> unrolled) {
    // Lyrics sit in a band under their staff; the band pushes the next staff down.
    final sung = <(int, Tick, double, Lyric)>[];
    final seen = <(Chord, int)>{};
    for (final h in _heads) {
      if (h.grace || h.head.tiedBackward) continue;
      final chord = score.index.chordOf(h.head.id);
      if (chord == null || chord.lyrics.isEmpty || !seen.add((chord, h.pass))) continue;
      final lyric = lyricForPass(chord, h.pass);
      if (lyric == null) continue;
      sung.add((h.staff, h.tick, h.dx, lyric));
    }
    final baseline = <int, double>{};
    for (final (s, _, _, _) in sung) {
      baseline.putIfAbsent(s, () {
        final b = (_maxY[s] < 4 ? 4.0 : _maxY[s]) + 2.6;
        _maxY[s] = b + 1.2;
        return b;
      });
    }
    final tops = <double>[];
    var height = 4.0;
    if (_staves > 0) {
      var y = (0.5 - _minY[0]).clamp(3.0, 12.0);
      for (var s = 0; s < _staves; s++) {
        tops.add(y);
        if (s < _staves - 1) {
          y += 4 + ((_maxY[s] - 4) + (-_minY[s + 1]) + 1).clamp(5.0, 14.0);
        }
      }
      height = tops.last + 4 + (_maxY.last - 3.5).clamp(3.0, 12.0);
    }
    final tabTop = tab != null && tab!.strings > 0 && _staves > 0 ? tops.last + math.max(_maxY.last, 4.0) + 2.5 : null;
    if (tabTop != null) height = tabTop + tabGap * (tab!.strings - 1) + 2.5;
    for (final it in _items) {
      if (it.staff >= 0) {
        it.y0 += tops[it.staff];
        it.y1 += tops[it.staff];
        it.staff = -1;
      }
    }
    for (final b in _beams) {
      b.y0 += tops[b.staff];
      b.y1 += tops[b.staff];
      b.staff = -1;
    }
    for (final h in _heads) {
      h.y += tops[h.staff];
    }

    final startTick = unrolled.isEmpty ? 0 : unrolled.first.performanceStart;
    final endTick = unrolled.isEmpty ? 0 : unrolled.last.performanceEnd;
    if (_staves > 0) {
      final yTop = tops.first, yBottom = tops.last + 4;
      for (final (t, dx) in _barlines) {
        _items.add(Item.line(-1, t, dx, yTop, t, dx, yBottom, Smufl.thinBarlineThickness));
      }
      if (unrolled.isNotEmpty) {
        const thick = Smufl.thickBarlineThickness;
        const thickDx = -0.5 - thick / 2;
        const thinDx = thickDx - thick / 2 - Smufl.thinThickBarlineSeparation - Smufl.thinBarlineThickness / 2;
        _items.add(Item.line(-1, endTick, thinDx, yTop, endTick, thinDx, yBottom, Smufl.thinBarlineThickness));
        _items.add(Item.line(-1, endTick, thickDx, yTop, endTick, thickDx, yBottom, thick));
      }
      if (tabTop != null) _tabBarlines(tabTop, endTick, unrolled.isNotEmpty);
    }

    final headers = <HeaderState>[];
    final headerItems = <List<Item>>[];
    for (final d in _drafts) {
      final (items, width) = _header(d, tops);
      headers.add(HeaderState(at: d.at, clefs: d.clefs, key: d.key, time: d.time, width: width));
      headerItems.add(items);
    }
    if (headers.isEmpty) {
      final d = _HeaderDraft(0, [for (final st in part.staves) st.clef], score.keyAt(0), score.timeAt(0));
      final (items, width) = _header(d, tops);
      headers.add(HeaderState(at: 0, clefs: d.clefs, key: d.key, time: d.time, width: width));
      headerItems.add(items);
    }

    final indexed = List<int>.generate(_items.length, (i) => i)
      ..sort((a, b) {
        final c = _items[a].t0.compareTo(_items[b].t0);
        return c != 0 ? c : a.compareTo(b);
      });

    return Engraving(
      ticksPerQuarter: tpq,
      items: [for (final i in indexed) _items[i]],
      beams: _beams,
      lyrics: [
        for (final (s, tick, dx, l) in sung..sort((a, b) => a.$2 != b.$2 ? a.$2 - b.$2 : a.$1 - b.$1))
          PlacedLyric(
            tick: tick,
            dx: dx,
            staff: s,
            y: tops[s] + baseline[s]!,
            text: l.text,
            syllabic: l.syllabic,
            extend: l.extend,
          ),
      ],
      heads: [
        for (final h in _heads)
          PlacedHead(
            headId: h.head.id,
            event: h.event,
            role: h.role,
            staff: h.staff,
            voice: h.voice,
            measure: h.measure,
            pass: h.pass,
            tick: h.tick,
            spelling: h.head.spelling,
            staffPosition: h.pos,
            accidental: h.accidental,
            grace: h.grace,
            tiedBackward: h.head.tiedBackward,
            dx: h.dx,
            y: h.y,
          ),
      ],
      chords: _chords,
      headers: headers,
      headerItems: headerItems,
      staffTops: tops,
      staffLines: [for (final st in part.staves) st.lines],
      height: height,
      spacesPerQuarter: spacesPerQuarterFor(part, tpq, noteNames),
      startTick: startTick,
      endTick: endTick,
      endDx: -0.5,
      breakpoints: _breakpoints(),
      tab: tabTop == null
          ? null
          : TabEngraving(top: tabTop, gap: tabGap, labels: tab!.labels, frets: _frets(), clefX: _clefCentre(tops)),
    );
  }

  /// Same column as the clefs in [_header].
  double _clefCentre(List<double> tops) {
    var x = 0.6;
    if (_staves >= 2) {
      final scale = (tops.last + 4 - tops.first) / Smufl.brace.top;
      x = 0.3 + Smufl.brace.width * scale + 0.25 + 0.6;
    }
    return x + clefGlyph(Clef.treble).width / 2;
  }

  void _tabBarlines(double top, Tick endTick, bool closing) {
    final bottom = top + tabGap * (tab!.strings - 1);
    for (final (t, dx) in _barlines) {
      _items.add(Item.line(-1, t, dx, top, t, dx, bottom, Smufl.thinBarlineThickness));
    }
    if (!closing) return;
    const thick = Smufl.thickBarlineThickness;
    const thickDx = -0.5 - thick / 2;
    const thinDx = thickDx - thick / 2 - Smufl.thinThickBarlineSeparation - Smufl.thinBarlineThickness / 2;
    _items.add(Item.line(-1, endTick, thinDx, top, endTick, thinDx, bottom, Smufl.thinBarlineThickness));
    _items.add(Item.line(-1, endTick, thickDx, top, endTick, thickDx, bottom, thick));
  }

  /// Fret numbers under their heads. Every chord shares one column, the one most of
  /// its heads use, so a head pushed aside by a second does not drag its number along.
  List<PlacedFret> _frets() {
    final strings = tab!.strings;
    final byId = {for (final n in part.notes) n.id: n};
    final columns = <Tick, Map<int, int>>{};
    for (final h in _heads) {
      final key = (h.dx * 100).round();
      final c = columns.putIfAbsent(h.tick, () => {});
      c[key] = (c[key] ?? 0) + 1;
    }
    final dxAt = <Tick, double>{
      for (final MapEntry(key: t, value: c) in columns.entries)
        t: c.entries.reduce((a, b) => b.value > a.value || (b.value == a.value && b.key < a.key) ? b : a).key / 100,
    };
    final seen = <(Tick, int, bool)>{};
    final out = <PlacedFret>[];
    for (var hi = 0; hi < _heads.length; hi++) {
      final h = _heads[hi];
      final ev = h.event == null ? null : byId[h.event];
      final s = ev?.stringNumber, f = ev?.fret;
      if (s == null || f == null || s < 1 || s > strings || f < 0) continue;
      if (!seen.add((h.tick, s, h.grace))) continue;
      final tied = h.head.tiedBackward;
      out.add(
        PlacedFret(
          tick: h.tick,
          dx: h.grace ? h.dx : dxAt[h.tick]!,
          stringNumber: s,
          text: tied ? '($f)' : '$f',
          head: hi,
          grace: h.grace,
        ),
      );
    }
    out.sort((a, b) => a.tick != b.tick ? a.tick.compareTo(b.tick) : a.stringNumber.compareTo(b.stringNumber));
    return out;
  }

  (List<Item>, double) _header(_HeaderDraft d, List<double> tops) {
    final items = <Item>[];
    if (_staves == 0) return (items, 0.0);
    void glyph(double left, double y, Glyph g, [double scale = 1]) =>
        items.add(Item.glyph(-1, 0, left - g.left * scale, y, g, scale: scale));
    var x = 0.6;
    if (_staves >= 2) {
      final span = tops.last + 4 - tops.first;
      final scale = span / Smufl.brace.top;
      glyph(0.3, tops.last + 4, Smufl.brace, scale);
      final lineX = 0.3 + Smufl.brace.width * scale + 0.25;
      items.add(Item.line(-1, 0, lineX, tops.first, 0, lineX, tops.last + 4, Smufl.thinBarlineThickness));
      x = lineX + 0.6;
    }
    var clefW = 0.0;
    for (var s = 0; s < _staves; s++) {
      final g = clefGlyph(d.clefs[s]);
      glyph(x, tops[s] + clefY(d.clefs[s]), g);
      clefW = math.max(clefW, g.width);
    }
    x += clefW + 0.8;
    if (d.key.fifths != 0) {
      var keyW = 0.0;
      for (var s = 0; s < _staves; s++) {
        final k = keySignature(d.clefs[s], 0, d.key.fifths);
        for (final (g, dx, y) in k.glyphs) {
          glyph(x + dx, tops[s] + y, g);
        }
        keyW = math.max(keyW, k.width);
      }
      x += keyW + 0.8;
    }
    final ts = timeSignature(d.time);
    for (var s = 0; s < _staves; s++) {
      if (d.clefs[s].sign == ClefSign.percussion && part.staves[s].lines == 1) continue;
      for (final (g, dx, y) in ts.glyphs) {
        glyph(x + dx, tops[s] + y, g);
      }
    }
    x += ts.width + 1.0;
    return (items, x);
  }
}
