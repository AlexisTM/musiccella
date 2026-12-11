typedef Tick = int;

class TickRange {
  const TickRange(this.start, this.end) : assert(start <= end);

  final Tick start;

  /// Exclusive.
  final Tick end;

  int get length => end - start;
  bool contains(Tick t) => t >= start && t < end;
  bool overlaps(Tick s, Tick e) => s < end && e > start;

  Map<String, Object?> toJson() => {'start': start, 'end': end};
  factory TickRange.fromJson(Map<String, Object?> j) => TickRange(j['start'] as int, j['end'] as int);

  @override
  bool operator ==(Object other) => other is TickRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'TickRange($start..$end)';
}

class TimeSignature {
  const TimeSignature(this.beats, this.beatType);

  final int beats;
  final int beatType;

  static const common = TimeSignature(4, 4);

  Tick measureTicks(int ticksPerQuarter) => beats * ticksPerQuarter * 4 ~/ beatType;

  /// Ticks of the counted beat: dotted quarter in 6/8, 9/8, 12/8.
  Tick beatTicks(int ticksPerQuarter) {
    final unit = ticksPerQuarter * 4 ~/ beatType;
    return isCompound ? unit * 3 : unit;
  }

  bool get isCompound => beatType >= 8 && beats % 3 == 0 && beats > 3;

  int get countedBeats => isCompound ? beats ~/ 3 : beats;

  Map<String, Object?> toJson() => {'beats': beats, 'beatType': beatType};
  factory TimeSignature.fromJson(Map<String, Object?> j) => TimeSignature(j['beats'] as int, j['beatType'] as int);

  @override
  bool operator ==(Object other) => other is TimeSignature && other.beats == beats && other.beatType == beatType;

  @override
  int get hashCode => Object.hash(beats, beatType);

  @override
  String toString() => '$beats/$beatType';
}

enum KeyMode { major, minor }

class KeySignature {
  const KeySignature(this.fifths, [this.mode = KeyMode.major]);

  /// Sharps when positive, flats when negative.
  final int fifths;
  final KeyMode mode;

  static const cMajor = KeySignature(0);

  /// Pitch class of the tonic.
  int get tonic {
    final major = (fifths * 7) % 12;
    return mode == KeyMode.major ? major : (major + 9) % 12;
  }

  Map<String, Object?> toJson() => {'fifths': fifths, 'mode': mode.name};
  factory KeySignature.fromJson(Map<String, Object?> j) =>
      KeySignature(j['fifths'] as int, KeyMode.values.byName(j['mode'] as String));

  @override
  bool operator ==(Object other) => other is KeySignature && other.fifths == fifths && other.mode == mode;

  @override
  int get hashCode => Object.hash(fifths, mode);

  @override
  String toString() => 'Key($fifths ${mode.name})';
}

class TempoChange {
  const TempoChange(this.at, this.microsPerQuarter) : assert(microsPerQuarter > 0, 'microsPerQuarter must be positive');

  final Tick at;
  final int microsPerQuarter;

  double get bpm => 60000000 / microsPerQuarter;

  factory TempoChange.bpm(Tick at, double bpm) {
    if (!(bpm > 0) || !bpm.isFinite) throw ArgumentError.value(bpm, 'bpm', 'must be positive and finite');
    return TempoChange(at, (60000000 / bpm).round());
  }

  Map<String, Object?> toJson() => {'at': at, 'mpq': microsPerQuarter};
  factory TempoChange.fromJson(Map<String, Object?> j) {
    final mpq = j['mpq'] as int;
    if (mpq <= 0) throw FormatException('Tempo mpq must be positive', mpq);
    return TempoChange(j['at'] as int, mpq);
  }

  @override
  bool operator ==(Object other) =>
      other is TempoChange && other.at == at && other.microsPerQuarter == microsPerQuarter;

  @override
  int get hashCode => Object.hash(at, microsPerQuarter);
}

/// Tick <-> seconds conversion on the performance timeline. Session tempo
/// scaling is applied by the transport, never here.
class TempoMap {
  TempoMap(this.ticksPerQuarter, List<TempoChange> changes) : changes = _normalize(changes) {
    _startSeconds = List<double>.filled(this.changes.length, 0);
    for (var i = 1; i < this.changes.length; i++) {
      final prev = this.changes[i - 1];
      _startSeconds[i] =
          _startSeconds[i - 1] + (this.changes[i].at - prev.at) * prev.microsPerQuarter / 1e6 / ticksPerQuarter;
    }
  }

  factory TempoMap.constant(int ticksPerQuarter, double bpm) => TempoMap(ticksPerQuarter, [TempoChange.bpm(0, bpm)]);

  final int ticksPerQuarter;
  final List<TempoChange> changes;
  late final List<double> _startSeconds;

  static List<TempoChange> _normalize(List<TempoChange> input) {
    // Index tie-break: List.sort is not stable and the last change at a tick wins.
    final sorted = [for (var i = 0; i < input.length; i++) (i, input[i])]
      ..sort((a, b) => a.$2.at != b.$2.at ? a.$2.at.compareTo(b.$2.at) : a.$1 - b.$1);
    final out = <TempoChange>[];
    for (final (_, c) in sorted) {
      if (out.isNotEmpty && out.last.at == c.at) out.removeLast();
      if (out.isEmpty || out.last.microsPerQuarter != c.microsPerQuarter) out.add(c);
    }
    if (out.isEmpty || out.first.at != 0) {
      out.insert(0, TempoChange(0, out.isEmpty ? 500000 : out.first.microsPerQuarter));
    }
    return List.unmodifiable(out);
  }

  int _indexAtTick(num tick) {
    var lo = 0, hi = changes.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (changes[mid].at <= tick) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  TempoChange tempoAt(num tick) => changes[_indexAtTick(tick)];

  double bpmAt(num tick) => tempoAt(tick).bpm;

  double secondsAt(num tick) {
    final i = _indexAtTick(tick);
    final c = changes[i];
    return _startSeconds[i] + (tick - c.at) * c.microsPerQuarter / 1e6 / ticksPerQuarter;
  }

  /// Fractional tick at a time, so views can scroll smoothly between ticks.
  double tickAtSeconds(double seconds) {
    var lo = 0, hi = changes.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_startSeconds[mid] <= seconds) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    final c = changes[lo];
    return c.at + (seconds - _startSeconds[lo]) * 1e6 * ticksPerQuarter / c.microsPerQuarter;
  }

  Map<String, Object?> toJson() => {
    'ppq': ticksPerQuarter,
    'changes': [for (final c in changes) c.toJson()],
  };

  factory TempoMap.fromJson(Map<String, Object?> j) => TempoMap(j['ppq'] as int, [
    for (final c in j['changes'] as List) TempoChange.fromJson(c as Map<String, Object?>),
  ]);

  @override
  bool operator ==(Object other) =>
      other is TempoMap && other.ticksPerQuarter == ticksPerQuarter && _listEq(other.changes, changes);

  @override
  int get hashCode => Object.hash(ticksPerQuarter, Object.hashAll(changes));
}

bool _listEq<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
