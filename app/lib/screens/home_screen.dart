import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../curriculum/progress.dart';
import '../state/providers.dart';
import '../state/services.dart';
import 'courses_screen.dart';
import 'instrument_setup_screen.dart';
import 'lesson_screen.dart';
import 'library_screen.dart';
import 'progress_screen.dart';
import 'tuner_screen.dart';
import 'workout_screen.dart';

/// Where the big button leads: the next lesson, and whether any was played.
class HomeLesson {
  const HomeLesson({
    required this.id,
    required this.title,
    required this.course,
    required this.started,
    required this.done,
    required this.total,
  });
  final String id;
  final String title;
  final String course;
  final bool started;
  final int done;
  final int total;
}

/// The next lesson of the course being worked on: the first started and
/// unfinished one, else the first unfinished one.
final homeLessonProvider = FutureProvider<HomeLesson?>((ref) async {
  final courses = await ref.watch(coursesProvider.future);
  final progress = [for (final c in courses) await ref.watch(courseProgressForProvider(c.id).future)];
  final open = [
    for (var i = 0; i < courses.length; i++)
      if (progress[i].next != null) i,
  ];
  if (open.isEmpty) return null;
  final i = open.firstWhere((i) => progress[i].started, orElse: () => open.first);
  final course = courses[i], p = progress[i];
  final lessons = await ref.watch(courseLessonsForProvider(course.id).future);
  final ids = course.lessonIds;
  return HomeLesson(
    id: p.next!,
    title: lessons[p.next]?.title ?? '',
    course: course.title,
    started: progress.any((p) => p.started),
    done: ids.where((l) => p[l].state == NodeState.done || p[l].state == NodeState.testedOut).length,
    total: ids.length,
  );
});

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final courses = ref.watch(coursesProvider);
    final lesson = ref.watch(homeLessonProvider).value;
    ref.watch(audioWarmupProvider);
    void push(Widget w) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => w));

    return Scaffold(
      body: SafeArea(
        child: courses.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('Could not load the course: $e')),
          data: (courses) {
            final tiles = [
              _Tile(
                icon: Icons.map_outlined,
                title: 'Courses',
                subtitle: '${courses.length} courses',
                onTap: () => push(const CoursesScreen()),
              ),
              _Tile(
                icon: Icons.bolt,
                title: '5 minute workout',
                subtitle: 'Weak spots, then a song',
                onTap: () => push(const WorkoutScreen()),
              ),
              _Tile(
                icon: Icons.library_music_outlined,
                title: 'Library',
                subtitle: 'Pieces and imports',
                onTap: () => push(const LibraryScreen()),
              ),
              _Tile(
                icon: Icons.insights,
                title: 'Progress',
                subtitle: 'Stars and skills',
                onTap: () => push(const ProgressScreen()),
              ),
              _Tile(
                icon: Icons.tune,
                title: 'Tune instrument',
                subtitle: 'Nearest note and how far off',
                onTap: () => push(const TunerScreen()),
              ),
              _Tile(
                icon: Icons.piano,
                title: 'Instrument setup',
                subtitle: 'Keyboard, sound, latency',
                onTap: () => push(const InstrumentSetupScreen()),
              ),
            ];
            final hero = _Hero(
              lesson: lesson,
              // Never disabled: a disabled InkWell drops its autofocus for good.
              onTap: () => push(lesson == null ? const CoursesScreen() : LessonScreen(lessonId: lesson.id)),
            );
            return LayoutBuilder(
              builder: (context, box) {
                const gap = 12.0;
                final wide = box.maxWidth >= 640;
                final grid = _TileGrid(tiles: tiles, columns: wide ? 2 : 3, gap: gap);
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(flex: 5, child: hero),
                            const SizedBox(width: gap),
                            Expanded(flex: 6, child: grid),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(flex: 4, child: hero),
                            const SizedBox(height: gap),
                            Expanded(flex: 5, child: grid),
                          ],
                        ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _Hero extends StatefulWidget {
  const _Hero({required this.lesson, required this.onTap});
  final HomeLesson? lesson;
  final VoidCallback onTap;

  @override
  State<_Hero> createState() => _HeroState();
}

class _HeroState extends State<_Hero> {
  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final lesson = widget.lesson, onTap = widget.onTap;
    final ring = _focused && FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l = lesson;
    final started = l?.started ?? false;
    final on = scheme.onPrimary;
    return Card(
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        // The gradient hides ink highlights, so focus shows as a ring.
        side: ring ? BorderSide(color: scheme.onSurface, width: 4) : BorderSide.none,
      ),
      child: Ink(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [scheme.primary, Color.lerp(scheme.primary, scheme.tertiary, 0.7)!],
          ),
        ),
        child: InkWell(
          autofocus: true,
          onTap: onTap,
          onFocusChange: (f) => setState(() => _focused = f),
          child: Stack(
            children: [
              Positioned(
                right: -40,
                bottom: -40,
                child: Icon(Icons.piano, size: 220, color: on.withValues(alpha: 0.08)),
              ),
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      started ? 'Up next in ${l?.course ?? ''}'.toUpperCase() : 'WELCOME',
                      style: theme.textTheme.labelLarge?.copyWith(color: on.withValues(alpha: 0.8), letterSpacing: 1.2),
                    ),
                    const SizedBox(height: 6),
                    Flexible(
                      child: Text(
                        started ? (l?.title ?? '') : 'Learn the piano, one small step at a time',
                        style: theme.textTheme.headlineSmall?.copyWith(color: on, fontWeight: FontWeight.w600),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const Spacer(),
                    if (started && l != null && l.total > 0) ...[
                      Text(
                        '${l.done} of ${l.total} lessons done',
                        style: theme.textTheme.bodyMedium?.copyWith(color: on.withValues(alpha: 0.85)),
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: l.done / l.total,
                          minHeight: 6,
                          color: on,
                          backgroundColor: on.withValues(alpha: 0.25),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    DecoratedBox(
                      decoration: BoxDecoration(color: on, borderRadius: BorderRadius.circular(24)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.play_arrow_rounded, color: scheme.primary),
                            const SizedBox(width: 8),
                            Text(
                              started ? 'Continue' : 'Start learning',
                              style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary),
                            ),
                          ],
                        ),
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

class _TileGrid extends StatelessWidget {
  const _TileGrid({required this.tiles, required this.columns, required this.gap});
  final List<Widget> tiles;
  final int columns;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final rows = (tiles.length / columns).ceil();
    return Column(
      children: [
        for (var r = 0; r < rows; r++) ...[
          if (r > 0) SizedBox(height: gap),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var k = 0; k < columns; k++) ...[
                  if (k > 0) SizedBox(width: gap),
                  Expanded(child: r * columns + k < tiles.length ? tiles[r * columns + k] : const SizedBox()),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.title, required this.subtitle, this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerHigh,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: InkWell(
        onTap: onTap,
        child: LayoutBuilder(
          builder: (context, box) {
            final narrow = box.maxWidth < 250;
            final badge = DecoratedBox(
              decoration: BoxDecoration(color: scheme.primaryContainer, shape: BoxShape.circle),
              child: Padding(
                padding: EdgeInsets.all(narrow ? 7 : 10),
                child: Icon(icon, size: narrow ? 20 : 24, color: scheme.onPrimaryContainer),
              ),
            );
            final titleText = Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.15),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            );
            final subtitleText = Text(
              subtitle,
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            );
            // Narrow tiles put the words under the icon row so nothing is cut.
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: narrow ? 12 : 14, vertical: 8),
              child: narrow
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            badge,
                            const SizedBox(width: 10),
                            Expanded(child: titleText),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Flexible(child: subtitleText),
                      ],
                    )
                  : Row(
                      children: [
                        badge,
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [titleText, subtitleText],
                          ),
                        ),
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }
}
