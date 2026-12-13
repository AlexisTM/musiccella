import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../curriculum/progress.dart';
import '../state/guitar.dart';
import '../state/providers.dart';
import '../state/services.dart';
import 'about_screen.dart';
import 'courses_screen.dart';
import 'freeplay_screen.dart';
import 'instrument_setup_screen.dart';
import 'lesson_screen.dart';
import 'library_screen.dart';
import 'progress_screen.dart';
import 'tuner_screen.dart';
import 'workout_screen.dart';
import '../views/app_logo.dart';
import '../views/fit_box.dart';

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
  final progress = await Future.wait([for (final c in courses) ref.watch(courseProgressForProvider(c.id).future)]);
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

/// Brand colours of the logo, kept the same in light and dark.
abstract final class _Brand {
  static const blue = Color(0xFF3D7DF5);
  static const deep = Color(0xFF1F3A9E);
  static const orange = Color(0xFFF08A24);
}

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final courses = ref.watch(coursesProvider);
    final lesson = ref.watch(homeLessonProvider).value;
    ref.watch(audioWarmupProvider);
    final instrument = ref.watch(instrumentIdProvider).value ?? 'piano';
    void push(Widget w) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => w));

    return Scaffold(
      body: SafeArea(
        child: courses.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('Could not load the course: $e')),
          data: (courses) {
            // Courses, the workout and progress all build on lessons, so an instrument without courses has none.
            final learning = courses.isNotEmpty;
            final tiles = [
              if (learning)
                _Tile(
                  icon: Icons.map_outlined,
                  accent: _Brand.blue,
                  title: 'Courses',
                  subtitle: '${courses.length} courses',
                  onTap: () => push(const CoursesScreen()),
                ),
              _Tile(
                icon: instrument == 'piano' ? Icons.piano : Icons.music_note,
                accent: _Brand.orange,
                title: 'Free play',
                subtitle: switch (instrument) {
                  'guitar' => 'Just the strings and the sound',
                  'recorder' => 'Play and hear each note',
                  _ => 'Just the keys and the sound',
                },
                onTap: () => push(const FreeplayScreen()),
              ),
              if (learning)
                _Tile(
                  icon: Icons.bolt,
                  accent: const Color(0xFFE0B020),
                  title: '5 minute workout',
                  subtitle: 'Weak spots, then a song',
                  onTap: () => push(const WorkoutScreen()),
                ),
              _Tile(
                icon: Icons.library_music_outlined,
                accent: const Color(0xFF1FA39A),
                title: 'Library',
                subtitle: 'Pieces and imports',
                onTap: () => push(const LibraryScreen()),
              ),
              if (learning)
                _Tile(
                  icon: Icons.insights,
                  accent: const Color(0xFF2BAE66),
                  title: 'Progress',
                  subtitle: 'Stars and skills',
                  onTap: () => push(const ProgressScreen()),
                ),
              _Tile(
                icon: Icons.tune,
                accent: const Color(0xFF7C5CFF),
                title: 'Tune instrument',
                subtitle: 'Nearest note and how far off',
                onTap: () => push(const TunerScreen()),
              ),
            ];
            final hero = _Hero(
              lesson: lesson,
              instrument: instrument,
              learning: learning,
              // Never disabled: a disabled InkWell drops its autofocus for good.
              onTap: () => push(
                !learning
                    ? const LibraryScreen()
                    : lesson == null
                    ? const CoursesScreen()
                    : LessonScreen(lessonId: lesson.id),
              ),
            );
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Header(onSetup: () => push(const InstrumentSetupScreen()), onAbout: () => push(const AboutScreen())),
                  const SizedBox(height: 8),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) {
                        const gap = 12.0;
                        final wide = box.maxWidth >= 640;
                        final grid = _TileGrid(tiles: tiles, columns: wide ? 2 : 3, gap: gap);
                        return wide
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
                                  Expanded(flex: 4, child: grid),
                                ],
                              );
                      },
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

/// Grows text with the box it fills, on top of the user's own text size, so a
/// tablet's large cards are not phone text in empty space.
Widget _grown(BuildContext context, double scale, Widget child) {
  if (scale <= 1) return child;
  final mq = MediaQuery.of(context);
  return MediaQuery(
    data: mq.copyWith(textScaler: TextScaler.linear(mq.textScaler.scale(1) * scale)),
    child: child,
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.onSetup, required this.onAbout});
  final VoidCallback onSetup;
  final VoidCallback onAbout;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        const AppLogo(size: 32),
        const SizedBox(width: 12),
        Text('Sonivella', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        const Spacer(),
        IconButton.filledTonal(
          key: const Key('instrumentSetup'),
          tooltip: 'Instrument setup',
          icon: const Icon(Icons.settings_outlined),
          onPressed: onSetup,
        ),
        const SizedBox(width: 8),
        IconButton.filledTonal(
          key: const Key('about'),
          tooltip: 'About',
          icon: const Icon(Icons.info_outline),
          onPressed: onAbout,
        ),
      ],
    );
  }
}

