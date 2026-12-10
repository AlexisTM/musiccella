import 'package:score_model/score_model.dart';

int gcd(int a, int b) {
  a = a.abs();
  b = b.abs();
  while (b != 0) {
    final t = a % b;
    a = b;
    b = t;
  }
  return a;
}

int lcm(int a, int b) {
  if (a == 0) return b.abs();
  if (b == 0) return a.abs();
  return (a ~/ gcd(a, b) * b).abs();
}

/// Exact rational number, used for durations in quarter notes before a tick
/// base is chosen.
class Frac implements Comparable<Frac> {
  factory Frac(int num, [int den = 1]) {
    if (den == 0) throw ArgumentError('Zero denominator');
    if (den < 0) {
      num = -num;
      den = -den;
    }
    final g = gcd(num, den);
    if (g == 0) return zero;
    return Frac._(num ~/ g, den ~/ g);
  }

  const Frac._(this.num, this.den);

  static const zero = Frac._(0, 1);
  static const one = Frac._(1, 1);

  final int num;
  final int den;

  bool get isZero => num == 0;
  bool get isNegative => num < 0;
  bool get isPositive => num > 0;

  Frac operator +(Frac o) => Frac(num * o.den + o.num * den, den * o.den);
  Frac operator -(Frac o) => Frac(num * o.den - o.num * den, den * o.den);
  Frac operator *(Frac o) => Frac(num * o.num, den * o.den);
  Frac operator /(Frac o) => Frac(num * o.den, den * o.num);
  Frac operator -() => Frac._(-num, den);

  Frac abs() => num < 0 ? Frac._(-num, den) : this;

  Frac scale(int n, [int d = 1]) => Frac(num * n, den * d);

  bool operator <(Frac o) => compareTo(o) < 0;
  bool operator <=(Frac o) => compareTo(o) <= 0;
  bool operator >(Frac o) => compareTo(o) > 0;
  bool operator >=(Frac o) => compareTo(o) >= 0;

  @override
  int compareTo(Frac o) => (num * o.den).compareTo(o.num * den);

  double toDouble() => num / den;

  /// Ticks at [ppq] ticks per quarter, rounded to the nearest tick.
  int ticks(int ppq) {
    final n = num * ppq;
    if (n % den == 0) return n ~/ den;
    return (n / den).round();
  }

  static Frac max(Frac a, Frac b) => a >= b ? a : b;
  static Frac min(Frac a, Frac b) => a <= b ? a : b;

  @override
  bool operator ==(Object other) => other is Frac && other.num == num && other.den == den;

  @override
  int get hashCode => Object.hash(num, den);

  @override
  String toString() => den == 1 ? '$num' : '$num/$den';
}

Frac quartersOf(NoteValue v) => switch (v) {
  NoteValue.breve => Frac(8),
  NoteValue.whole => Frac(4),
  NoteValue.half => Frac(2),
  NoteValue.quarter => Frac.one,
  NoteValue.eighth => Frac(1, 2),
  NoteValue.sixteenth => Frac(1, 4),
  NoteValue.thirtySecond => Frac(1, 8),
  NoteValue.sixtyFourth => Frac(1, 16),
  NoteValue.hundredTwentyEighth => Frac(1, 32),
  NoteValue.twoHundredFiftySixth => Frac(1, 64),
  NoteValue.fiveHundredTwelfth => Frac(1, 128),
  NoteValue.thousandTwentyFourth => Frac(1, 256),
};

/// Exact length of a notated duration in quarters.
Frac notatedQuarters(NotatedDuration d) {
  final base = quartersOf(d.value);
  var q = base;
  var add = base;
  for (var i = 0; i < d.dots; i++) {
    add = add.scale(1, 2);
    q = q + add;
  }
  final t = d.tuplet;
  if (t != null) q = q.scale(t.normal, t.actual);
  return q;
}

/// Single notated value (with up to two dots) of exactly [q] quarters.
NotatedDuration? exactNotated(Frac q, {TupletRatio? tuplet}) {
  final plain = tuplet == null ? q : q.scale(tuplet.actual, tuplet.normal);
  for (final v in NoteValue.values) {
    for (var dots = 0; dots <= 2; dots++) {
      final d = NotatedDuration(v, dots: dots);
      if (notatedQuarters(d) == plain) return NotatedDuration(v, dots: dots, tuplet: tuplet);
    }
  }
  return null;
}

/// Splits a length into written values, longest first.
List<NotatedDuration> splitQuarters(Frac q, {TupletRatio? tuplet}) {
  final out = <NotatedDuration>[];
  var rest = tuplet == null ? q : q.scale(tuplet.actual, tuplet.normal);
  while (rest.isPositive) {
    NotatedDuration? best;
    Frac? bestQ;
    for (final v in NoteValue.values) {
      for (var dots = 2; dots >= 0; dots--) {
        final d = NotatedDuration(v, dots: dots);
        final dq = notatedQuarters(d);
        if (dq <= rest && (bestQ == null || dq > bestQ)) {
          best = d;
          bestQ = dq;
        }
      }
    }
    if (best == null) break;
    out.add(NotatedDuration(best.value, dots: best.dots, tuplet: tuplet));
    rest = rest - bestQ!;
  }
  return out;
}

/// [ticks] as written values that add up exactly: plain ones when they can, else
/// triplets (a gap of two thirds of a beat, say), else plain ones for what fits.
List<NotatedDuration> exactValues(int ticks, int ppq) {
  int sum(List<NotatedDuration> ds) => ds.fold(0, (s, d) => s + d.ticks(ppq));
  final plain = splitTicks(ticks, ppq);
  if (sum(plain) == ticks) return plain;
  final triplets = splitQuarters(Frac(ticks, ppq), tuplet: TupletRatio.triplet);
  return sum(triplets) == ticks ? triplets : plain;
}

const noteValueNames = {
  'breve': NoteValue.breve,
  'whole': NoteValue.whole,
  'half': NoteValue.half,
  'quarter': NoteValue.quarter,
  'eighth': NoteValue.eighth,
  '16th': NoteValue.sixteenth,
  '32nd': NoteValue.thirtySecond,
  '64th': NoteValue.sixtyFourth,
  '128th': NoteValue.hundredTwentyEighth,
  '256th': NoteValue.twoHundredFiftySixth,
  '512th': NoteValue.fiveHundredTwelfth,
  '1024th': NoteValue.thousandTwentyFourth,
};
