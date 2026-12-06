import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

const _upper = GeneratorRole(id: 'upper', clef: Clef.treble, comfortable: PitchRange(60, 72));
const _lower = GeneratorRole(id: 'lower', clef: Clef.bass, staff: 1, comfortable: PitchRange(36, 60));

List<(int, int, int)> _events(Score s) => [for (final n in s.parts.single.notes) (n.pitch, n.start, n.duration)];

void main() {
  group('Mastery', () {
    final t0 = DateTime.utc(2026, 1, 1);

    test('results move the score towards themselves', () {
      final a = Mastery.update(null, 1, t0);
      expect(a.score, closeTo(0.35, 1e-9));
      final b = Mastery.update(a, 1, t0);
      expect(b.score, closeTo(0.35 + 0.35 * 0.65, 1e-9));
      final c = Mastery.update(b, 0, t0);
      expect(c.score, lessThan(b.score));
    });

    test('mastery decays with a 21 day half life', () {
      final m = SkillMastery(0.8, _epoch);
      expect(Mastery.current(m, _epoch), closeTo(0.8, 1e-9));
      expect(Mastery.current(m, _epoch.add(const Duration(days: 21))), closeTo(0.4, 1e-9));
      expect(Mastery.current(m, _epoch.add(const Duration(days: 42))), closeTo(0.2, 1e-9));
      final later = Mastery.update(m, 0.4, _epoch.add(const Duration(days: 21)));
      expect(later.score, closeTo(0.4, 1e-9));
    });

    test('SkillMastery JSON round trip', () {
      final m = SkillMastery(0.5, t0);
      expect(SkillMastery.fromJson(m.toJson()), m);
    });
  });

  group('ExerciseGenerator', () {
    const gen = ExerciseGenerator();
    const weak = {'note:E4': 0.9, 'interval:fifth': 0.7, 'rhythm:eighths': 0.6, 'chord:F': 0.5, 'role:upper': 0.4};

    test('is deterministic for a seed and varies with it', () {
      final a = gen.generate(weak, _upper, 4, 42);
      final b = gen.generate(weak, _upper, 4, 42);
      expect(_events(a), _events(b));
      final others = {for (var s = 0; s < 10; s++) _events(gen.generate(weak, _upper, 4, s)).toString()};
      expect(others.length, greaterThan(1));
    });

    test('stays inside the comfortable range and the clef', () {
      for (var seed = 0; seed < 50; seed++) {
        for (final role in [_upper, _lower]) {
          final s = gen.generate(weak, role, 4, seed);
          final clef = ExerciseGenerator.clefRange(role.clef);
          for (final n in s.parts.single.notes) {
            expect(role.comfortable.contains(n.pitch), isTrue, reason: 'seed $seed $n');
            expect(clef.contains(n.pitch), isTrue, reason: 'seed $seed $n');
            expect(n.role, role.id);
            expect(n.staff, role.staff);
          }
        }
      }
    });

    test('practises the weak skills', () {
      for (var seed = 0; seed < 20; seed++) {
        final s = gen.generate(weak, _upper, 4, seed);
        final notes = s.parts.single.notes;
        expect(notes.map((n) => n.pitch), contains(64), reason: 'seed $seed');
        expect(notes.map((n) => n.duration), contains(240), reason: 'seed $seed');
        final byStart = <int, Set<int>>{};
        for (final n in notes) {
          (byStart[n.start] ??= {}).add(n.pitch % 12);
        }
        expect(byStart.values, contains(equals({5, 9, 0})), reason: 'seed $seed');
        final melody = [
          for (final n in notes)
            if (byStart[n.start]!.length == 1) n.pitch,
        ];
        final steps = [for (var i = 1; i < melody.length; i++) (melody[i] - melody[i - 1]).abs()];
        expect(steps.any((d) => d == 6 || d == 7), isTrue, reason: 'seed $seed $melody');
      }
    });

    test('builds both layers with one measure per bar', () {
      final s = gen.generate(const {}, _lower, 3, 1);
      expect(s.measures, hasLength(3));
      expect(s.parts.single.staves, hasLength(2));
      expect(s.parts.single.staves[1].clef, Clef.bass);
      expect(s.parts.single.notes, isNotEmpty);
    });
  });

  group('Workout', () {
    final now = DateTime.utc(2026, 6, 1);
    final mastery = {
      'note:C4': SkillMastery(0.9, now),
      'note:G4': SkillMastery(0.2, now),
      'interval:third': SkillMastery(0.4, now),
      'rhythm:eighths': SkillMastery(0.1, now),
      'chord:C': SkillMastery(0.6, now),
      'role:lower': SkillMastery(0.3, now),
      'role:upper': SkillMastery(0.8, now),
    };

    test('three drills on the weakest skills plus one known song, deterministic', () {
      final plan = Workout.plan(mastery, const ['ode', 'minuet', 'march'], 5, now);
      expect(plan.drills, hasLength(3));
      expect(plan.drills.first.skills.keys.first, 'rhythm:eighths');
      expect(plan.drills[1].skills.keys.first, 'note:G4');
      expect(plan.drills.first.role, 'lower');
      expect(plan.drills[1].role, 'upper');
      expect(const ['ode', 'minuet', 'march'], contains(plan.songId));
      final again = Workout.plan(mastery, const ['march', 'ode', 'minuet'], 5, now);
      expect(again.songId, plan.songId);
      expect([for (final d in again.drills) d.seed], [for (final d in plan.drills) d.seed]);
    });

    test('no known song yet gives drills only', () {
      final plan = Workout.plan(const {}, const [], 1, now);
      expect(plan.drills, hasLength(3));
      expect(plan.songId, isNull);
    });
  });
}

final _epoch = DateTime.utc(2026, 1, 1);
