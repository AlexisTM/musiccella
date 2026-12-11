import 'package:score_model/score_model.dart';

class LaneSlot {
  const LaneSlot({required this.lane, required this.left, required this.width, this.raised = false, this.overflow = 0});

  final int lane;

  /// Normalized 0..1 across the visualizer.
  final double left;
  final double width;

  /// Drawn above the base row (a black key).
  final bool raised;

  /// -1 below the visible range, 1 above, 0 inside. Overflowing notes are
  /// pinned to the edge lane.
  final int overflow;

  double get centre => left + width / 2;
}

abstract interface class LaneLayout {
  int get laneCount;
  LaneSlot? slotOf(NoteEvent n);
}

class KeyGeometry {
  const KeyGeometry(this.pitch, this.left, this.width, this.black);
  final int pitch;
  final double left;
  final double width;
  final bool black;
  double get right => left + width;
  double get centre => left + width / 2;
}

/// Key positions for a visible pitch window, normalized to 0..1. The window
/// is widened to start and end on white keys.
class KeyboardLayout implements LaneLayout {
  KeyboardLayout(PitchRange visible) : low = _snapDown(visible.low), high = _snapUp(visible.high) {
    final whites = <int>[
      for (var p = low; p <= high; p++)
        if (!isBlack(p)) p,
    ];
    whiteKeys = List.unmodifiable(whites);
    _whiteWidth = 1 / whites.length;
    _geometry = {};
    for (var i = 0; i < whites.length; i++) {
      _geometry[whites[i]] = KeyGeometry(whites[i], i * _whiteWidth, _whiteWidth, false);
    }
    final bw = _whiteWidth * blackWidthRatio;
    for (var p = low; p <= high; p++) {
      if (!isBlack(p)) continue;
      final leftWhite = _geometry[p - 1]!;
      final boundary = leftWhite.right;
      final centre = boundary + _blackShift[p % 12]! * _whiteWidth;
      _geometry[p] = KeyGeometry(p, centre - bw / 2, bw, true);
    }
  }

  static const blackWidthRatio = 0.58;

  // Black keys sit off the white-key boundary like on a real instrument.
  static const _blackShift = {1: -0.08, 3: 0.08, 6: -0.11, 8: 0.0, 10: 0.11};

  final int low;
  final int high;
  late final List<int> whiteKeys;
  late final double _whiteWidth;
  late final Map<int, KeyGeometry> _geometry;

  static bool isBlack(int pitch) => const {1, 3, 6, 8, 10}.contains(pitch % 12);

  static int _snapDown(int p) => isBlack(p) ? p - 1 : p;
  static int _snapUp(int p) => isBlack(p) ? p + 1 : p;

  PitchRange get range => PitchRange(low, high);
  double get whiteKeyWidth => _whiteWidth;

  bool contains(int pitch) => pitch >= low && pitch <= high;

  KeyGeometry key(int pitch) => _geometry[pitch.clamp(low, high)]!;

  Iterable<KeyGeometry> get keys sync* {
    for (var p = low; p <= high; p++) {
      yield _geometry[p]!;
    }
  }

  /// Pitch under a normalized x position, black keys first when [inBlackZone].
  int? pitchAt(double x, {required bool inBlackZone}) {
    if (inBlackZone) {
      for (var p = low; p <= high; p++) {
        final g = _geometry[p]!;
        if (g.black && x >= g.left && x < g.right) return p;
      }
    }
    final i = (x / _whiteWidth).floor();
    if (i < 0 || i >= whiteKeys.length) return null;
    return whiteKeys[i];
  }

  @override
  bool operator ==(Object other) => other is KeyboardLayout && other.low == low && other.high == high;

  @override
  int get hashCode => Object.hash(low, high);

  @override
  int get laneCount => high - low + 1;

  @override
  LaneSlot? slotOf(NoteEvent n) {
    final overflow = n.pitch < low ? -1 : (n.pitch > high ? 1 : 0);
    final g = key(n.pitch);
    return LaneSlot(lane: g.pitch - low, left: g.left, width: g.width, raised: g.black, overflow: overflow);
  }
}
