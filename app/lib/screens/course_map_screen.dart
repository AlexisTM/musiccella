import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/providers.dart';
import 'lesson_screen.dart';

class CourseMapScreen extends ConsumerWidget {
  const CourseMapScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final course = ref.watch(courseProvider);
    final stars = ref.watch(lessonStarsProvider).value ?? const {};
    return Scaffold(
      appBar: AppBar(title: Text(course.value?.title ?? 'Course')),
      body: course.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (c) => ListView(
          padding: const EdgeInsets.all(12),
          children: [
            for (final (ui, unit) in c.units.indexed) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
                child: Text('${ui + 1}. ${unit.title}', style: Theme.of(context).textTheme.titleMedium),
              ),
              for (final (li, id) in unit.lessonIds.indexed)
                _LessonRow(lessonId: id, stars: stars, autofocus: ui == 0 && li == 0),
            ],
          ],
        ),
      ),
    );
  }
}

class _LessonRow extends ConsumerWidget {
  const _LessonRow({required this.lessonId, required this.stars, this.autofocus = false});
  final String lessonId;
  final Map<String, int> stars;
  final bool autofocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lesson = ref.watch(lessonProvider(lessonId));
    return lesson.when(
      loading: () => const ListTile(title: LinearProgressIndicator()),
      error: (e, _) => ListTile(title: Text(lessonId), subtitle: Text('$e')),
      data: (l) {
        var earned = 0;
        for (var i = 0; i < l.steps.length; i++) {
          earned += stars['${l.id}#$i'] ?? 0;
        }
        final possible = l.steps.length * 3;
        return Card(
          child: ListTile(
            autofocus: autofocus,
            title: Text(l.title),
            subtitle: Text(l.summary, maxLines: 2, overflow: TextOverflow.ellipsis),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.star, color: Colors.amber),
                Text(' $earned / $possible'),
              ],
            ),
            onTap: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LessonScreen(lessonId: l.id))),
          ),
        );
      },
    );
  }
}
