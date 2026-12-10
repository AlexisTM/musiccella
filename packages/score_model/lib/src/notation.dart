import 'performance.dart';
import 'pitch.dart';
import 'time.dart';

typedef NoteHeadId = int;

enum NoteValue {
  breve(8),
  whole(4),
  half(2),
  quarter(1),
  eighth(0.5),
  sixteenth(0.25),
  thirtySecond(0.125),
  sixtyFourth(0.0625),
  hundredTwentyEighth(0.03125),
  twoHundredFiftySixth(0.015625),
  fiveHundredTwelfth(0.0078125),
  thousandTwentyFourth(0.00390625);

  const NoteValue(this.quarters);
  final double quarters;

  bool get hasStem => index >= NoteValue.half.index;
  bool get isFilled => index >= NoteValue.quarter.index;

  /// Number of flags or beams.
  int get beams => index <= NoteValue.quarter.index ? 0 : index - NoteValue.quarter.index;
}

class TupletRatio {
  const TupletRatio(this.actual, this.normal);

  /// `actual` notes in the time of `normal`, e.g. 3:2 for triplets.
  final int actual;
  final int normal;

  static const triplet = TupletRatio(3, 2);

  Map<String, Object?> toJson() => {'actual': actual, 'normal': normal};
  factory TupletRatio.fromJson(Map<String, Object?> j) => TupletRatio(j['actual'] as int, j['normal'] as int);

  @override
  bool operator ==(Object other) => other is TupletRatio && other.actual == actual && other.normal == normal;

  @override
  int get hashCode => Object.hash(actual, normal);

  @override
  String toString() => '$actual:$normal';
}

class NotatedDuration {
  const NotatedDuration(this.value, {this.dots = 0, this.tuplet});

  final NoteValue value;
  final int dots;
  final TupletRatio? tuplet;

  double get quarters {
    var q = value.quarters;
    var add = q;
    for (var i = 0; i < dots; i++) {
      add /= 2;
      q += add;
    }
    if (tuplet != null) q = q * tuplet!.normal / tuplet!.actual;
    return q;
  }

  Tick ticks(int ticksPerQuarter) => (quarters * ticksPerQuarter).round();

  Map<String, Object?> toJson() => {
    'value': value.name,
    if (dots != 0) 'dots': dots,
    if (tuplet != null) 'tuplet': tuplet!.toJson(),
  };

  factory NotatedDuration.fromJson(Map<String, Object?> j) => NotatedDuration(
    NoteValue.values.byName(j['value'] as String),
    dots: j['dots'] as int? ?? 0,
    tuplet: j['tuplet'] == null ? null : TupletRatio.fromJson(j['tuplet'] as Map<String, Object?>),
  );

  @override
  bool operator ==(Object other) =>
      other is NotatedDuration && other.value == value && other.dots == dots && other.tuplet == tuplet;

  @override
  int get hashCode => Object.hash(value, dots, tuplet);

  @override
  String toString() => '${value.name}${'.' * dots}${tuplet == null ? '' : '($tuplet)'}';
}

enum TieRole { none, start, stop, both }

enum BeamRole { none, begin, middle, end }

enum TupletPosition { start, middle, stop, only }

class TupletRef {
  const TupletRef(this.group, this.ratio, this.position, {this.showNumber = true});

  /// Shared by all elements of one tuplet within a voice.
  final int group;
  final TupletRatio ratio;
  final TupletPosition position;
  final bool showNumber;

  Map<String, Object?> toJson() => {
    'group': group,
    'ratio': ratio.toJson(),
    'position': position.name,
    if (!showNumber) 'showNumber': false,
  };

  factory TupletRef.fromJson(Map<String, Object?> j) => TupletRef(
    j['group'] as int,
    TupletRatio.fromJson(j['ratio'] as Map<String, Object?>),
    TupletPosition.values.byName(j['position'] as String),
    showNumber: j['showNumber'] as bool? ?? true,
  );

  @override
  bool operator ==(Object other) =>
      other is TupletRef &&
      other.group == group &&
      other.ratio == ratio &&
      other.position == position &&
      other.showNumber == showNumber;

  @override
  int get hashCode => Object.hash(group, ratio, position, showNumber);
}

enum Articulation { staccato, staccatissimo, tenuto, accent, marcato, fermata }

enum Ornament { trill, mordent, invertedMordent, turn, invertedTurn }

