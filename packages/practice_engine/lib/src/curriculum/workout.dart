import 'dart:math' as math;

import 'package:score_model/score_model.dart';

import 'mastery.dart';

/// What to generate for one drill. The app maps [role] to a `GeneratorRole`
/// and calls `ExerciseGenerator.generate(skills, role, bars, seed)`.
class WorkoutDrill {
  const WorkoutDrill({required this.skills, this.role, this.bars = 4, required this.seed});

  /// Skill tag to weakness, 0..1.
  final Map<String, double> skills;

  /// Cycles through the weak `role:` tags, weakest first; null when no role is weak.
  final RoleId? role;
  final int bars;
  final int seed;
}

class WorkoutPlan {
  const WorkoutPlan({required this.drills, required this.songId});

  final List<WorkoutDrill> drills;

  /// A known song to finish with, null when none is known yet.
  final String? songId;
}

/// The 5 minute workout: three drills on the weakest skills plus one known song.
abstract final class Workout {
  static const drillCount = 3;
  static const skillsPerDrill = 3;

  static WorkoutPlan plan(Map<String, SkillMastery> mastery, List<String> knownSongIds, int seed, DateTime now) {
    final weakness = {for (final e in mastery.entries) e.key: 1 - Mastery.current(e.value, now)};
    int byWeakness(String a, String b) {
      final c = weakness[b]!.compareTo(weakness[a]!);
      return c != 0 ? c : a.compareTo(b);
    }

    final roles = weakness.keys.where((k) => k.startsWith('role:') && weakness[k]! > 0).toList()..sort(byWeakness);
    final content = weakness.keys.where((k) => !k.startsWith('role:')).toList()..sort(byWeakness);
    final drills = <WorkoutDrill>[];
    for (var i = 0; i < drillCount; i++) {
      final picked = <String, double>{
        for (var k = 0; k < skillsPerDrill; k++)
          if (i + k * drillCount < content.length) content[i + k * drillCount]: weakness[content[i + k * drillCount]]!,
      };
      drills.add(
        WorkoutDrill(
          skills: picked,
          role: roles.isEmpty ? null : roles[i % roles.length].substring('role:'.length),
          seed: (seed * 31 + i) & 0x7fffffff,
        ),
      );
    }
    final songs = knownSongIds.toList()..sort();
    final songId = songs.isEmpty ? null : songs[math.Random(seed).nextInt(songs.length)];
    return WorkoutPlan(drills: drills, songId: songId);
  }
}
