import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../curriculum/course.dart';
import '../state/providers.dart';
import '../state/services.dart';
import 'course_map_screen.dart';
import 'instrument_setup_screen.dart';
import 'lesson_screen.dart';
import 'library_screen.dart';
import 'progress_screen.dart';
import 'workout_screen.dart';

/// First lesson with a step that has never earned a star.
String? nextLessonId(Course course, Map<String, int> stars, Map<String, int> stepCounts) {
  for (final id in course.lessonIds) {
    final steps = stepCounts[id];
    if (steps == null) return id;
    for (var i = 0; i < steps; i++) {
      if ((stars['$id#$i'] ?? 0) == 0) return id;
    }
  }
  return course.lessonIds.isEmpty ? null : course.lessonIds.last;
}

final continueLessonProvider = FutureProvider<String?>((ref) async {
  final course = await ref.watch(courseProvider.future);
  final stars = ref.watch(lessonStarsProvider).value ?? const {};
  final counts = <String, int>{};
  for (final id in course.lessonIds) {
    if (!stars.keys.any((k) => k.startsWith('$id#'))) break;
    counts[id] = (await ref.watch(lessonProvider(id).future)).steps.length;
  }
  return nextLessonId(course, stars, counts);
});

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final course = ref.watch(courseProvider);
    final next = ref.watch(continueLessonProvider).value;
    ref.watch(audioWarmupProvider);
    void push(Widget w) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => w));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Piano'),
        actions: [
          IconButton(
            tooltip: 'Instrument setup',
            icon: const Icon(Icons.piano),
            onPressed: () => push(const InstrumentSetupScreen()),
          ),
        ],
      ),
      body: course.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load the course: $e')),
        data: (c) => LayoutBuilder(
          builder: (context, box) {
            final columns = (box.maxWidth / 300).floor().clamp(1, 4);
            final target = next ?? (c.lessonIds.isEmpty ? null : c.lessonIds.first);
            final tiles = [
              _Tile(
                autofocus: true,
                icon: Icons.play_circle_fill,
                title: 'Continue',
                subtitle: next == null ? 'Start the course' : 'Next lesson',
                onTap: target == null ? null : () => push(LessonScreen(lessonId: target)),
              ),
              _Tile(
                icon: Icons.bolt,
                title: '5 minute workout',
                subtitle: 'Your weakest skills, then a song',
                onTap: () => push(const WorkoutScreen()),
              ),
              _Tile(icon: Icons.map, title: 'Course', subtitle: c.title, onTap: () => push(const CourseMapScreen())),
              _Tile(
                icon: Icons.library_music,
                title: 'Library',
                subtitle: 'Pieces and imports',
                onTap: () => push(const LibraryScreen()),
              ),
              _Tile(
                icon: Icons.insights,
                title: 'Progress',
                subtitle: 'Stars, accuracy, skills',
                onTap: () => push(const ProgressScreen()),
              ),
            ];
            // Fit every tile on screen; landscape phones are short.
            final rows = (tiles.length / columns).ceil();
            final tileW = (box.maxWidth - 32 - 12 * (columns - 1)) / columns;
            final tileH = (box.maxHeight - 32 - 12 * (rows - 1)) / rows;
            return GridView.count(
              padding: const EdgeInsets.all(16),
              crossAxisCount: columns,
              childAspectRatio: (tileW / tileH).clamp(1.2, 4.0),
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              children: tiles,
            );
          },
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.title, required this.subtitle, this.onTap, this.autofocus = false});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: InkWell(
        autofocus: autofocus,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(icon, size: 40, color: theme.colorScheme.primary),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleLarge, maxLines: 2, overflow: TextOverflow.ellipsis),
                    Flexible(
                      child: Text(
                        subtitle,
                        style: theme.textTheme.bodyMedium,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
