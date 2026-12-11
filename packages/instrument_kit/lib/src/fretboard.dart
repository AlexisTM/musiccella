import 'dart:math' as math;

import 'package:score_model/score_model.dart';

import 'lanes.dart';

/// Open-string pitches, string 1 (the highest) first.
class GuitarTuning {
  const GuitarTuning(this.id, this.name, this.open);

  final String id;
  final String name;
  final List<int> open;

  static const standard = GuitarTuning('standard', 'Standard', [64, 59, 55, 50, 45, 40]);
  static const dropD = GuitarTuning('dropD', 'Drop D', [64, 59, 55, 50, 45, 38]);
  static const openG = GuitarTuning('openG', 'Open G', [62, 59, 55, 50, 43, 38]);
  static const all = [standard, dropD, openG];

  static GuitarTuning byId(String? id) => all.firstWhere((t) => t.id == id, orElse: () => standard);

  /// Frets the app places notes on, the same for every view and the profile range.
  static const frets = 22;

  int get lowest => open.reduce(math.min);
  int get highest => open.reduce(math.max) + frets;

  int get strings => open.length;

  int openPitch(int stringNumber) => open[stringNumber - 1];

  int pitchAt(int stringNumber, int fret) => openPitch(stringNumber) + fret;

  static const _names = ['C', 'C♯', 'D', 'E♭', 'E', 'F', 'F♯', 'G', 'A♭', 'A', 'B♭', 'B'];

  /// Letter of an open string, lower case for the top string as tab writes it.
  String label(int stringNumber) {
    final n = _names[openPitch(stringNumber) % 12];
    return stringNumber == 1 ? n.toLowerCase() : n;
  }

  @override
  bool operator ==(Object other) => other is GuitarTuning && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// One column of the neck: the open-string column (fret 0) or the space behind fret [fret].
class FretCell {
  const FretCell(this.fret, this.left, this.width);
  final int fret;
  final double left;
  final double width;
  double get right => left + width;
  double get centre => left + width / 2;
}

/// Open column then frets [firstFret]..[lastFret] across 0..1; the highway and neck share it so columns line up.
class FretboardLayout implements LaneLayout {
  FretboardLayout({this.tuning = GuitarTuning.standard, this.firstFret = 1, this.lastFret = 5})
    : assert(firstFret >= 1 && lastFret >= firstFret) {
    final real = [for (var f = firstFret; f <= lastFret; f++) _distance(f) - _distance(f - 1)];
    final sum = real.fold<double>(0, (a, b) => a + b);
    final even = 1 / real.length;
    final widths = [for (final r in real) (1 - _evenness) * r / sum + _evenness * even];
    final open = openWidth;
    var x = open;
    final cells = <FretCell>[FretCell(0, 0, open)];
    for (var i = 0; i < widths.length; i++) {
      final w = widths[i] * (1 - open);
      cells.add(FretCell(firstFret + i, x, w));
      x += w;
    }
    this.cells = List.unmodifiable(cells);
  }

  /// Fits the frets [notes] use, at least [minFrets] wide, within [maxFret].
  factory FretboardLayout.fitting(
    Iterable<NoteEvent> notes, {
    GuitarTuning tuning = GuitarTuning.standard,
    int minFrets = 5,
    int maxFret = GuitarTuning.frets,
  }) {
    var lo = maxFret, hi = 0;
    for (final n in notes) {
      final f = n.fret;
      if (f == null || f == 0) continue;
      lo = math.min(lo, f);
      hi = math.max(hi, f);
    }
    if (hi == 0) return FretboardLayout(tuning: tuning, firstFret: 1, lastFret: minFrets);
    var first = math.max(1, lo - 1);
    var last = math.max(hi, first + minFrets - 1);
    if (last > maxFret) {
      last = maxFret;
      first = math.max(1, math.min(first, last - minFrets + 1));
    }
    return FretboardLayout(tuning: tuning, firstFret: first, lastFret: last);
  }

  static const openWidth = 0.09;
  static const _evenness = 0.35;

  static double _distance(int fret) => 1 - math.pow(2, -fret / 12).toDouble();

  final GuitarTuning tuning;
  final int firstFret;
  final int lastFret;
  late final List<FretCell> cells;

  int get strings => tuning.strings;

  /// Fret positions with dot inlays, as on most guitars.
  static const inlays = {3, 5, 7, 9, 15, 17, 19, 21};
  static const doubleInlays = {12, 24};

  /// Column of [fret]; frets outside the window are pinned to the nearest edge cell.
  FretCell cell(int fret) {
    if (fret <= 0) return cells.first;
    return cells[(fret.clamp(firstFret, lastFret) - firstFret) + 1];
  }

  bool shows(int fret) => fret == 0 || (fret >= firstFret && fret <= lastFret);

  /// Height of string [stringNumber] across the neck, 0 at the top edge, string 1 on top as in tab.
  double stringY(int stringNumber) => (stringNumber - 0.5) / strings;

  /// String and fret under a normalized point, for touch.
  ({int stringNumber, int fret})? hit(double x, double y) {
    if (x < 0 || x > 1 || y < 0 || y > 1) return null;
    final s = (y * strings).floor().clamp(0, strings - 1) + 1;
    for (final c in cells) {
      if (x >= c.left && x < c.right) return (stringNumber: s, fret: c.fret);
    }
    return (stringNumber: s, fret: lastFret);
  }

  @override
  int get laneCount => cells.length;

  @override
  LaneSlot? slotOf(NoteEvent n) {
    final f = n.fret;
    if (f == null) return null;
    final c = cell(f);
    final overflow = f != 0 && f < firstFret ? -1 : (f > lastFret ? 1 : 0);
    return LaneSlot(lane: cells.indexOf(c), left: c.left, width: c.width, overflow: overflow);
  }

  @override
  bool operator ==(Object other) =>
      other is FretboardLayout && other.tuning == tuning && other.firstFret == firstFret && other.lastFret == lastFret;

  @override
  int get hashCode => Object.hash(tuning, firstFret, lastFret);
}