class _Hero extends StatefulWidget {
  const _Hero({required this.lesson, required this.onTap, this.instrument = 'piano', this.learning = true});
  final HomeLesson? lesson;
  final VoidCallback onTap;
  final String instrument;

  /// False when the instrument has no courses: the hero then opens the library.
  final bool learning;

  @override
  State<_Hero> createState() => _HeroState();
}

class _HeroState extends State<_Hero> {
  var _focused = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_onHighlightMode);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_onHighlightMode);
    super.dispose();
  }

  void _onHighlightMode(FocusHighlightMode _) {
    if (_focused) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final lesson = widget.lesson, onTap = widget.onTap;
    final ring = _focused && FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    final theme = Theme.of(context);
    final l = lesson;
    final started = widget.learning && (l?.started ?? false);
    final painter = switch (widget.instrument) {
      'guitar' => const _StringsPainter(),
      'recorder' => const _HolesPainter(),
      _ => const _KeysPainter(),
    };
    const on = Colors.white;
    return Card(
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        // The gradient hides ink highlights, so focus shows as a ring.
        side: ring ? BorderSide(color: theme.colorScheme.onSurface, width: 4) : BorderSide.none,
      ),
      child: Ink(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [_Brand.blue, _Brand.deep],
          ),
        ),
        child: InkWell(
          autofocus: true,
          onTap: onTap,
          onFocusChange: (f) => setState(() => _focused = f),
          child: LayoutBuilder(
            builder: (context, box) {
              // Short heroes drop the keys so the text keeps a readable size.
              final scale = math.min(box.maxWidth / 280, box.maxHeight / 300).clamp(1.0, 2.0);
              final keysHeight = box.maxHeight < 160
                  ? 0.0
                  : math.min(110.0 * scale, math.min(box.maxWidth * 0.22, box.maxHeight * 0.3));
              return Stack(
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: keysHeight,
                    child: CustomPaint(painter: painter),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(24 * scale, 24 * scale, 24 * scale, keysHeight + 16 * scale),
                    child: _grown(
                      context,
                      scale,
                      FitBox(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              started
                                  ? 'Up next in ${l?.course ?? ''}'.toUpperCase()
                                  : widget.learning
                                  ? 'WELCOME'
                                  : 'SONGS',
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: on.withValues(alpha: 0.8),
                                letterSpacing: 1.2,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              started
                                  ? (l?.title ?? '')
                                  : widget.learning
                                  ? 'Learn the ${widget.instrument}, one small step at a time'
                                  : widget.instrument == 'recorder'
                                  ? 'Pick a song and play its melody, with the fingering for each note'
                                  : 'Pick a song and play it on the neck, with the highway and tab',
                              style: theme.textTheme.headlineSmall?.copyWith(
                                color: on,
                                fontWeight: FontWeight.w700,
                                height: 1.2,
                              ),
                            ),
                            const Spacer(),
                            const SizedBox(height: 12),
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
                                  color: _Brand.orange,
                                  backgroundColor: on.withValues(alpha: 0.25),
                                ),
                              ),
                              const SizedBox(height: 14),
                            ],
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: _Brand.orange,
                                borderRadius: BorderRadius.circular(24),
                                boxShadow: const [
                                  BoxShadow(color: Color(0x40000000), blurRadius: 12, offset: Offset(0, 4)),
                                ],
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.play_arrow_rounded, color: on, size: 24 * scale),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: Text(
                                        started
                                            ? 'Continue'
                                            : widget.learning
                                            ? 'Start learning'
                                            : 'Open the library',
                                        style: theme.textTheme.labelLarge?.copyWith(
                                          color: on,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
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

/// Six strings across the bottom of the hero over a few frets, a chord shape lit in the logo's orange.
class _StringsPainter extends CustomPainter {
  const _StringsPainter();

  // C major, string 1 first: fret per string, null for a muted string.
  static const _shape = [0, 1, 0, 2, 3, null];

  @override
  void paint(Canvas canvas, Size size) {
    const frets = 5;
    final fw = size.width / frets;
    final gap = size.height / 7;
    final wood = Paint()..color = Colors.white.withValues(alpha: 0.10);
    canvas.drawRect(Offset.zero & size, wood);
    final wire = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 2;
    for (var f = 1; f < frets; f++) {
      canvas.drawLine(Offset(f * fw, 0), Offset(f * fw, size.height), wire);
    }
    for (var s = 0; s < 6; s++) {
      final y = gap * (s + 1);
      final string = Paint()
        ..color = Colors.white.withValues(alpha: 0.55)
        ..strokeWidth = 1 + s * 0.45;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), string);
      final fret = _shape[s];
      if (fret == null || fret == 0) continue;
      canvas.drawCircle(Offset((fret - 0.5) * fw, y), gap * 0.42, Paint()..color = _Brand.orange);
    }
  }

  @override
  bool shouldRepaint(_StringsPainter old) => false;
}

/// A soprano recorder's finger holes along the bottom of the hero, the ones closed for a G in the logo's orange.
class _HolesPainter extends CustomPainter {
  const _HolesPainter();

  // Thumb, then the seven front holes; G closes the thumb and the top three.
  static const _closed = [true, true, true, true, false, false, false, false];

  @override
  void paint(Canvas canvas, Size size) {
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(size.width * 0.04, size.height * 0.3, size.width * 0.92, size.height * 0.4),
      Radius.circular(size.height * 0.2),
    );
    canvas.drawRRect(body, Paint()..color = Colors.white.withValues(alpha: 0.14));
    final r = size.height * 0.11;
    final y = body.center.dy;
    for (var i = 0; i < _closed.length; i++) {
      final x = body.left + body.width * (0.14 + i * 0.105);
      final c = Offset(x, y);
      if (_closed[i]) {
        canvas.drawCircle(c, r, Paint()..color = _Brand.orange);
      } else {
        canvas.drawCircle(
          c,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = Colors.white.withValues(alpha: 0.6),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_HolesPainter old) => false;
}

/// Two octaves of soft keys along the bottom of the hero, a chord lit in the logo's orange.
class _KeysPainter extends CustomPainter {
  const _KeysPainter();

  static const _lit = {0, 4, 7};
  static const _blackAfter = {0, 1, 3, 4, 5};

  @override
  void paint(Canvas canvas, Size size) {
    const whites = 14;
    final w = size.width / whites;
    final white = Paint()..color = Colors.white.withValues(alpha: 0.16);
    final lit = Paint()..color = _Brand.orange.withValues(alpha: 0.9);
    final black = Paint()..color = _Brand.deep.withValues(alpha: 0.85);
    const semis = [0, 2, 4, 5, 7, 9, 11];
    for (var i = 0; i < whites; i++) {
      final r = RRect.fromRectAndCorners(
        Rect.fromLTWH(i * w + 1.5, 0, w - 3, size.height + 8),
        topLeft: const Radius.circular(4),
        topRight: const Radius.circular(4),
      );
      canvas.drawRRect(r, i < 7 && _lit.contains(semis[i]) ? lit : white);
    }
    for (var i = 0; i < whites - 1; i++) {
      if (!_blackAfter.contains(i % 7)) continue;
      final r = RRect.fromRectAndCorners(
        Rect.fromLTWH((i + 1) * w - w * 0.3, 0, w * 0.6, size.height * 0.58),
        bottomLeft: const Radius.circular(3),
        bottomRight: const Radius.circular(3),
      );
      canvas.drawRRect(r, black);
    }
  }

  @override
  bool shouldRepaint(_KeysPainter old) => false;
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
  const _Tile({required this.icon, required this.accent, required this.title, required this.subtitle, this.onTap});
  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final tint = Color.alphaBlend(accent.withValues(alpha: dark ? 0.14 : 0.08), scheme.surfaceContainerLow);
    return Card(
      elevation: 0,
      color: tint,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: accent.withValues(alpha: dark ? 0.3 : 0.18)),
      ),
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            Positioned.fill(
              child: LayoutBuilder(
                builder: (context, box) {
                  final scale = math.min(box.maxWidth / 200, box.maxHeight / 110).clamp(1.0, 1.7);
                  return Align(
                    alignment: Alignment.bottomRight,
                    child: Transform.translate(
                      offset: Offset(18 * scale, 22 * scale),
                      child: Icon(
                        icon,
                        size: 96 * scale,
                        color: accent.withValues(alpha: dark ? 0.12 : 0.09),
                      ),
                    ),
                  );
                },
              ),
            ),
            LayoutBuilder(
              builder: (context, box) {
                final narrow = box.maxWidth < 250;
                final scale = math.min(box.maxWidth / 200, box.maxHeight / 110).clamp(1.0, 1.7);
                // Tall tiles stack the badge over the words, which fills them better than one row.
                final tall = !narrow && box.maxHeight >= 180;
                final badge = DecoratedBox(
                  decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(12 * scale)),
                  child: Padding(
                    padding: EdgeInsets.all((narrow ? 7 : 9) * scale),
                    child: Icon(icon, size: (narrow ? 20 : 22) * scale, color: Colors.white),
                  ),
                );
                final titleText = Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.15),
                );
                final subtitleText = Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                );
                // Narrow tiles put the words under the icon row; FitBox shrinks what still does not fit.
                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: (narrow ? 12 : 16) * scale, vertical: 8 * scale),
                  child: _grown(
                    context,
                    scale,
                    FitBox(
                      alignment: Alignment.centerLeft,
                      child: tall
                          ? Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                badge,
                                SizedBox(height: 12 * scale),
                                titleText,
                                const SizedBox(height: 4),
                                subtitleText,
                              ],
                            )
                          : narrow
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
                                subtitleText,
                              ],
                            )
                          : Row(
                              children: [
                                badge,
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [titleText, const SizedBox(height: 2), subtitleText],
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
