import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../curriculum/names.dart';
import '../curriculum/course.dart';
import '../session/play_request.dart';
import '../state/providers.dart';
import 'player_screen.dart';

const stepIcons = {
  StepKind.intro: Icons.waving_hand,
  StepKind.discover: Icons.search,
  StepKind.drill: Icons.fitness_center,
  StepKind.song: Icons.music_note,
  StepKind.rhythm: Icons.av_timer,
  StepKind.ear: Icons.hearing,
};

class LessonScreen extends ConsumerWidget {
  const LessonScreen({super.key, required this.lessonId});
  final String lessonId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lesson = ref.watch(lessonProvider(lessonId));
    final stars = ref.watch(lessonStarsProvider).value ?? const {};
    return Scaffold(
      appBar: AppBar(title: Text(lesson.value?.title ?? 'Lesson')),
      body: lesson.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (l) {
          final firstOpen = List.generate(
            l.steps.length,
            (i) => i,
          ).firstWhere((i) => (stars['${l.id}#$i'] ?? 0) == 0, orElse: () => 0);
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              if (l.summary.isNotEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(l.summary)),
              for (final (i, s) in l.steps.indexed)
                Card(
                  child: ListTile(
                    autofocus: i == firstOpen,
                    leading: Icon(stepIcons[s.kind]),
                    title: Text(s.title.isEmpty ? s.kind.name : s.title),
                    subtitle: Text(stepKindName(s.kind.name)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var k = 0; k < 3; k++)
                          Icon(
                            k < (stars['${l.id}#$i'] ?? 0) ? Icons.star : Icons.star_border,
                            color: Colors.amber,
                            size: 20,
                          ),
                      ],
                    ),
                    onTap: () => Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => PlayerScreen(request: LessonStepRequest(l, i)))),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