enum StemDirection { up, down }

class NoteHead {
  const NoteHead({required this.id, required this.spelling, this.tie = TieRole.none, this.finger});

  final NoteHeadId id;
  final Spelling spelling;
  final TieRole tie;
  final int? finger;

  bool get tiedForward => tie == TieRole.start || tie == TieRole.both;
  bool get tiedBackward => tie == TieRole.stop || tie == TieRole.both;

  NoteHead copyWith({NoteHeadId? id, Spelling? spelling, TieRole? tie, int? finger}) => NoteHead(
    id: id ?? this.id,
    spelling: spelling ?? this.spelling,
    tie: tie ?? this.tie,
    finger: finger ?? this.finger,
  );

  @override
  bool operator ==(Object other) =>
      other is NoteHead && other.id == id && other.spelling == spelling && other.tie == tie && other.finger == finger;

  @override
  int get hashCode => Object.hash(id, spelling, tie, finger);
}

/// A notated chord or rest. `offset` is the position inside the measure.
/// Where a syllable sits in its word.
enum Syllabic { single, begin, middle, end }

/// One syllable sung on a chord, in [verse] (1 for the first).
class Lyric {
  const Lyric(this.text, {this.verse = 1, this.syllabic = Syllabic.single, this.extend = false});
  final String text;
  final int verse;
  final Syllabic syllabic;

  /// Held over the following notes (an underscore line).
  final bool extend;

  Map<String, Object?> toJson() => {
    't': text,
    if (verse != 1) 'v': verse,
    if (syllabic != Syllabic.single) 's': syllabic.name,
    if (extend) 'x': true,
  };

  factory Lyric.fromJson(Map<String, Object?> j) => Lyric(
    j['t'] as String,
    verse: j['v'] as int? ?? 1,
    syllabic: j['s'] == null ? Syllabic.single : Syllabic.values.byName(j['s'] as String),
    extend: j['x'] as bool? ?? false,
  );

  @override
  bool operator ==(Object other) =>
      other is Lyric &&
      other.text == text &&
      other.verse == verse &&
      other.syllabic == syllabic &&
      other.extend == extend;

  @override
  int get hashCode => Object.hash(text, verse, syllabic, extend);

  @override
  String toString() => 'Lyric($verse: $text ${syllabic.name}${extend ? ' _' : ''})';
}

sealed class Element {
  const Element({required this.offset, required this.duration});

  final Tick offset;
  final NotatedDuration duration;

  /// Ticks taken on the written timeline. Grace notes take none.
  Tick ticks(int ticksPerQuarter);
}

class Chord extends Element {
  const Chord({
    required super.offset,
    required super.duration,
    required this.heads,
    this.grace = false,
    this.graceSlash = false,
    this.articulations = const {},
    this.ornament,
    this.beam = BeamRole.none,
    this.tuplet,
    this.stem,
    this.lyrics = const [],
  });

  /// Sorted low to high.
  final List<NoteHead> heads;
  final bool grace;

  /// Slashed grace note (acciaccatura): played as short as possible.
  final bool graceSlash;
  final Set<Articulation> articulations;
  final Ornament? ornament;
  final BeamRole beam;
  final TupletRef? tuplet;
  final StemDirection? stem;

  /// Syllables sung on this chord, one per verse at most.
  final List<Lyric> lyrics;

  @override
  Tick ticks(int ticksPerQuarter) => grace ? 0 : duration.ticks(ticksPerQuarter);

  Chord copyWith({
    Tick? offset,
    NotatedDuration? duration,
    List<NoteHead>? heads,
    bool? grace,
    bool? graceSlash,
    Set<Articulation>? articulations,
    Ornament? ornament,
    BeamRole? beam,
    TupletRef? tuplet,
    StemDirection? stem,
    List<Lyric>? lyrics,
  }) => Chord(
    offset: offset ?? this.offset,
    duration: duration ?? this.duration,
    heads: heads ?? this.heads,
    grace: grace ?? this.grace,
    graceSlash: graceSlash ?? this.graceSlash,
    articulations: articulations ?? this.articulations,
    ornament: ornament ?? this.ornament,
    beam: beam ?? this.beam,
    tuplet: tuplet ?? this.tuplet,
    stem: stem ?? this.stem,
    lyrics: lyrics ?? this.lyrics,
  );
}

class Rest extends Element {
  const Rest({
    required super.offset,
    required super.duration,
    this.wholeMeasure = false,
    this.hidden = false,
    this.tuplet,
  });

