import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../curriculum/course.dart';
import '../curriculum/progress.dart';
import '../state/providers.dart';
import '../views/progress_ring.dart';
import 'course_map_screen.dart';

const _courseIcons = {
  'basics': Icons.school_rounded,
  'scales': Icons.stairs_rounded,
  'rhythm': Icons.av_timer_rounded,
  'chords': Icons.queue_music_rounded,
  'songs': Icons.library_music_rounded,
};

const _courseHues = [222.0, 160.0, 28.0, 285.0, 340.0, 195.0];

/// The accent of the [index]th course, tuned for [brightness].
Color courseColour(int index, Brightness brightness) {
  final hue = _courseHues[index % _courseHues.length];
  return HSLColor.fromAHSL(1, hue, 0.62, brightness == Brightness.dark ? 0.68 : 0.46).toColor();
}

class CoursesScreen extends ConsumerWidget {
  const CoursesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final courses = ref.watch(coursesProvider);
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: courses.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('Could not load the courses: $e')),
          data: (list) => LayoutBuilder(
            builder: (context, box) {
              final columns = math.max(1, (box.maxWidth / 340).floor());
              return CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 24, 8),
                      child: Row(
                        children: [
                          const BackButton(),
                          const SizedBox(width: 4),
                          Text('Courses', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    sliver: SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        mainAxisExtent: 150,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, i) => _CourseCard(course: list[i], index: i, autofocus: i == 0),
                        childCount: list.length,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _CourseCard extends ConsumerWidget {
  const _CourseCard({required this.course, required this.index, this.autofocus = false});
  final Course course;
  final int index;
  final bool autofocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final progress = ref.watch(courseProgressForProvider(course.id)).value;
    final accent = courseColour(index, theme.brightness);
    final done = progress?.completion ?? 0;
    final lessons = course.lessonIds.length;
    final finished = progress == null
        ? 0
        : course.lessonIds.where((id) {
            final s = progress[id].state;
            return s == NodeState.done || s == NodeState.testedOut;
          }).length;
    return Card(
      key: ValueKey('course-${course.id}'),
      elevation: 0,
      color: Color.alphaBlend(accent.withValues(alpha: 0.10), scheme.surfaceContainerLow),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: InkWell(
        autofocus: autofocus,
        onTap: () =>
            Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CourseMapScreen(courseId: course.id))),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              ProgressRing(value: done, colour: accent, size: 84),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(_courseIcons[course.id] ?? Icons.school_rounded, size: 20, color: accent),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            course.title,
                            style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Flexible(
                      child: Text(
                        course.summary,
                        style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '$finished of $lessons lessons',
                      style: theme.textTheme.labelMedium?.copyWith(color: accent, fontWeight: FontWeight.w600),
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
