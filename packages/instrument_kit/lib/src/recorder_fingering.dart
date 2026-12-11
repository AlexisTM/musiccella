enum HoleState { open, closed, half }

/// Which holes a soprano recorder covers for one note, baroque (English) fingering.
class RecorderFingering {
  const RecorderFingering({required this.thumb, required this.front, this.bellClosed = false});

  /// The thumb hole on the back; half is the pinched thumb of the upper octave.
  final HoleState thumb;

  /// Holes 1 to 7 from the mouthpiece down; 6 and 7 are double holes, half when only the small one is covered.
  final List<HoleState> front;

  /// A few top notes also close the bell against the knee.
  final bool bellClosed;

  static const lowest = 72;
  static const highest = 103;

  /// Fingering for a sounding pitch, or null outside the soprano's chart.
  static RecorderFingering? of(int pitch) {
    final code = _chart[pitch];
    if (code == null) return null;
    HoleState pair(String a, String b) => a == 'o' && b == 'o'
        ? HoleState.closed
        : a == 'o' || b == 'o'
        ? HoleState.half
        : HoleState.open;
    HoleState one(String c) => c == 'o' ? HoleState.closed : HoleState.open;
    return RecorderFingering(
      thumb: code[0] == 'x' ? HoleState.half : one(code[0]),
      front: [for (var i = 1; i <= 5; i++) one(code[i]), pair(code[6], code[7]), pair(code[8], code[9])],
      bellClosed: code.length > 10,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RecorderFingering &&
      other.thumb == thumb &&
      other.bellClosed == bellClosed &&
      _sameHoles(other.front, front);

  static bool _sameHoles(List<HoleState> a, List<HoleState> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return a.length == b.length;
  }

  @override
  int get hashCode => Object.hash(thumb, bellClosed, Object.hashAll(front));

  // Thumb, holes 1-5, 6a 6b, 7a 7b ('o' covered, '-' open, 'x' pinched), then 'c' for a closed bell.
  // From the Dolmetsch chart of baroque fingerings for recorders in C.
  static const _chart = {
    72: 'oooooooooo',
    73: 'ooooooooo-',
    74: 'oooooooo--',
    75: 'ooooooo---',
    76: 'oooooo----',
    77: 'ooooo-oooo',
    78: 'oooo-ooo--',
    79: 'oooo------',
    80: 'ooo-ooo---',
    81: 'ooo-------',
    82: 'oo-oo-----',
    83: 'oo--------',
    84: 'o-o-------',
    85: '-oo-------',
    86: '--o-------',
    87: '--oooooo--',
    88: 'xooooo----',
    89: 'xoooo-oo--',
    90: 'xooo-o----',
    91: 'xooo------',
    92: 'xoo-o-----',
    93: 'xoo-------',
    94: 'xoo--ooo--',
    95: 'xoo-oo----',
    96: 'xo--oo----',
    97: 'xo-oo-oo--c',
    98: 'xo-oo-oo--',
    99: 'x-oo-ooo--',
    100: 'x-oo-ooo--c',
    101: 'xoo-oo----c',
    102: 'xoo-oo----',
    103: 'xo--o-----',
  };
}
