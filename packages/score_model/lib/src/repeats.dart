import 'time.dart';

enum JumpTarget { none, fine, coda }

/// Repeat marks keyed by written measure index.
sealed class RepeatMark {
  const RepeatMark(this.measure);
  final int measure;
}

/// Forward repeat barline at the start of [measure].
class RepeatStart extends RepeatMark {
  const RepeatStart(super.measure);
}

/// Backward repeat barline at the end of [measure].
class RepeatEnd extends RepeatMark {
  const RepeatEnd(super.measure, {this.times = 2});

  /// Total number of passes through the section.
  final int times;
}

/// Ending bracket over [measure]..[lastMeasure], played on the listed passes.
class Volta extends RepeatMark {
  const Volta(super.measure, this.lastMeasure, this.passes);
  final int lastMeasure;
  final Set<int> passes;
}

class Segno extends RepeatMark {
  const Segno(super.measure);
}

/// The coda section starts at [measure].
class Coda extends RepeatMark {
  const Coda(super.measure);
}

/// Piece ends at the end of [measure] once a D.C./D.S. al fine was taken.
class Fine extends RepeatMark {
  const Fine(super.measure);
}

/// Jump to the coda at the end of [measure] once a D.C./D.S. al coda was taken.
class ToCoda extends RepeatMark {
  const ToCoda(super.measure);
}

/// D.C. at the end of [measure].
class DaCapo extends RepeatMark {
  const DaCapo(super.measure, {this.al = JumpTarget.none});
  final JumpTarget al;
}

/// D.S. at the end of [measure].
class DalSegno extends RepeatMark {
  const DalSegno(super.measure, {this.al = JumpTarget.none});
  final JumpTarget al;
}

class RepeatStructure {
  const RepeatStructure([this.marks = const []]);

  static const none = RepeatStructure();

  final List<RepeatMark> marks;

  bool get isEmpty => marks.isEmpty;

  Iterable<T> of<T extends RepeatMark>() => marks.whereType<T>();
}

/// A run of consecutive written measures played once, in order.
class PlaybackSegment {
  const PlaybackSegment({
    required this.firstMeasure,
    required this.lastMeasure,
    required this.pass,
    required this.performanceStart,
  });

  final int firstMeasure;

  /// Inclusive.
  final int lastMeasure;

  /// 1 for the first time through, 2 for the repeat, and so on.
  final int pass;

  /// Tick on the performance timeline where [firstMeasure] starts.
  final Tick performanceStart;

  Map<String, Object?> toJson() => {
    'first': firstMeasure,
    'last': lastMeasure,
    'pass': pass,
    'start': performanceStart,
  };

  factory PlaybackSegment.fromJson(Map<String, Object?> j) => PlaybackSegment(
    firstMeasure: j['first'] as int,
    lastMeasure: j['last'] as int,
    pass: j['pass'] as int,
    performanceStart: j['start'] as int,
  );

  @override
  bool operator ==(Object other) =>
      other is PlaybackSegment &&
      other.firstMeasure == firstMeasure &&
      other.lastMeasure == lastMeasure &&
      other.pass == pass &&
      other.performanceStart == performanceStart;

  @override
  int get hashCode => Object.hash(firstMeasure, lastMeasure, pass, performanceStart);

  @override
  String toString() => 'Segment($firstMeasure..$lastMeasure pass $pass @$performanceStart)';
}

/// One occurrence of a written measure on the unrolled timeline.
class UnrolledMeasure {
  const UnrolledMeasure({
    required this.measure,
    required this.pass,
    required this.performanceStart,
    required this.length,
  });

  final int measure;
  final int pass;
  final Tick performanceStart;
  final Tick length;

  Tick get performanceEnd => performanceStart + length;

  /// Performance-timeline offset added to a written tick inside this measure.
  Tick shift(Tick writtenMeasureStart) => performanceStart - writtenMeasureStart;
}

/// Measure order after unrolling repeats and jumps.
class PlaybackOrder {
  const PlaybackOrder(this.segments);

  final List<PlaybackSegment> segments;

  Map<String, Object?> toJson() => {
    'segments': [for (final s in segments) s.toJson()],
  };

  factory PlaybackOrder.fromJson(Map<String, Object?> j) =>
      PlaybackOrder([for (final s in j['segments'] as List) PlaybackSegment.fromJson(s as Map<String, Object?>)]);

  @override
  bool operator ==(Object other) {
    if (other is! PlaybackOrder || other.segments.length != segments.length) return false;
    for (var i = 0; i < segments.length; i++) {
      if (other.segments[i] != segments[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(segments);
}
