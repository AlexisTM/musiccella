import 'dart:typed_data';

import 'layout_types.dart';
import 'smufl.dart';

enum ItemKind { glyph, line, stem, beam, tie }

/// How the painter colours an item.
enum ItemInk {
  /// Staff furniture: clefs, barlines, rests.
  plain,

  /// Measure numbers.
  faint,

  /// Follows one note head (feedback colour, muted, role, hidden).
  head,

  /// Follows a chord or beam group (muted, role, hidden).
  chord,

  /// Hidden with its chord, muted with it, otherwise plain ink.
  chordMuted,
}

/// One positioned drawing primitive. x is `tickMap.tickToX(tick) + dx * staffSpace`,
/// y is in staff spaces from the layout top, so zoom never needs a relayout.
class Item {
  Item.glyph(
    this.staff,
    num t,
    double dx,
    double y,
    Glyph this.glyph, {
    this.scale = 1,
    this.ink = ItemInk.plain,
    this.ref = -1,
  }) : kind = ItemKind.glyph,
       t0 = t.toDouble(),
       dx0 = dx,
       y0 = y,
       t1 = t.toDouble(),
       dx1 = dx,
       y1 = y,
       thickness = 0,
       beam = -1,
       flag = false;

  Item.line(
    this.staff,
    num t0,
    this.dx0,
    this.y0,
    num t1,
    this.dx1,
    this.y1,
    this.thickness, {
    this.ink = ItemInk.plain,
    this.ref = -1,
    this.flag = false,
  }) : kind = ItemKind.line,
       t0 = t0.toDouble(),
       t1 = t1.toDouble(),
       glyph = null,
       scale = 1,
       beam = -1;

  /// Stem from the far head to [y1], or to [beam]'s line when set.
  Item.stem(
    this.staff,
    num t,
    double dx,
    this.y0,
    this.y1,
    this.thickness, {
    this.beam = -1,
    this.ink = ItemInk.chord,
    this.ref = -1,
  }) : kind = ItemKind.stem,
       t0 = t.toDouble(),
       t1 = t.toDouble(),
       dx0 = dx,
       dx1 = dx,
       glyph = null,
       scale = 1,
       flag = false;

  /// Beam segment on [beam]'s line, shifted by [y0] spaces; [flag] is true
  /// for stems up (thickness grows downwards).
  Item.beam(
    this.staff,
    num t0,
    this.dx0,
    num t1,
    this.dx1,
    double offset,
    this.thickness,
    this.beam,
    bool up, {
    this.ink = ItemInk.chord,
    this.ref = -1,
  }) : kind = ItemKind.beam,
       t0 = t0.toDouble(),
       t1 = t1.toDouble(),
       y0 = offset,
       y1 = offset,
       glyph = null,
       scale = 1,
       flag = up;

  /// [flag] is true when the tie curves upwards.
  Item.tie(
    this.staff,
    num t0,
    this.dx0,
    this.y0,
    num t1,
    this.dx1,
    this.y1,
    bool up, {
    this.ink = ItemInk.head,
    this.ref = -1,
  }) : kind = ItemKind.tie,
       t0 = t0.toDouble(),
       t1 = t1.toDouble(),
       glyph = null,
       scale = 1,
       thickness = 0,
       beam = -1,
       flag = up;

  final ItemKind kind;

  /// Staff the y values are relative to while engraving; -1 once absolute.
  int staff;
  final double t0;
  final double dx0;
  double y0;
  final double t1;
  final double dx1;
  double y1;
  final Glyph? glyph;
  final double scale;
  final double thickness;
  final ItemInk ink;

  /// Head index for [ItemInk.head], chord index for the chord inks.
  final int ref;
  final int beam;
  final bool flag;
}

/// Primary beam edge at the stem ends, in the same coordinates as [Item].
class BeamLine {
  BeamLine(this.staff, this.t0, this.dx0, this.y0, this.t1, this.dx1, this.y1);

  int staff;
  final double t0;
  final double dx0;
  double y0;
  final double t1;
  final double dx1;
  double y1;
}

/// The tab staff of an engraving, in staff spaces from the layout top.
class TabEngraving {
  TabEngraving({required this.top, required this.gap, required this.labels, required this.frets, required this.clefX})
    : ticks = Float64List.fromList([for (final f in frets) f.tick.toDouble()]);

  /// Top line.
  final double top;

  /// Between two lines; tab lines sit wider apart than staff lines.
  final double gap;
  final List<String> labels;

  /// Centre of the clef column, where TAB is written.
  final double clefX;

  /// In tick order.
  final List<PlacedFret> frets;
  final Float64List ticks;

  double get bottom => top + gap * (labels.length - 1);

  double lineY(int stringNumber) => top + gap * (stringNumber - 1);

  int firstAtOrAfter(double tick) {
    var lo = 0, hi = ticks.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (ticks[mid] < tick) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }
}

class Engraving {
  Engraving({
    required this.ticksPerQuarter,
    required this.items,
    required this.beams,
    required this.heads,
    this.lyrics = const [],
    required this.chords,
    required this.headers,
    required this.headerItems,
    required this.staffTops,
    required this.staffLines,
    required this.height,
    required this.spacesPerQuarter,
    required this.startTick,
    required this.endTick,
    required this.endDx,
    this.breakpoints = const [],
    this.tab,
  }) : maxEnd = _runningMax(items),
       maxDx = _maxDx(items);

  final int ticksPerQuarter;

  /// Sorted by [Item.t0].
  final List<Item> items;
  final List<BeamLine> beams;
  final List<PlacedHead> heads;

  /// Syllables in tick order.
  final List<PlacedLyric> lyrics;

  /// Head indices per chord (beam groups and tuplets get their own entry).
  final List<List<int>> chords;
  final List<HeaderState> headers;

  /// Absolute items per header state, x in [Item.dx0], tick unused.
  final List<List<Item>> headerItems;
  final List<double> staffTops;
  final List<int> staffLines;
  final double height;
  final double spacesPerQuarter;
  final int startTick;
  final int endTick;
  final double endDx;

  /// Breakpoints of the layout's [TickMap], extra width in staff spaces.
  final List<(double, double)> breakpoints;

  final TabEngraving? tab;

  /// Running maximum of [Item.t1], for finding the first visible item.
  final Float64List maxEnd;

  /// Largest horizontal reach of any item from its tick, in staff spaces.
  final double maxDx;

  int firstEndingAfter(double tick) {
    var lo = 0, hi = maxEnd.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (maxEnd[mid] < tick) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  static Float64List _runningMax(List<Item> items) {
    final out = Float64List(items.length);
    var m = double.negativeInfinity;
    for (var i = 0; i < items.length; i++) {
      final e = items[i].t1 > items[i].t0 ? items[i].t1 : items[i].t0;
      if (e > m) m = e;
      out[i] = m;
    }
    return out;
  }

  static double _maxDx(List<Item> items) {
    var m = 0.0;
    for (final it in items) {
      final w = (it.glyph?.right ?? 0) * it.scale;
      for (final d in [it.dx0.abs() + w, it.dx1.abs() + w]) {
        if (d > m) m = d;
      }
    }
    return m;
  }
}