  final bool wholeMeasure;

  /// Placeholder rest in a secondary voice, not drawn.
  final bool hidden;
  final TupletRef? tuplet;

  @override
  Tick ticks(int ticksPerQuarter) => duration.ticks(ticksPerQuarter);
}

enum ClefSign { g, f, c, percussion }

class Clef {
  const Clef(this.sign, this.line, [this.octaveChange = 0]);

  final ClefSign sign;

  /// Staff line of the clef reference, 1 = bottom line.
  final int line;
  final int octaveChange;

  static const treble = Clef(ClefSign.g, 2);
  static const bass = Clef(ClefSign.f, 4);
  static const alto = Clef(ClefSign.c, 3);
  static const tenor = Clef(ClefSign.c, 4);
  static const treble8vb = Clef(ClefSign.g, 2, -1);

  /// Diatonic index (see [Spelling.diatonicIndex]) of the bottom staff line.
  int get bottomLineDiatonic {
    final ref = switch (sign) {
      ClefSign.g => 4 * 7 + Step.g.index,
      ClefSign.f => 3 * 7 + Step.f.index,
      ClefSign.c || ClefSign.percussion => 4 * 7 + Step.c.index,
    };
    return ref - (line - 1) * 2 + octaveChange * 7;
  }

  Map<String, Object?> toJson() => {'sign': sign.name, 'line': line, if (octaveChange != 0) 'octave': octaveChange};
  factory Clef.fromJson(Map<String, Object?> j) =>
      Clef(ClefSign.values.byName(j['sign'] as String), j['line'] as int, j['octave'] as int? ?? 0);

  @override
  bool operator ==(Object other) =>
      other is Clef && other.sign == sign && other.line == line && other.octaveChange == octaveChange;

  @override
  int get hashCode => Object.hash(sign, line, octaveChange);

  @override
  String toString() => 'Clef(${sign.name}$line${octaveChange == 0 ? '' : '$octaveChange'})';
}

class ClefChange {
  const ClefChange(this.offset, this.clef);

  /// Position inside the measure.
  final Tick offset;
  final Clef clef;

  @override
  bool operator ==(Object other) => other is ClefChange && other.offset == offset && other.clef == clef;

  @override
  int get hashCode => Object.hash(offset, clef);
}

class Voice {
  const Voice(this.number, this.elements);

  final int number;

  /// Ordered by offset.
  final List<Element> elements;
}

class StaffMeasure {
  const StaffMeasure({required this.index, this.voices = const [], this.clefChanges = const []});

  /// Index into [Score.measures].
  final int index;
  final List<Voice> voices;
  final List<ClefChange> clefChanges;
}

enum DirectionKind { dynamic, pedal, text, tempoMark }

enum PedalMark { start, stop, change }

class Direction {
  const Direction({
    required this.at,
    required this.kind,
    this.text,
    this.pedal,
    this.pedalKind = ControlKind.sustain,
    this.bpm,
    this.beatUnit,
  });

  /// Written-timeline tick.
  final Tick at;
  final DirectionKind kind;

  /// Dynamic mark (`p`, `mf`, ...), free text, or tempo words.
  final String? text;
  final PedalMark? pedal;

  /// Which pedal a [DirectionKind.pedal] mark is for.
  final ControlKind pedalKind;
  final double? bpm;
  final NotatedDuration? beatUnit;
}

class Staff {
  const Staff({
    required this.index,
    required this.clef,
    required this.measures,
    this.directions = const [],
    this.lines = 5,
  });

  final int index;

  /// Clef at the start of the piece.
  final Clef clef;
  final List<StaffMeasure> measures;
  final List<Direction> directions;
  final int lines;
}

/// One written measure, shared by all parts.
class MeasureInfo {
  const MeasureInfo({
    required this.index,
    required this.start,
    required this.length,
    String? number,
    this.time,
    this.key,
    this.implicit = false,
  }) : number = number ?? '${index + 1}';

  final int index;
  final String number;

  /// Written-timeline start tick.
  final Tick start;
  final Tick length;

  /// Set when the time signature changes here (and on measure 0).
  final TimeSignature? time;

  /// Set when the key changes here (and on measure 0).
  final KeySignature? key;

  /// Pickup or otherwise incomplete measure.
  final bool implicit;

  Tick get end => start + length;
}
