import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';

import '../curriculum/names.dart';
import '../curriculum/course.dart';
import '../session/play_request.dart';
import '../session/session_controller.dart';
import '../state/metronome.dart';
import '../state/note_system.dart';
import '../state/providers.dart';
import '../views/player_views.dart';
import 'session_settings_sheet.dart';
import 'metronome_controls.dart';
import 'score_info_sheet.dart';
import 'tempo_controls.dart';

class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({super.key, required this.request, this.onNext});
  final PlayRequest request;

  /// Called from the result card when there is a next item (workouts).
  final VoidCallback? onNext;

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> with SingleTickerProviderStateMixin {
  late final SessionController c = SessionController(ref, widget.request);
  bool _built = false;
  bool _briefed = false;
  bool _toolbarVisible = true;
  PitchRange? _visible;
  Tick? _loopA;
  Size? _lastSize;
  final _playFocus = FocusNode(debugLabel: 'play');

  @override
  void initState() {
    super.initState();
    c.attachTicker(this);
    c.addListener(_changed);
    c.load();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    c.removeListener(_changed);
    c.dispose();
    _playFocus.dispose();
    super.dispose();
  }

  LessonStep? get _step => switch (widget.request) {
    final LessonStepRequest r => r.step,
    _ => null,
  };

  /// Steps that explain themselves before they start.
  bool get _needsBrief {
    final step = _step;
    if (step == null || _briefed) return false;
    return step.kind == StepKind.intro || step.kind == StepKind.rhythm || step.text.isNotEmpty;
  }

  String get _briefText {
    final step = _step!;
    if (step.text.isNotEmpty) return step.text;
    return step.kind == StepKind.rhythm ? 'Tap the beat on any key.' : '';
  }

  Future<void> _buildFor(Size size) async {
    _lastSize = size;
    c.layoutClass = size.height < 480 ? LayoutClass.compact : LayoutClass.regular;
    final kb = KeyboardLayout(_visibleRange());
    final device = ref.read(deviceInfoProvider);
    c.keyWidthMm = device.mmFromLogical(size.width * kb.whiteKeyWidth);
    await c.build();
    _built = true;
    if (!_needsBrief) c.start();
  }

  PitchRange _visibleRange() {
    if (_visible != null) return _visible!;
    final span = c.piece.score.pitchRange(part: c.piece.partId) ?? const PitchRange(60, 72);
    final range = c.profile.range;
    var lo = math.max(range.low, span.low - 2);
    var hi = math.min(range.high, span.high + 2);
    if (hi - lo < 24) {
      final mid = (lo + hi) ~/ 2;
      lo = math.max(range.low, mid - 12);
      hi = math.min(range.high, lo + 24);
    }
    return _visible = PitchRange(lo, hi);
  }

  void _loopTap() {
    final pos = c.position.value.round();
    if (c.loop != null) {
      c.setLoop(null);
      _loopA = null;
    } else if (_loopA == null) {
      setState(() => _loopA = pos);
    } else {
      final a = math.min(_loopA!, pos), b = math.max(_loopA!, pos);
      if (b > a) c.setLoop(TickRange(a, b));
      _loopA = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Clicks are scheduled when the session is built, so turning them on needs a new one.
    ref.listen(metronomeProvider.select((m) => m.value?.on), (was, on) {
      if (was != null && on != null && was != on && _built && _lastSize != null) {
        c.pause();
        unawaited(_buildFor(_lastSize!));
      }
    });
    if (c.error != null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text('Could not open this: ${c.error}')),
      );
    }
    if (!c.ready) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.mediaPlayPause): c.togglePlay,
        const SingleActivator(LogicalKeyboardKey.mediaPlay): c.resume,
        const SingleActivator(LogicalKeyboardKey.mediaPause): c.pause,
        const SingleActivator(LogicalKeyboardKey.space): c.togglePlay,
        const CharacterActivator('-'): () => c.nudgeTempo(-1),
        const CharacterActivator('<'): () => c.nudgeTempo(-1),
        const CharacterActivator('+'): () => c.nudgeTempo(1),
        const CharacterActivator('='): () => c.nudgeTempo(1),
        const CharacterActivator('>'): () => c.nudgeTempo(1),
        const SingleActivator(LogicalKeyboardKey.mediaRewind): () => c.nudgeTempo(-1),
        const SingleActivator(LogicalKeyboardKey.mediaFastForward): () => c.nudgeTempo(1),
      },
      child: Scaffold(
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) {
              final size = Size(box.maxWidth, box.maxHeight);
              if (!_built && _lastSize == null) {
                WidgetsBinding.instance.addPostFrameCallback((_) => _buildFor(size));
              }
              if (!_built || c.session == null) {
                return const Center(child: CircularProgressIndicator());
              }
              final compact = c.layoutClass == LayoutClass.compact;
              final overlay = _needsBrief || c.result != null;
              final showToolbar = !compact || _toolbarVisible;
              return Stack(
                children: [
                  ExcludeFocus(
                    excluding: overlay,
                    child: Column(
                      children: [
                        if (showToolbar)
                          _Toolbar(
                            c: c,
                            loopA: _loopA,
                            onLoop: _loopTap,
                            onSettings: _openSettings,
                            playFocus: _playFocus,
                            onHide: compact ? () => setState(() => _toolbarVisible = false) : null,
                          )
                        else
                          _ToolbarHandle(c: c, onTap: () => setState(() => _toolbarVisible = true)),
                        if (showToolbar && c.issues.any((i) => i.kind == IssueKind.fix || i.kind == IssueKind.hint))
                          _IssueStrip(issues: c.issues),
                        Expanded(child: _views(context)),
                      ],
                    ),
                  ),
                  if (_needsBrief) _briefCard(context),
                  if (c.result != null) _resultCard(context),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _views(BuildContext context) {
    final s = c.session!;
    return PlayerViewStack(
      config: c.config,
      score: s.presentedScore,
      part: c.piece.partId,
      played: c.played.isEmpty ? {...c.piece.roles} : c.played,
      shownRoles: {...c.played, ...c.piece.roles},
      position: c.position,
      highlights: c.highlights,
      noteColours: c.noteColours,
      keys: KeyboardLayout(_visibleRange()),
      roleColour: c.roleColour,
      visualizer: c.profile.visualizer,
      appPlays: s.appPlays,
      hideNotes: c.piece.step.hideNotes && c.earPhase == 2,
      onKey: c.touchKey,
      expected: c.expectedNotifier,
      heard: c.heardNotifier,
      rangeBar: _rangeBar,
      system: ref.watchNoteSystem(),
    );
  }

  /// Drag to pan the visible keys, pinch to zoom.
  Widget _rangeBar(Widget child) {
    final full = c.profile.range;
    PitchRange? startRange;
    double startFocal = 0;
    return LayoutBuilder(
      builder: (context, box) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onScaleStart: (d) {
          startRange = _visibleRange();
          startFocal = d.localFocalPoint.dx;
        },
        onScaleUpdate: (d) {
          final r = startRange!;
          final span = (r.span / d.scale).clamp(12, full.span.toDouble()).round();
          final perPx = r.span / box.maxWidth;
          final shift = ((startFocal - d.localFocalPoint.dx) * perPx).round();
          var lo = r.low + (r.span - span) ~/ 2 + shift;
          lo = lo.clamp(full.low, full.high - span + 1);
          setState(() => _visible = PitchRange(lo, lo + span - 1));
        },
        child: child,
      ),
    );
  }

  Widget _briefCard(BuildContext context) {
    final step = _step!;
    final text = _briefText;
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black54,
        child: Center(
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(step.title, style: Theme.of(context).textTheme.headlineSmall, textAlign: TextAlign.center),
                    if (text.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
                    ],
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      autofocus: true,
                      onPressed: () {
                        setState(() => _briefed = true);
                        c.start();
                        WidgetsBinding.instance.addPostFrameCallback((_) => _playFocus.requestFocus());
                      },
                      icon: Icon(step.kind == StepKind.intro ? Icons.hearing : Icons.play_arrow),
                      label: Text(step.kind == StepKind.intro ? 'Listen' : 'Start'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _resultCard(BuildContext context) {
    final r = c.result!;
    final req = widget.request;
    final listen = c.mode == Mode.listen;
    final hasNext = (req is LessonStepRequest && req.hasNext) || widget.onNext != null;
    if (listen && req is LessonStepRequest) c.markWatched();
    final buckets = r.timingHistogram.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    final maxCount = buckets.fold<int>(1, (a, e) => math.max(a, e.value));
    final actions = _resultActions(context, listen: listen, hasNext: hasNext);
    // Listening needs no verdict, just a way on.
    if (listen) {
      return Positioned(
        left: 0,
        right: 0,
        bottom: 24,
        child: Center(
          child: Card(
            elevation: 6,
            child: Padding(padding: const EdgeInsets.all(12), child: actions),
          ),
        ),
      );
    }
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black54,
        child: Center(
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < 3; i++)
                          Icon(i < r.stars ? Icons.star : Icons.star_border, size: 48, color: Colors.amber),
                      ],
                    ),
                    Text('${(r.accuracy * 100).round()}% accuracy', style: Theme.of(context).textTheme.titleLarge),
                    Text('at ${tempoPercent(c.tempoScale)} tempo'),
                    if (r.extras > 0) Text('${r.extras} extra notes'),
                    if (buckets.length > 1)
                      SizedBox(
                        height: 56,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            for (final b in buckets)
                              Expanded(
                                child: Tooltip(
                                  message: '${b.key} ms: ${b.value}',
                                  child: Container(
                                    margin: const EdgeInsets.symmetric(horizontal: 1),
                                    height: 52 * b.value / maxCount,
                                    color: b.key.abs() <= 30 ? Colors.green : Colors.amber,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 20),
                    actions,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _resultActions(BuildContext context, {required bool listen, required bool hasNext}) {
    final req = widget.request;
    return Wrap(
      spacing: 12,
      children: [
        OutlinedButton(
          onPressed: () async {
            await c.restart();
            WidgetsBinding.instance.addPostFrameCallback((_) => _playFocus.requestFocus());
          },
          child: Text(listen ? 'Listen again' : 'Again'),
        ),
        if (hasNext)
          FilledButton(
            autofocus: true,
            onPressed: () {
              if (widget.onNext != null) {
                widget.onNext!();
              } else if (req is LessonStepRequest) {
                Navigator.of(context)
                    .pushReplacement(MaterialPageRoute<void>(builder: (_) => PlayerScreen(request: req.next)));
              }
            },
            child: const Text('Next'),
          )
        else
          FilledButton(autofocus: true, onPressed: () => Navigator.of(context).pop(), child: const Text('Done')),
      ],
    );
  }

  Future<void> _openSettings() async {
    c.pause();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SessionSettingsSheet(controller: c),
    );
    if (_lastSize != null) await _buildFor(_lastSize!);
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.c,
    required this.loopA,
    required this.onLoop,
    required this.onSettings,
    required this.playFocus,
    this.onHide,
  });

  /// Folds the toolbar into a thin handle, on small screens.
  final VoidCallback? onHide;
  final SessionController c;
  final Tick? loopA;
  final VoidCallback onLoop;
  final VoidCallback onSettings;
  final FocusNode playFocus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = c.piece.roles;
    return Material(
      color: theme.colorScheme.surfaceContainer,
      child: SizedBox(
        width: double.infinity,
        height: 52,
        child: Row(
          children: [
            Expanded(child: _scroller(context, roles, theme)),
            // Kept out of the scrolling row so it is always one tap away.
            if (onHide != null)
              IconButton(tooltip: 'Hide toolbar', icon: const Icon(Icons.expand_less), onPressed: onHide),
          ],
        ),
      ),
    );
  }

  Widget _scroller(BuildContext context, List<RoleId> roles, ThemeData theme) {
    return SizedBox(
      height: 52,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.of(context).maybePop()),
            Text(c.request.title, style: theme.textTheme.titleSmall),
            const SizedBox(width: 12),
            ValueListenableBuilder(
              valueListenable: c.transport,
              builder: (_, state, _) => IconButton(
                autofocus: true,
                focusNode: playFocus,
                tooltip: 'Play or pause',
                icon: Icon(switch (state) {
                  TransportState.running || TransportState.waiting || TransportState.countIn => Icons.pause,
                  TransportState.finished => Icons.replay,
                  _ => Icons.play_arrow,
                }),
                onPressed: c.togglePlay,
              ),
            ),
            TextButton.icon(
              onPressed: onLoop,
              icon: const Icon(Icons.repeat),
              label: Text(c.loop != null ? 'A-B on' : (loopA != null ? 'Set B' : 'Loop A-B')),
            ),
            if (c.loop != null)
              IconButton(
                tooltip: 'Speed trainer',
                isSelected: c.trainer != null,
                icon: const Icon(Icons.trending_up),
                onPressed: () => showSpeedTrainerDialog(context, c),
              ),
            if (roles.length > 1)
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  for (final r in roles) ButtonSegment(value: r, label: Text(roleName(r))),
                  const ButtonSegment(value: '*', label: Text('Both')),
                ],
                selected: {c.played.length == roles.length ? '*' : c.played.first},
                onSelectionChanged: (s) => c.setPlayed(s.first == '*' ? roles.toSet() : {s.first}),
              ),
            if (c.request is PieceRequest) ...[
              const SizedBox(width: 8),
              SegmentedButton<Mode>(
                key: const Key('mode'),
                showSelectedIcon: false,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                segments: const [
                  ButtonSegment(
                    value: Mode.wait,
                    label: Text('Wait'),
                    tooltip: 'Wait for me: the music waits for the right note',
                  ),
                  ButtonSegment(value: Mode.tempo, label: Text('In tempo'), tooltip: 'In tempo: the music keeps going'),
                  ButtonSegment(value: Mode.listen, label: Text('Listen'), tooltip: 'Listen: hear the piece played'),
                ],
                selected: {c.mode},
                onSelectionChanged: (m) => c.setMode(m.single),
              ),
            ],
            TempoControl(c: c),
            const MetronomeButton(),
            if (c.request case PieceRequest(:final pieceId))
              Consumer(
                builder: (context, ref, _) => IconButton(
                  key: const Key('scoreInfo'),
                  tooltip: 'About this score',
                  icon: const Icon(Icons.info_outline),
                  onPressed: () async {
                    c.pause();
                    final db = ref.read(databaseProvider);
                    final piece = await (db.select(db.pieces)..where((t) => t.id.equals(pieceId))).getSingleOrNull();
                    if (piece == null || !context.mounted) return;
                    await showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      showDragHandle: true,
                      builder: (_) => ScoreInfoSheet(piece: piece),
                    );
                  },
                ),
              ),
            if (c.request is LessonStepRequest && (c.request as LessonStepRequest).step.kind == StepKind.ear)
              IconButton(tooltip: 'Replay', icon: const Icon(Icons.hearing), onPressed: c.replay),
            IconButton(tooltip: 'Settings', icon: const Icon(Icons.settings), onPressed: onSettings),
          ],
        ),
      ),
    );
  }
}

/// What is left of the toolbar while playing on a small screen: a way back
/// to it, and the tempo, one tap away.
class _ToolbarHandle extends StatelessWidget {
  const _ToolbarHandle({required this.c, required this.onTap});
  final SessionController c;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainer,
    child: SizedBox(
      height: 32,
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            iconSize: 18,
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: InkWell(
              onTap: onTap,
              child: const SizedBox.expand(child: Icon(Icons.expand_more, size: 16)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TempoChip(c: c),
          ),
        ],
      ),
    ),
  );
}

class _IssueStrip extends StatelessWidget {
  const _IssueStrip({required this.issues});
  final List<ConfigIssue> issues;

  @override
  Widget build(BuildContext context) {
    final shown = issues.where((i) => i.kind == IssueKind.fix || i.kind == IssueKind.hint).toList();
    return Material(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          children: [
            const Icon(Icons.info_outline, size: 16),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                shown.map((i) => i.reason).join('  '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
