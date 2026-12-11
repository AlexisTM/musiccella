import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../curriculum/course.dart';
import '../curriculum/progress.dart';
import '../state/providers.dart';
import '../views/progress_ring.dart';
import 'lesson_screen.dart';

const _laneIcons = {
  'notes': Icons.music_note_rounded,
  'rh': Icons.front_hand_rounded,
  'lh': Icons.back_hand_rounded,
  'both': Icons.sign_language_rounded,
  'rhythm': Icons.av_timer_rounded,
  'chords': Icons.queue_music_rounded,
  'songs': Icons.library_music_rounded,
};

/// The course as a left to right path: one lane per skill, check-ups across all lanes.
class CourseMapScreen extends ConsumerStatefulWidget {
  const CourseMapScreen({super.key, this.courseId});

  /// The first listed course when null.
  final String? courseId;

  @override
  ConsumerState<CourseMapScreen> createState() => _CourseMapScreenState();
}

class _CourseMapScreenState extends ConsumerState<CourseMapScreen> {
  final _scroll = ScrollController();
  final _focused = ValueNotifier<String?>(null);
  final _focus = <String, FocusNode>{};
  Course? _course;
  CourseProgress? _progress;
  Map<String, Lesson> _lessons = const {};
  List<List<PathNode>> _rows = const [];
  _Metrics? _m;
  var _lane = 0;
  var _revealed = false;

