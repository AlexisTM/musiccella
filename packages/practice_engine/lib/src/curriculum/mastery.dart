import 'dart:math' as math;

class SkillMastery {
  const SkillMastery(this.score, this.updated);

  /// 0..1 at [updated], before decay.
  final double score;
  final DateTime updated;

  Map<String, Object?> toJson() => {'score': score, 'updated': updated.toIso8601String()};

  factory SkillMastery.fromJson(Map<String, Object?> j) =>
      SkillMastery((j['score'] as num).toDouble(), DateTime.parse(j['updated'] as String));

  @override
  bool operator ==(Object other) => other is SkillMastery && other.score == score && other.updated == updated;

  @override
  int get hashCode => Object.hash(score, updated);

  @override
  String toString() => 'SkillMastery($score @$updated)';
}

/// Share of mastery kept after [elapsed] without practice.
double _retention(Duration elapsed) {
  const halfLifeDays = 21.0;
  final days = elapsed.inSeconds / Duration.secondsPerDay;
  return days <= 0 ? 1 : math.pow(0.5, days / halfLifeDays).toDouble();
}

abstract final class Mastery {
  /// How far one result moves the score towards itself.
  static const learningRate = 0.35;

  static SkillMastery update(SkillMastery? old, double result, DateTime now) {
    final r = result.clamp(0.0, 1.0);
    final before = old == null ? 0.0 : current(old, now);
    return SkillMastery(before + learningRate * (r - before), now);
  }

  static double current(SkillMastery m, DateTime now) =>
      (m.score * _retention(now.difference(m.updated))).clamp(0.0, 1.0);
}
