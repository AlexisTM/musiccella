import 'package:score_model/score_model.dart';

import 'engraver.dart';
import 'engraving.dart';
import 'layout_types.dart';

/// Practice staff layout for one part: the unrolled playback order on one
/// continuous system, x proportional to performance ticks except for the
/// room [tickMap] makes before a clef, key or time change.
///
/// The engraving is computed once; [copyWith] changes zoom or staff size
/// without recomputing it.
class StaffLayout {
  StaffLayout._(this.engraving, this.pixelsPerQuarter, this.staffSpace);

  factory StaffLayout.compute(
    Score score, {
    required PartId part,
    double? pixelsPerQuarter,
    NoteNames noteNames = NoteNames.off,
    bool fingering = false,
    double staffSpace = defaultStaffSpace,
    TabStaff? tab,
  }) {
    final e = Engraver(score, part, noteNames, fingering, tab).build();
    return StaffLayout._(e, pixelsPerQuarter ?? e.spacesPerQuarter * staffSpace, staffSpace);
  }

  static const defaultStaffSpace = 10.0;

  /// Internal positioned items, read by the painter.
  final Engraving engraving;
  final double pixelsPerQuarter;

  /// Distance between two staff lines in logical pixels.
  final double staffSpace;

  StaffLayout copyWith({double? pixelsPerQuarter, double? staffSpace}) =>
      StaffLayout._(engraving, pixelsPerQuarter ?? this.pixelsPerQuarter, staffSpace ?? this.staffSpace);

  int get ticksPerQuarter => engraving.ticksPerQuarter;

  double get pixelsPerTick => pixelsPerQuarter / engraving.ticksPerQuarter;

  /// The one tick to x mapping; everything drawn or scrolled goes through it.
  late final TickMap tickMap = TickMap(engraving.breakpoints, pixelsPerTick: pixelsPerTick, staffSpace: staffSpace);

  /// Layout x of a performance tick; tick 0 is x 0.
  double xOfTick(num performanceTick) => tickMap.tickToX(performanceTick);

  /// Fractional performance tick at layout x.
  double tickOfX(double x) => tickMap.xToTick(x);

  double get height => engraving.height * staffSpace;

  double get heightInSpaces => engraving.height;

  /// Staff spaces per quarter chosen by [autoPixelsPerQuarter].
  double get autoSpacesPerQuarter => engraving.spacesPerQuarter;

  int get staffCount => engraving.staffTops.length;

  /// Logical y of the top line of [staff].
  double staffTop(int staff) => engraving.staffTops[staff] * staffSpace;

  Tick get startTick => engraving.startTick;
  Tick get endTick => engraving.endTick;

  /// Every drawn head occurrence, in emit order: voice by voice within each
  /// staff measure, so not sorted by tick.
  List<PlacedHead> get heads => engraving.heads;

  /// Logical x of a head centre.
  double headX(PlacedHead h) => xOfTick(h.tick) + h.dx * staffSpace;

  List<HeaderState> get headers => engraving.headers;

  /// Header pinned at the left edge while [tick] is under the playhead.
  HeaderState headerAt(num tick) => engraving.headers[headerIndexAt(tick)];

  int headerIndexAt(num tick) {
    final hs = engraving.headers;
    var lo = 0, hi = hs.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (hs[mid].at <= tick) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  /// Pixels per quarter so the shortest common note value of [part] still
  /// fits a note head plus an accidental.
  static double autoPixelsPerQuarter(
    Score score,
    PartId part, {
    double staffSpace = defaultStaffSpace,
    NoteNames noteNames = NoteNames.off,
  }) => spacesPerQuarterFor(score.part(part), score.ticksPerQuarter, noteNames) * staffSpace;
}
