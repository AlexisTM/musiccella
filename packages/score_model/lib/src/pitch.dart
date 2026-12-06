enum Step {
  c(0),
  d(2),
  e(4),
  f(5),
  g(7),
  a(9),
  b(11);

  const Step(this.semitone);
  final int semitone;

  String get letter => name.toUpperCase();

  Step shifted(int steps) => Step.values[(index + steps) % 7];

  static Step parse(String letter) => Step.values.firstWhere((s) => s.name == letter.toLowerCase());
}

/// Written spelling of a pitch. Octave follows scientific notation (C4 = 60).
class Spelling {
  const Spelling(this.step, this.octave, [this.alter = 0, this.showAccidental]);

  final Step step;
  final int octave;

  /// Semitones from the natural step, -2..2.
  final int alter;

  /// Forces (true) or hides (false) the accidental; null lets layout decide.
  final bool? showAccidental;

  int get pitch => (octave + 1) * 12 + step.semitone + alter;

  String get name {
    const marks = {-2: 'bb', -1: 'b', 0: '', 1: '#', 2: 'x'};
    return '${step.letter}${marks[alter]}$octave';
  }

  /// Diatonic position counted in steps from C0, used for vertical placement.
  int get diatonicIndex => octave * 7 + step.index;

  Spelling copyWith({Step? step, int? octave, int? alter, bool? showAccidental}) =>
      Spelling(step ?? this.step, octave ?? this.octave, alter ?? this.alter, showAccidental ?? this.showAccidental);

  /// Default spelling for a MIDI pitch given a key (fifths > 0 prefers sharps).
  factory Spelling.fromPitch(int pitch, {int fifths = 0}) {
    final pc = pitch % 12;
    final octave = pitch ~/ 12 - 1;
    const sharps = [
      (Step.c, 0),
      (Step.c, 1),
      (Step.d, 0),
      (Step.d, 1),
      (Step.e, 0),
      (Step.f, 0),
      (Step.f, 1),
      (Step.g, 0),
      (Step.g, 1),
      (Step.a, 0),
      (Step.a, 1),
      (Step.b, 0),
    ];
    const flats = [
      (Step.c, 0),
      (Step.d, -1),
      (Step.d, 0),
      (Step.e, -1),
      (Step.e, 0),
      (Step.f, 0),
      (Step.g, -1),
      (Step.g, 0),
      (Step.a, -1),
      (Step.a, 0),
      (Step.b, -1),
      (Step.b, 0),
    ];
    var (step, alter) = (fifths >= 0 ? sharps : flats)[pc];
    // Keys far from C spell a few pitch classes with E#, B#, Cb, Fb.
    if (fifths >= 6 && pc == 5) (step, alter) = (Step.e, 1);
    if (fifths >= 7 && pc == 0) (step, alter) = (Step.b, 1);
    if (fifths <= -6 && pc == 11) (step, alter) = (Step.c, -1);
    if (fifths <= -7 && pc == 4) (step, alter) = (Step.f, -1);
    final oct = switch ((step, alter)) {
      (Step.b, 1) => octave - 1,
      (Step.c, -1) => octave + 1,
      _ => octave,
    };
    return Spelling(step, oct, alter);
  }

  @override
  bool operator ==(Object other) =>
      other is Spelling &&
      other.step == step &&
      other.octave == octave &&
      other.alter == alter &&
      other.showAccidental == showAccidental;

  @override
  int get hashCode => Object.hash(step, octave, alter, showAccidental);

  @override
  String toString() => name;
}

/// Inclusive range of MIDI pitches.
class PitchRange {
  const PitchRange(this.low, this.high) : assert(low <= high);

  final int low;
  final int high;

  int get span => high - low + 1;

  bool contains(int pitch) => pitch >= low && pitch <= high;

  int clamp(int pitch) => pitch.clamp(low, high);

  PitchRange expand(int margin) => PitchRange((low - margin).clamp(0, 127), (high + margin).clamp(0, 127));

  static PitchRange? cover(Iterable<int> pitches) {
    int? lo, hi;
    for (final p in pitches) {
      if (lo == null || p < lo) lo = p;
      if (hi == null || p > hi) hi = p;
    }
    return lo == null ? null : PitchRange(lo, hi!);
  }

  Map<String, Object?> toJson() => {'low': low, 'high': high};
  factory PitchRange.fromJson(Map<String, Object?> j) => PitchRange(j['low'] as int, j['high'] as int);

  @override
  bool operator ==(Object other) => other is PitchRange && other.low == low && other.high == high;

  @override
  int get hashCode => Object.hash(low, high);

  @override
  String toString() => 'PitchRange($low..$high)';
}

const _sharpNames = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];

/// Plain name like `C#4`, for logs and labels where spelling is unknown.
String pitchName(int pitch) => '${_sharpNames[pitch % 12]}${pitch ~/ 12 - 1}';

/// Parses names like `C4`, `F#3`, `Bb2`.
int parsePitchName(String name) {
  final m = RegExp(r'^([A-Ga-g])(#|b|x|bb)?(-?\d+)$').firstMatch(name.trim());
  if (m == null) throw FormatException('Bad pitch name', name);
  const alters = {null: 0, '#': 1, 'x': 2, 'b': -1, 'bb': -2};
  return Spelling(Step.parse(m[1]!), int.parse(m[3]!), alters[m[2]]!).pitch;
}