  @override
  void dispose() {
    _scroll.dispose();
    _focused.dispose();
    for (final f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  FocusNode _node(String id) => _focus.putIfAbsent(id, () {
    final f = FocusNode(debugLabel: id, onKeyEvent: (_, e) => _onKey(id, e));
    f.addListener(() {
      if (f.hasFocus) _onFocus(id);
    });
    return f;
  });

  String _title(String id) => _lessons[id]?.title ?? id;

  @override
  Widget build(BuildContext context) {
    final course = ref.watch(courseByIdProvider(widget.courseId));
    final lessons = ref.watch(courseLessonsForProvider(widget.courseId));
    final progress = ref.watch(courseProgressForProvider(widget.courseId));
    final c = course.value, l = lessons.value, p = progress.value;
    if (c != null && !identical(c, _course)) {
      _course = c;
      _rows = _laneRows(c);
    }
    if (l != null) _lessons = l;
    _progress = p;
    final compact = MediaQuery.sizeOf(context).height < 480;
    final error = course.error ?? lessons.error ?? progress.error;

    return Scaffold(
      key: const Key('course-map'),
      appBar: AppBar(
        toolbarHeight: compact ? 52 : 64,
        titleSpacing: 0,
        title: Row(
          children: [
            if (p != null) ...[
              ProgressRing(value: p.completion, colour: Theme.of(context).colorScheme.primary, size: compact ? 38 : 46),
              const SizedBox(width: 12),
            ],
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    c?.title ?? 'Course',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  if (c != null && c.summary.isNotEmpty && !compact)
                    Text(
                      c.summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          ValueListenableBuilder<String?>(
            valueListenable: _focused,
            builder: (context, id, _) => id == null || p == null
                ? const SizedBox.shrink()
                : ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.45),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 16),
                      child: Text(
                        _describe(id),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  ),
          ),
        ],
      ),
      body: c == null || l == null || p == null
          ? Center(child: error != null ? Text('$error') : const CircularProgressIndicator())
          : c.nodes.isEmpty || c.lanes.isEmpty
          ? const Center(child: Text('This course has no lessons yet.'))
          : SafeArea(
              top: false,
              child: LayoutBuilder(
                builder: (context, box) => _map(context, c, p, _m = _Metrics(box.biggest, c, compact: compact)),
              ),
            ),
    );
  }

  Widget _map(BuildContext context, Course c, CourseProgress p, _Metrics m) {
    final cs = Theme.of(context).colorScheme;
    final colours = _laneColours(cs, c.lanes.length);
    final stripe = cs.surfaceContainerLow;
    final target = p.next ?? c.nodes.first.id;
    if (!_revealed) {
      _revealed = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final n = c.node(target);
        if (n == null || !_scroll.hasClients) return;
        final pos = _scroll.position;
        _scroll.jumpTo((m.x(n.column) - pos.viewportDimension * 0.35).clamp(0.0, pos.maxScrollExtent));
      });
    }

    final children = <Widget>[
      Positioned.fill(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _PathPainter(
              rows: _rows,
              progress: p,
              m: m,
              colours: colours,
              stripe: stripe,
              muted: cs.outlineVariant,
            ),
          ),
        ),
      ),
      for (final (lane, row) in _rows.indexed)
        for (final (from, to, gate) in _lateStarts(c, row, p, m))
          Positioned(
            left: from,
            width: to - from,
            top: m.y(lane) - m.laneH / 2,
            height: m.laneH,
            child: Center(
              child: Text(
                'Opens after ${_title(gate)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.outline),
              ),
            ),
          ),
      for (final n in c.nodes)
        if (n.isCheckup)
          Positioned(
            left: m.x(n.column) - m.node / 2,
            width: m.node,
            top: m.padTop + 4,
            bottom: m.padBottom + 4,
            child: _CheckupNode(
              key: ValueKey('course-node-${n.id}'),
              title: _title(n.id),
              progress: p[n.id],
              focusNode: _node(n.id),
              autofocus: n.id == target,
              onTap: () => _open(n.id),
            ),
          )
        else
          Positioned(
            left: m.x(n.column) - m.box / 2,
            top: m.y(n.lane!) - m.box / 2,
            width: m.box,
            height: m.box,
            child: _LessonNode(
              key: ValueKey('course-node-${n.id}'),
              size: m.node,
              colour: colours[n.lane!],
              title: _title(n.id),
              progress: p[n.id],
              focusNode: _node(n.id),
              autofocus: n.id == target,
              onTap: () => _open(n.id),
            ),
          ),
      if (p.next case final next?)
        if (c.node(next) case final n?)
          Positioned(
            left: m.x(n.column) - m.colW,
            width: m.colW * 2,
            bottom: m.height - m.y(n.lane!) + m.node / 2 + 5,
            child: IgnorePointer(
              child: Center(
                child: _Bubble(text: p[next].stepsDone == 0 ? 'Start' : 'Continue', fontSize: m.bubbleFont),
              ),
            ),
          ),
    ];

    return SingleChildScrollView(
      child: SizedBox(
        height: m.height,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: m.labelW,
              decoration: BoxDecoration(
                color: cs.surface,
                border: Border(right: BorderSide(color: cs.outlineVariant)),
              ),
              padding: EdgeInsets.only(top: m.padTop, bottom: m.padBottom),
              child: Column(
                children: [
                  for (final (i, lane) in c.lanes.indexed)
                    _LaneLabel(
                      key: ValueKey('course-lane-${lane.id}'),
                      lane: lane,
                      colour: colours[i],
                      height: m.laneH,
                      background: i.isOdd ? stripe : null,
                      done: _laneDone(c, p, i),
                    ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                child: RepaintBoundary(
                  child: SizedBox(
                    width: m.width,
                    height: m.height,
                    child: Stack(clipBehavior: Clip.none, children: children),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  double _laneDone(Course c, CourseProgress p, int lane) {
    final nodes = c.laneNodes(lane);
    if (nodes.isEmpty) return 0;
    final complete = nodes.where((n) => const {NodeState.done, NodeState.testedOut}.contains(p[n.id].state));
    return complete.length / nodes.length;
  }

  /// The locked stretch before a late lane start, labelled with the check-up that opens it.
  Iterable<(double, double, String)> _lateStarts(Course c, List<PathNode> row, CourseProgress p, _Metrics m) sync* {
    if (row.length < 2 || !row.first.isCheckup || !p[row[1].id].locked) return;
    final gate = p[row[1].id].gate;
    if (gate == null) return;
    final before = c.checkupIds.map(c.node).where((n) => n!.column < row.first.column).lastOrNull;
    final from = before == null ? m.padX : m.x(before.column) + m.node / 2 + 8;
    yield (from, m.x(row.first.column) - m.node / 2 - 8, gate);
  }

  String _describe(String id) {
    final c = _course!, p = _progress![id], n = c.node(id)!;
    final where = n.isCheckup ? 'Check-up' : c.lanes[n.lane!].title;
    final status = switch (p.state) {
      NodeState.locked => 'locked',
      NodeState.done => n.isCheckup ? 'passed' : 'done',
      NodeState.testedOut => 'tested out',
      _ when n.isCheckup => 'pass with $checkupPassStars stars on every step',
      _ => '${p.stepsDone} of ${p.steps} steps',
    };
    return '$where: ${_title(id)}, $status';
  }

  void _push(String id) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LessonScreen(lessonId: id)));

  void _open(String id) {
    final p = _progress?[id];
    if (p == null) return;
    if (p.locked) {
      _explainLocked(id, p);
    } else {
      _push(id);
    }
  }

  Future<void> _explainLocked(String id, NodeProgress p) async {
    final c = _course!;
    final laneIndex = c.node(id)!.lane!;
    final lane = c.lanes[laneIndex].title;
    final first = c.laneNodes(laneIndex).first.id == id;
    final shortcut = p.shortcut;
    final why = [
      if (p.waitsFor case final before?)
        'Opens when "${_title(before)}" has a star on every step.'
      else if (p.gate case final gate?)
        first
            ? 'The $lane lane starts after "${_title(gate)}". Pass it, or finish every lesson before it.'
            : 'Opens after "${_title(gate)}". Pass it, or finish every lesson before it.'
      else
        'Opens when every lesson before it is done.',
      if (shortcut != null && p.waitsFor != null)
        'Or pass "${_title(shortcut)}" with $checkupPassStars stars on every step to skip ahead.',
    ].join('\n\n');
    final take = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.lock_rounded),
        title: Text(_title(id)),
        content: Text(why),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Not now')),
          if (shortcut != null)
            FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Take the check-up'),
            ),
        ],
      ),
    );
    if (take == true && shortcut != null && mounted) _push(shortcut);
  }

  void _onFocus(String id) {
    _focused.value = id;
    final n = _course?.node(id);
    if (n == null) return;
    if (n.lane case final lane?) _lane = lane;
    final m = _m;
    if (m == null || !_scroll.hasClients) return;
    final pos = _scroll.position;
    final x = m.x(n.column);
    if (x - m.colW < pos.pixels || x + m.colW > pos.pixels + pos.viewportDimension) {
      _scroll.animateTo(
        (x - pos.viewportDimension / 2).clamp(0.0, pos.maxScrollExtent),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  }

  KeyEventResult _onKey(String id, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final n = _course?.node(id);
    if (n == null) return KeyEventResult.ignored;
    final key = e.logicalKey;
    if (key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.arrowLeft) {
      final to = _along(n, key == LogicalKeyboardKey.arrowRight ? 1 : -1);
      if (to != null) _node(to).requestFocus();
      // Swallow it at the ends too, so focus never jumps to another lane.
      return KeyEventResult.handled;
    }
    if ((key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) && !n.isCheckup) {
      final to = _across(n, key == LogicalKeyboardKey.arrowDown ? 1 : -1);
      if (to == null) return KeyEventResult.ignored;
      _node(to).requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Next node along a lane; from a check-up, along the lane focus came from, else the nearest one.
  String? _along(PathNode n, int step) {
    final lanes = n.lane != null
        ? [n.lane!]
        : [
            for (var d = 0; d < _rows.length; d++)
              for (final l in {_lane - d, _lane + d})
                if (l >= 0 && l < _rows.length) l,
          ];
    for (final lane in lanes) {
      final row = _rows[lane];
      final i = row.indexWhere((r) => r.id == n.id);
      if (i >= 0 && i + step >= 0 && i + step < row.length) return row[i + step].id;
    }
    return null;
  }

  /// The closest lesson in the next lane up or down that has any.
  String? _across(PathNode n, int dir) {
    final c = _course!;
    for (var lane = n.lane! + dir; lane >= 0 && lane < c.lanes.length; lane += dir) {
      PathNode? best;
      for (final o in c.laneNodes(lane)) {
        if (best == null || (o.column - n.column).abs() < (best.column - n.column).abs()) best = o;
      }
      if (best != null) return best.id;
    }
    return null;
  }
}

/// Each lane's row: its lessons plus the check-ups it passes through, entering and leaving.
List<List<PathNode>> _laneRows(Course c) => [for (var lane = 0; lane < c.lanes.length; lane++) _laneRow(c, lane)];

List<PathNode> _laneRow(Course c, int lane) {
  final own = c.laneNodes(lane);
  if (own.isEmpty) return const [];
  final first = own.first.column, last = own.last.column;
  final checkups = c.nodes.where((n) => n.isCheckup);
  return [
    ?checkups.where((n) => n.column < first).lastOrNull,
    for (final n in c.nodes)
      if (n.lane == lane || (n.isCheckup && n.column > first && n.column < last)) n,
    ?checkups.where((n) => n.column > last).firstOrNull,
  ];
}

/// Lane hues spread around the theme's primary by the golden angle, so neighbours never look alike.
List<Color> _laneColours(ColorScheme cs, int count) {
  final hue = HSLColor.fromColor(cs.primary).hue;
  final dark = cs.brightness == Brightness.dark;
  return [
    for (var i = 0; i < count; i++) HSLColor.fromAHSL(1, (hue + i * 137.5) % 360, 0.62, dark ? 0.6 : 0.47).toColor(),
  ];
}

Color _on(Color c) => ThemeData.estimateBrightnessForColor(c) == Brightness.dark ? Colors.white : Colors.black87;

Color _shade(Color c, double by) {
  final hsl = HSLColor.fromColor(c);
  return hsl.withLightness((hsl.lightness - by).clamp(0.0, 1.0)).toColor();
}

class _Metrics {
  factory _Metrics(Size size, Course c, {required bool compact}) {
    final font = compact ? 10.0 : 13.0;
    final padTop = font * 1.3 + 14;
    const padBottom = 8.0;
    // Below this lanes overlap, so the map scrolls vertically instead.
    final laneH = math.max((size.height - padTop - padBottom) / c.lanes.length, 48.0);
    final node = (laneH * 0.55).clamp(28.0, 64.0);
    final colW = node + (node * 0.9).clamp(40.0, 60.0);
    const padX = 20.0;
    return _Metrics._(
      size: size,
      bubbleFont: font,
      padTop: padTop,
      padBottom: padBottom,
      laneH: laneH,
      node: node,
      colW: colW,
      padX: padX,
      labelW: (size.width * 0.14).clamp(124.0, 190.0),
      width: 2 * padX + c.columns * colW,
      height: padTop + padBottom + c.lanes.length * laneH,
    );
  }

  _Metrics._({
    required this.size,
    required this.bubbleFont,
    required this.padTop,
    required this.padBottom,
    required this.laneH,
    required this.node,
    required this.colW,
    required this.padX,
    required this.labelW,
    required this.width,
    required this.height,
  });

  final Size size;
  final double bubbleFont;
  final double padTop;
  final double padBottom;
  final double laneH;
  final double node;
  final double colW;
  final double padX;
  final double labelW;
  final double width;
  final double height;

  double get box => node + 12;
  double x(int column) => padX + column * colW + colW / 2;
  double y(int lane) => padTop + lane * laneH + laneH / 2;
}

class _PathPainter extends CustomPainter {
  _PathPainter({
    required this.rows,
    required this.progress,
    required this.m,
    required this.colours,
    required this.stripe,
    required this.muted,
  });

  final List<List<PathNode>> rows;
  final CourseProgress progress;
  final _Metrics m;
  final List<Color> colours;
  final Color stripe;
  final Color muted;

  bool _complete(String id) => const {NodeState.done, NodeState.testedOut}.contains(progress[id].state);

  @override
  void paint(Canvas canvas, Size size) {
    final band = Paint()..color = stripe;
    for (var lane = 1; lane < rows.length; lane += 2) {
      canvas.drawRect(Rect.fromLTWH(0, m.y(lane) - m.laneH / 2, size.width, m.laneH), band);
    }
    final dot = Paint()..color = muted;
    final r = m.node * 0.06;
    final gap = m.node * 0.3;
    for (final (lane, row) in rows.indexed) {
      final y = m.y(lane);
      final line = Paint()
        ..color = colours[lane]
        ..strokeWidth = m.node * 0.16
        ..strokeCap = StrokeCap.round;
      for (var k = 1; k < row.length; k++) {
        final a = row[k - 1], b = row[k];
        final x1 = m.x(a.column), x2 = m.x(b.column);
        final open = b.isCheckup ? _complete(a.id) : !progress[b.id].locked;
        if (open) {
          canvas.drawLine(Offset(x1, y), Offset(x2, y), line);
        } else {
          for (var x = x1 + gap; x < x2 - gap / 2; x += gap) {
            canvas.drawCircle(Offset(x, y), r, dot);
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(_PathPainter old) =>
      old.progress != progress ||
      old.m.size != m.size ||
      old.rows != rows ||
      old.stripe != stripe ||
      old.muted != muted ||
      !listEquals(old.colours, colours);
}

class _LaneLabel extends StatelessWidget {
  const _LaneLabel({
    super.key,
    required this.lane,
    required this.colour,
    required this.height,
    required this.done,
    this.background,
  });

  final Lane lane;
  final Color colour;
  final double height;
  final double done;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final chip = (height * 0.5).clamp(20.0, 36.0);
    return Container(
      height: height,
      color: background,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          Container(
            width: chip,
            height: chip,
            decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
            child: Icon(_laneIcons[lane.id] ?? Icons.school_rounded, size: chip * 0.6, color: _on(colour)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(lane.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelLarge),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: done,
                    minHeight: 3,
                    color: colour,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LessonNode extends StatelessWidget {
  const _LessonNode({
    super.key,
    required this.size,
    required this.colour,
    required this.title,
    required this.progress,
    required this.focusNode,
    required this.autofocus,
    required this.onTap,
  });

  final double size;
  final Color colour;
  final String title;
  final NodeProgress progress;
  final FocusNode focusNode;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final p = progress;
    final (fill, fg, icon) = switch (p.state) {
      NodeState.done => (colour, _on(colour), Icons.check_rounded),
      NodeState.current => (colour, _on(colour), Icons.play_arrow_rounded),
      NodeState.open => (cs.surface, colour, Icons.play_arrow_rounded),
      NodeState.testedOut => (Color.lerp(cs.surface, colour, 0.35)!, colour, Icons.fast_forward_rounded),
      NodeState.locked => (cs.surfaceContainerHighest, cs.outline, Icons.lock_rounded),
    };
    final lip = p.locked ? cs.outlineVariant : _shade(fill, 0.14);
    return Tooltip(
      message: title,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ListenableBuilder(
          listenable: focusNode,
          builder: (context, _) {
            final ring = focusNode.hasFocus && FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
            return Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                if (ring)
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: cs.onSurface, width: 3),
                      ),
                    ),
                  ),
                if (p.state == NodeState.current)
                  SizedBox.square(
                    dimension: size + 8,
                    child: CustomPaint(
                      painter: _Arc(p.steps == 0 ? 0 : p.stepsDone / p.steps, colour, cs.surfaceContainerHighest),
                    ),
                  ),
                Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: lip, offset: Offset(0, size * 0.08))],
                  ),
                  child: Material(
                    color: fill,
                    shape: CircleBorder(
                      side: p.state == NodeState.open ? BorderSide(color: colour, width: 3) : BorderSide.none,
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      focusNode: focusNode,
                      autofocus: autofocus,
                      focusColor: Colors.transparent,
                      onTap: onTap,
                      child: Icon(icon, color: fg, size: size * 0.5),
                    ),
                  ),
                ),
                if (p.state == NodeState.done) Positioned(bottom: -size * 0.04, child: _Stars(p.stars, size * 0.34)),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CheckupNode extends StatelessWidget {
  const _CheckupNode({
    super.key,
    required this.title,
    required this.progress,
    required this.focusNode,
    required this.autofocus,
    required this.onTap,
  });

  final String title;
  final NodeProgress progress;
  final FocusNode focusNode;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final passed = progress.state == NodeState.done;
    final tested = progress.state == NodeState.testedOut;
    final fill = passed
        ? Colors.amber
        : tested
        ? Color.lerp(cs.surface, Colors.amber, 0.45)!
        : Color.lerp(cs.surface, Colors.amber, 0.14)!;
    final fg = passed || tested ? Colors.black87 : Color.lerp(cs.onSurface, Colors.amber.shade900, 0.55)!;
    final icon = passed
        ? Icons.emoji_events_rounded
        : tested
        ? Icons.emoji_events_outlined
        : Icons.flag_rounded;
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final radius = BorderRadius.circular(w / 2);
        return Tooltip(
          message: title,
          child: ListenableBuilder(
            listenable: focusNode,
            builder: (context, _) {
              final ring = focusNode.hasFocus && FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  if (ring)
                    Positioned(
                      left: -6,
                      right: -6,
                      top: -6,
                      bottom: -6,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(w / 2 + 6),
                          border: Border.all(color: cs.onSurface, width: 3),
                        ),
                      ),
                    ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        boxShadow: [BoxShadow(color: _shade(fill, 0.16), offset: Offset(0, w * 0.08))],
                      ),
                      child: Material(
                        color: fill,
                        shape: RoundedRectangleBorder(
                          borderRadius: radius,
                          side: passed || tested ? BorderSide.none : BorderSide(color: Colors.amber.shade600, width: 2),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          focusNode: focusNode,
                          autofocus: autofocus,
                          focusColor: Colors.transparent,
                          onTap: onTap,
                          child: Padding(
                            padding: EdgeInsets.symmetric(vertical: w * 0.25),
                            child: Column(
                              children: [
                                Icon(icon, color: fg, size: w * 0.55),
                                const SizedBox(height: 6),
                                Expanded(
                                  child: RotatedBox(
                                    quarterTurns: 3,
                                    child: Center(
                                      child: Text(
                                        title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.labelLarge?.copyWith(
                                          color: fg,
                                          fontWeight: FontWeight.bold,
                                          fontSize: (w * 0.34).clamp(10.0, 18.0),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                if (progress.stars > 0) ...[
                                  const SizedBox(height: 6),
                                  _Stars(
                                    progress.stars,
                                    w * 0.4,
                                    axis: Axis.vertical,
                                    colour: passed ? Colors.brown.shade700 : Colors.amber,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _Stars extends StatelessWidget {
  const _Stars(this.count, this.size, {this.axis = Axis.horizontal, this.colour = Colors.amber});
  final int count;
  final double size;
  final Axis axis;
  final Color colour;

  @override
  Widget build(BuildContext context) => Flex(
    direction: axis,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < 3; i++)
        Icon(
          i < count ? Icons.star_rounded : Icons.star_outline_rounded,
          size: size,
          color: colour,
          shadows: const [Shadow(color: Colors.black38, blurRadius: 2)],
        ),
    ],
  );
}

class _Arc extends CustomPainter {
  _Arc(this.fraction, this.colour, this.track);
  final double fraction;
  final Color colour;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final stroke = size.width * 0.07;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    final r = rect.deflate(stroke / 2);
    canvas.drawArc(r, 0, 2 * math.pi, false, paint..color = track);
    if (fraction > 0) canvas.drawArc(r, -math.pi / 2, 2 * math.pi * fraction, false, paint..color = colour);
  }

  @override
  bool shouldRepaint(_Arc old) => old.fraction != fraction || old.colour != colour || old.track != track;
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.text, required this.fontSize});
  final String text;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(color: cs.inverseSurface, borderRadius: BorderRadius.circular(fontSize * 0.6)),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: fontSize * 0.8, vertical: fontSize * 0.25),
            child: Text(
              text.toUpperCase(),
              style: TextStyle(
                color: cs.onInverseSurface,
                fontSize: fontSize,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                height: 1.3,
              ),
            ),
          ),
        ),
        CustomPaint(size: Size(fontSize, fontSize * 0.5), painter: _Tail(cs.inverseSurface)),
      ],
    );
  }
}

class _Tail extends CustomPainter {
  _Tail(this.colour);
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = colour);
  }

  @override
  bool shouldRepaint(_Tail old) => old.colour != colour;
}
