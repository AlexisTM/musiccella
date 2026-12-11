import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:practice_engine/practice_engine.dart';

import '../curriculum/course.dart';
import '../curriculum/names.dart';
import '../data/db.dart';
import '../state/providers.dart';

class ProgressScreen extends ConsumerWidget {
  const ProgressScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final sessions = ref.watch(recentSessionsProvider).value ?? const [];
    final mastery = ref.watch(masteryProvider).value ?? const {};
    final stars = ref.watch(lessonStarsProvider).value ?? const {};
    final lessons = {
      for (final c in ref.watch(coursesProvider).value ?? const <Course>[])
        ...?ref.watch(courseLessonsForProvider(c.id)).value,
    };
    final pieces = <String, String>{for (final p in ref.watch(piecesProvider).value ?? const <Piece>[]) p.id: p.title};
    final now = DateTime.now();
    final skills = mastery.entries.toList()
      ..sort((a, b) => Mastery.current(a.value, now).compareTo(Mastery.current(b.value, now)));
    final totalStars = stars.values.fold<int>(0, (a, b) => a + b);
    final practised = sessions.fold<int>(0, (a, s) => a + s.durationMs) ~/ 60000;

    return Scaffold(
      appBar: AppBar(title: const Text('Progress')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _Stat(label: 'Stars', value: '$totalStars', icon: Icons.star),
              _Stat(label: 'Recent sessions', value: '${sessions.length}', icon: Icons.history),
              _Stat(label: 'Minutes', value: '$practised', icon: Icons.timer),
            ],
          ),
          const SizedBox(height: 24),
          Text('Skills, weakest first', style: theme.textTheme.titleMedium),
          if (skills.isEmpty)
            const Padding(padding: EdgeInsets.all(8), child: Text('Play a lesson to see your skills here.')),
          for (final e in skills)
            Focus(
              child: ListTile(
                dense: true,
                title: Text(skillName(e.key)),
                subtitle: LinearProgressIndicator(value: Mastery.current(e.value, now)),
                trailing: Text('${(Mastery.current(e.value, now) * 100).round()}%'),
              ),
            ),
          const SizedBox(height: 24),
          Text('Recent sessions', style: theme.textTheme.titleMedium),
          for (final s in sessions)
            ListTile(
              dense: true,
              leading: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < 3; i++)
                    Icon(i < s.stars ? Icons.star : Icons.star_border, size: 18, color: Colors.amber),
                ],
              ),
              title: Text(lessons[s.lessonId]?.title ?? pieces[s.pieceId] ?? 'Drill'),
              subtitle: Text(
                '${modeName(s.mode)}, ${(s.tempoScale * 100).round()}% tempo, '
                '${s.startedAt.toLocal().toString().substring(0, 16)}',
              ),
              trailing: Text('${(s.accuracy * 100).round()}%'),
            ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.icon});
  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value, style: Theme.of(context).textTheme.headlineSmall),
              Text(label),
            ],
          ),
        ],
      ),
    ),
  );
}
