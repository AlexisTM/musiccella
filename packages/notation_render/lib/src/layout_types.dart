import 'package:score_model/score_model.dart';

/// Names drawn inside note heads.
enum NoteNames { off, letters, solfege }

enum Accidental {
  doubleFlat(-2),
  flat(-1),
  natural(0),
  sharp(1),
  doubleSharp(2);

  const Accidental(this.alter);
  final int alter;

  static Accidental ofAlter(int alter) => values[(alter.clamp(-2, 2)) + 2];
}

/// One drawn occurrence of a note head on the unrolled timeline.
class PlacedHead {
  const PlacedHead({
    required this.headId,
    required this.event,
    required this.role,
    required this.staff,
    required this.voice,
    required this.measure,
    required this.pass,
    required this.tick,
    required this.spelling,
    required this.staffPosition,
    required this.accidental,
    required this.grace,
    required this.tiedBackward,
    required this.dx,
    required this.y,
  });

  final NoteHeadId headId;

  /// Performance event sounding this occurrence. Tied continuations carry
  /// the event of their chain.
  final NoteEventId? event;
  final RoleId role;
  final int staff;
  final int voice;

  /// Written measure index.
  final int measure;
  final int pass;

  /// Performance tick of the chord.
  final Tick tick;
  final Spelling spelling;

  /// Half spaces above the bottom staff line.
  final int staffPosition;
  final Accidental? accidental;
  final bool grace;
  final bool tiedBackward;

  /// Head centre in staff spaces right of `xOfTick(tick)`.
  final double dx;

  /// Head centre in staff spaces below the layout top.
  final double y;
}

/// One syllable under its chord, on the unrolled timeline.
class PlacedLyric {
  const PlacedLyric({
    required this.tick,
    required this.dx,
    required this.staff,
    required this.y,
    required this.text,
    required this.syllabic,
    required this.extend,
  });

  /// Performance tick of the chord it is sung on.
  final Tick tick;

  /// Centre in staff spaces right of `xOfTick(tick)`.
  final double dx;
  final int staff;

  /// Baseline in staff spaces below the layout top.
  final double y;
  final String text;
  final Syllabic syllabic;

  /// Held over the next notes, drawn as a line.
  final bool extend;

  /// The word goes on in the next syllable, joined by a hyphen.
  bool get hyphenAfter => syllabic == Syllabic.begin || syllabic == Syllabic.middle;
}

/// Clefs, key and time signature pinned at the left edge from [at] on.
class HeaderState {
  const HeaderState({
    required this.at,
    required this.clefs,
    required this.key,
    required this.time,
    required this.width,
  });

  final Tick at;

  /// One per staff.
  final List<Clef> clefs;
  final KeySignature key;
  final TimeSignature time;

  /// In staff spaces.
  final double width;
}

/// Tick to x mapping of a layout: linear time plus the room made for the
/// clef, key and time changes drawn after a barline.
///
/// A breakpoint is a tick and the extra width, in staff spaces, added up to
/// it. The extra grows linearly between two breakpoints, so x is continuous
/// and the playhead never jumps.
class TickMap {
  TickMap(this.breakpoints, {required this.pixelsPerTick, required this.staffSpace})
    : _xs = [for (final (t, extra) in breakpoints) t * pixelsPerTick + extra * staffSpace];

  /// Strictly increasing ticks; empty when the layout is purely linear.
  final List<(double, double)> breakpoints;
  final double pixelsPerTick;
  final double staffSpace;
  final List<double> _xs;

  /// Layout x of a performance tick; tick 0 is x 0.
  double tickToX(num tick) {
    final n = breakpoints.length;
    if (n == 0) return tick * pixelsPerTick;
    if (tick <= breakpoints[0].$1) return tick * pixelsPerTick + breakpoints[0].$2 * staffSpace;
    if (tick >= breakpoints[n - 1].$1) return tick * pixelsPerTick + breakpoints[n - 1].$2 * staffSpace;
    var lo = 0, hi = n - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (breakpoints[mid].$1 <= tick) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final t0 = breakpoints[lo].$1, t1 = breakpoints[hi].$1;
    return _xs[lo] + (tick - t0) * (_xs[hi] - _xs[lo]) / (t1 - t0);
  }

  /// Fractional performance tick at layout x, the inverse of [tickToX].
  double xToTick(double x) {
    final n = breakpoints.length;
    if (n == 0) return pixelsPerTick > 0 ? x / pixelsPerTick : 0;
    final edge = x <= _xs[0] ? breakpoints[0] : (x >= _xs[n - 1] ? breakpoints[n - 1] : null);
    if (edge != null) return pixelsPerTick > 0 ? (x - edge.$2 * staffSpace) / pixelsPerTick : edge.$1;
    var lo = 0, hi = n - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (_xs[mid] <= x) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final t0 = breakpoints[lo].$1, t1 = breakpoints[hi].$1;
    final span = _xs[hi] - _xs[lo];
    return span > 0 ? t0 + (x - _xs[lo]) * (t1 - t0) / span : t0;
  }
}

/// A tablature staff under the part's staves: one line per string, labels
/// from string 1 (the highest-pitched) down, as tab draws them top to bottom.
class TabStaff {
  const TabStaff({required this.labels});

  final List<String> labels;

  int get strings => labels.length;

  @override
  bool operator ==(Object other) {
    if (other is! TabStaff || other.labels.length != labels.length) return false;
    for (var i = 0; i < labels.length; i++) {
      if (other.labels[i] != labels[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(labels);
}

/// One fret number on the tab staff, under its note head.
class PlacedFret {
  const PlacedFret({
    required this.tick,
    required this.dx,
    required this.stringNumber,
    required this.text,
    required this.head,
    required this.grace,
  });

  /// Performance tick of the chord.
  final Tick tick;

  /// Centre in staff spaces right of `xOfTick(tick)`, the same column as the head.
  final double dx;

  /// 1 is the top line.
  final int stringNumber;

  /// The fret, in parentheses for a tied continuation.
  final String text;

  /// Index into the engraving's heads, for colour.
  final int head;
  final bool grace;
}
