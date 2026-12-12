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
import '../state/guitar.dart';
import '../state/metronome.dart';
import '../state/note_system.dart';
import '../state/providers.dart';
import '../state/services.dart';
import '../views/fit_box.dart';
import '../views/fretboard_view.dart' show placeOf;
import '../views/mic_button.dart';
import '../views/player_views.dart';
import 'session_settings_sheet.dart';
import 'metronome_controls.dart';
import 'score_info_sheet.dart';
import 'tempo_controls.dart';
import '../platform/keep_awake.dart';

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
  bool _inSettings = false;
  bool _noticesClosed = false;
  int _buildGen = 0;
  (PracticeSession?, PitchRange)? _fitted;
  (PracticeSession?, GuitarTuning, FretboardLayout)? _neck;

  /// The keys the user panned or zoomed to; null follows the piece.
  final _panned = ValueNotifier<PitchRange?>(null);
  PitchRange? _gestureStart;
  double _gestureFocal = 0;
  Tick? _loopA;
  Size? _lastSize;
  final _playFocus = FocusNode(debugLabel: 'play');
  final _toolbarFit = ValueNotifier<(double, Object?)>((0, null));

  @override
  void initState() {
    super.initState();
    c.attachTicker(this);
    c.addListener(_changed);
    c.load();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (c.result != null && c.mode == Mode.listen && widget.request is LessonStepRequest) {
      unawaited(c.markWatched().catchError((Object e) => debugPrint('markWatched failed: $e')));
    }
  }

  @override
  void dispose() {
    c.removeListener(_changed);
    c.dispose();
    _playFocus.dispose();
    _toolbarFit.dispose();
    _panned.dispose();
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

  void _measure(Size size) {
    _lastSize = size;
    c.layoutClass = size.height < 480 ? LayoutClass.compact : LayoutClass.regular;
    final device = ref.read(deviceInfoProvider);
    if (c.profile.fretted) {
      // The narrowest fret column is what a finger has to hit.
      c.keyWidthMm = device.mmFromLogical(size.width * _fretLayout().cells.last.width);
      return;
    }
    final kb = KeyboardLayout(_visibleRange());
    c.keyWidthMm = device.mmFromLogical(size.width * kb.whiteKeyWidth);
  }

  /// Where the music is and whether it is moving, to carry over a rebuild.
  (Tick?, bool) _where() {
    final state = c.session?.state;
    final playing =
        state == TransportState.running || state == TransportState.waiting || state == TransportState.countIn;
    final at = playing || state == TransportState.paused ? c.session!.positionTicks.round() : null;
    return (at, playing);
  }

  /// Builds the session; with [keep] it goes back to where the music was, playing only if it was.
  Future<void> _buildFor(Size size, {(Tick?, bool)? keep}) async {
    if (!mounted) return;
    final gen = ++_buildGen;
    _measure(size);
    await c.build();
    if (!mounted || gen != _buildGen) return;
    _built = true;
    if (keep == null) {
      if (!_needsBrief) c.start();
      return;
    }
    final (at, play) = keep;
    if (at == null) return;
    c.seek(at);
    c.start();
    if (!play) c.pause();
  }

  void _resized(Size size) {
    if (!mounted || size == _lastSize) return;
    final cls = c.layoutClass, mm = c.keyWidthMm;
    _measure(size);
    const min = ConfigResolver.minTouchKeyWidthMm;
    if (cls != c.layoutClass || (mm < min) != (c.keyWidthMm < min)) {
      final keep = _where();
      c.pause();
      unawaited(_buildFor(size, keep: keep));
    }
  }

  /// Refitted for each new session, whose presented score can move the notes.
  PitchRange _visibleRange() {
    if (_panned.value case final r?) return r;
    if (_fitted case (final s, final r) when s == c.session) return r;
    final r = _fitRange();
    _fitted = (c.session, r);
    return r;
  }

  /// The frets the played part uses, refitted for each session and tuning.
  FretboardLayout _fretLayout() {
    final tuning = ref.read(guitarProvider).value?.tuning ?? GuitarTuning.standard;
    if (_neck case (final s, final t, final l) when s == c.session && t == tuning) return l;
    final score = c.session?.presentedScore ?? c.piece.score;
    final roles = c.played.isEmpty ? {...c.piece.roles} : c.played;
    final notes = [
      for (final p in score.parts)
        if (p.id == c.piece.partId)
          for (final n in p.notes)
            if (roles.contains(n.role))
              if (placeOf(n, tuning) case final at?) n.copyWith(stringNumber: at.stringNumber, fret: at.fret),
    ];
    final l = FretboardLayout.fitting(notes, tuning: tuning);
    _neck = (c.session, tuning, l);
    return l;
  }

  PitchRange _fitRange() {
    final score = c.session?.presentedScore ?? c.piece.score;
    final roles = c.played.isEmpty ? null : c.played;
    final span = score.pitchRange(part: c.piece.partId, roles: roles) ?? const PitchRange(60, 72);
    final range = c.profile.range;
    var lo = math.max(range.low, span.low - 2);
    var hi = math.min(range.high, span.high + 2);
    if (hi - lo < 24) {
      final mid = (lo + hi) ~/ 2;
      lo = math.max(range.low, mid - 12);
      hi = math.min(range.high, lo + 24);
    }
    return PitchRange(lo, hi);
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
  Widget build(BuildContext context) => KeepAwake(child: _screen(context));

  Widget _screen(BuildContext context) {
    // Clicks are scheduled when the session is built, so turning them on needs a new one.
    ref.listen(metronomeProvider.select((m) => m.value?.on), (was, on) {
      if (was != null && on != null && was != on && _built && _lastSize != null && !_inSettings) {
        final keep = _where();
        c.pause();
        unawaited(_buildFor(_lastSize!, keep: keep));
      }
    });
    ref.listen(micOnProvider, (was, on) {
      if (was != on && _built && _lastSize != null && !_inSettings) {
        final keep = _where();
        c.pause();
        unawaited(_buildFor(_lastSize!, keep: keep));
      }
    });
    ref.listen(guitarProvider.select((g) => g.value?.tuning), (was, now) {
      if (was != null && now != null && was != now && _built && _lastSize != null && c.ready && c.profile.fretted) {
        final keep = _where();
        c.pause();
        unawaited(
          c.retune().then((rebuild) {
            if (rebuild && mounted && _lastSize != null) unawaited(_buildFor(_lastSize!, keep: keep));
          }),
        );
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
              } else if (_built && size != _lastSize) {
                WidgetsBinding.instance.addPostFrameCallback((_) => _resized(size));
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
                            fit: _toolbarFit,
                            onHide: compact ? () => setState(() => _toolbarVisible = false) : null,
                          )
                        else
                          _ToolbarHandle(c: c, onTap: () => setState(() => _toolbarVisible = true)),
                        if (showToolbar) _ProgressBar(c: c),
                        if (showToolbar && !_noticesClosed && _IssueStrip.shown(c.issues).isNotEmpty)
                          _IssueStrip(
                            issues: _IssueStrip.shown(c.issues),
                            onClose: () => setState(() => _noticesClosed = true),
                          ),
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
    final system = ref.watchNoteSystem();
    final guitar = c.profile.fretted ? ref.watch(guitarProvider).value ?? const GuitarSettings() : null;
    // Only the views follow a pan or pinch, not the toolbar.
    return ValueListenableBuilder(
      valueListenable: _panned,
      builder: (context, _, _) => PlayerViewStack(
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
        system: system,
        fretboard: guitar == null ? null : _fretLayout(),
        highway3d: guitar?.highway3d ?? true,
        fingering: c.profile.id == 'recorder',
      ),
    );
  }

  /// Drag to pan the visible keys, pinch to zoom.
  Widget _rangeBar(Widget child) {
    final full = c.profile.range;
    return LayoutBuilder(
      builder: (context, box) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onScaleStart: (d) {
          _gestureStart = _visibleRange();
          _gestureFocal = d.localFocalPoint.dx;
        },
        onScaleUpdate: (d) {
          final r = _gestureStart;
          if (r == null) return;
          final span = (r.span / d.scale).clamp(12, full.span.toDouble()).round();
          final perPx = r.span / box.maxWidth;
          final shift = ((_gestureFocal - d.localFocalPoint.dx) * perPx).round();
          var lo = r.low + (r.span - span) ~/ 2 + shift;
          lo = lo.clamp(full.low, full.high - span + 1);
          _panned.value = PitchRange(lo, lo + span - 1);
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
    final keep = _where();
    final requested = c.requested;
    final metronome = ref.read(metronomeProvider).value?.on;
    final mic = ref.read(micOnProvider);
    c.pause();
    _inSettings = true;
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => SessionSettingsSheet(controller: c),
      );
    } finally {
      _inSettings = false;
    }
    if (!mounted) return;
    final changed =
        c.requested != requested ||
        ref.read(metronomeProvider).value?.on != metronome ||
        ref.read(micOnProvider) != mic;
    if (changed && _lastSize != null) {
      await _buildFor(_lastSize!, keep: keep);
    } else if (keep.$2) {
      c.resume();
    }
  }
}

class _Toolbar extends StatefulWidget {
  const _Toolbar({
    required this.c,
    required this.loopA,
    required this.onLoop,
    required this.onSettings,
    required this.playFocus,
    required this.fit,
    this.onHide,
  });

  /// The width the full row needs and what it was measured for; kept by the screen so unhiding starts in the right layout.
  final ValueNotifier<(double, Object?)> fit;

  /// Folds the toolbar into a thin handle, on small screens.
  final VoidCallback? onHide;
  final SessionController c;
  final Tick? loopA;
  final VoidCallback onLoop;
  final VoidCallback onSettings;
  final FocusNode playFocus;

  @override
  State<_Toolbar> createState() => _ToolbarState();
}

class _ToolbarState extends State<_Toolbar> {
  final _scroll = ScrollController();
  final _fullRow = GlobalKey();
  (double, Object)? _checked;

  /// Room for controls that come and go, so pressing one never flips the layout under the finger.
  static const _tempoResetRoom = 96.0, _trainerRoom = 48.0;

  SessionController get c => widget.c;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// What a measured width depends on besides the toolbar's own width.
  Object _fitBasis(BuildContext context) => (widget.onHide != null, MediaQuery.textScalerOf(context).scale(100));

  /// How much wider the tempo readout can grow than it is now.
  double _readoutRoom() {
    final bpm = c.piece.score.tempoMap.bpmAt(math.max(0, c.position.value)) * c.tempoScale;
    double width(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: Theme.of(context).textTheme.bodyMedium),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final w = painter.width;
      painter.dispose();
      return w;
    }

    return math.max(0, width('♩=999 (150%)') - width('♩=${bpm.round()} (${tempoPercent(c.tempoScale)})'));
  }

  void _checkFit(double toolbarWidth) {
    final row = _fullRow.currentContext?.findRenderObject();
    if (!mounted || !_scroll.hasClients || row is! RenderBox || !row.hasSize) return;
    _checked = (toolbarWidth, _fitBasis(context));
    final viewport = _scroll.position.viewportDimension;
    final offTarget = (c.tempoScale - c.targetTempo).abs() > 1e-6;
    final need =
        row.size.width + (offTarget ? 0 : _tempoResetRoom) + (c.loop != null ? 0 : _trainerRoom) + _readoutRoom();
    if (need > viewport + 0.5) setState(() => widget.fit.value = (toolbarWidth - viewport + need, _fitBasis(context)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainer,
      child: SizedBox(
        width: double.infinity,
        height: 52,
        child: LayoutBuilder(
          builder: (context, box) {
            final (fullWidth, basis) = widget.fit.value;
            final dense = basis == _fitBasis(context) && box.maxWidth < fullWidth;
            if (!dense && _checked != (box.maxWidth, _fitBasis(context))) {
              WidgetsBinding.instance.addPostFrameCallback((_) => _checkFit(box.maxWidth));
            }
            return Row(
              children: [
                Expanded(child: dense ? _dense(context, theme) : _full(context, theme)),
                // Kept out of the scrolling row so it is always one tap away.
                if (widget.onHide != null)
                  IconButton(tooltip: 'Hide toolbar', icon: const Icon(Icons.expand_less), onPressed: widget.onHide),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _back(BuildContext context) => IconButton(
    tooltip: 'Back',
    icon: const Icon(Icons.arrow_back),
    onPressed: () => Navigator.of(context).maybePop(),
  );

  Widget _play() => ValueListenableBuilder(
    valueListenable: c.transport,
    builder: (_, state, _) => IconButton(
      autofocus: true,
      focusNode: widget.playFocus,
      tooltip: 'Play or pause',
      icon: Icon(switch (state) {
        TransportState.running || TransportState.waiting || TransportState.countIn => Icons.pause,
        TransportState.finished => Icons.replay,
        _ => Icons.play_arrow,
      }),
      onPressed: c.togglePlay,
    ),
  );

  String get _loopLabel => c.loop != null ? 'A-B on' : (widget.loopA != null ? 'Set B' : 'Loop A-B');

  Widget _trainer(BuildContext context) => IconButton(
    tooltip: 'Speed trainer',
    isSelected: c.trainer != null,
    icon: const Icon(Icons.trending_up),
    onPressed: () => showSpeedTrainerDialog(context, c),
  );

  bool get _hasHands => c.piece.roles.length > 1;
  bool get _isPiece => c.request is PieceRequest;
  bool get _isEar => switch (c.request) {
    LessonStepRequest(:final step) => step.kind == StepKind.ear,
    _ => false,
  };

  /// `*` for every hand, a role for one, and the roles joined by `+` for some.
  String get _handsValue => c.played.isEmpty || c.played.containsAll(c.piece.roles) ? '*' : c.played.join('+');
  List<String> get _handsValues => [...c.piece.roles, if (c.played.length > 1 && _handsValue != '*') _handsValue, '*'];
  void _setHands(String v) => c.setPlayed(v == '*' ? c.piece.roles.toSet() : v.split('+').toSet());
  String _handsName(String v) => v == '*' ? 'Both' : v.split('+').map(roleName).join(' + ');

  static const _modeNames = {Mode.wait: 'Wait', Mode.tempo: 'In tempo', Mode.listen: 'Listen'};

  Future<void> _scoreInfo(BuildContext context, String pieceId) async {
    c.pause();
    final db = ProviderScope.containerOf(context, listen: false).read(databaseProvider);
    final piece = await (db.select(db.pieces)..where((t) => t.id.equals(pieceId))).getSingleOrNull();
    if (piece == null || !context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ScoreInfoSheet(piece: piece),
    );
  }

  Widget _full(BuildContext context, ThemeData theme) {
    return SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      child: Row(
        key: _fullRow,
        children: [
          _back(context),
          Text(c.request.title, style: theme.textTheme.titleSmall),
          const SizedBox(width: 12),
          _play(),
          TextButton.icon(onPressed: widget.onLoop, icon: const Icon(Icons.repeat), label: Text(_loopLabel)),
          if (c.loop != null) _trainer(context),
          if (_hasHands)
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [for (final r in _handsValues) ButtonSegment(value: r, label: Text(_handsName(r)))],
              selected: {_handsValue},
              onSelectionChanged: (s) => _setHands(s.first),
            ),
          if (_isPiece) ...[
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
          MicButton(heard: c.micHeard),
          if (c.request case PieceRequest(:final pieceId))
            IconButton(
              key: const Key('scoreInfo'),
              tooltip: 'About this score',
              icon: const Icon(Icons.info_outline),
              onPressed: () => _scoreInfo(context, pieceId),
            ),
          if (_isEar) IconButton(tooltip: 'Replay', icon: const Icon(Icons.hearing), onPressed: c.replay),
          IconButton(tooltip: 'Settings', icon: const Icon(Icons.settings), onPressed: widget.onSettings),
        ],
      ),
    );
  }

  /// The same controls for narrow screens: choices become menus, the rarely used ones go under "More".
  Widget _dense(BuildContext context, ThemeData theme) {
    return LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          _back(context),
          Expanded(
            child: FitBox(
              alignment: Alignment.centerLeft,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(c.request.title, style: theme.textTheme.titleSmall?.copyWith(height: 1.15)),
              ),
            ),
          ),
          const SizedBox(width: 4),
          // Scrolls rather than overflows when even the dense controls are too wide; back, title and More stay put.
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: math.max(0, box.maxWidth - 3 * kMinInteractiveDimension - 4)),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _play(),
                  IconButton(
                    tooltip: _loopLabel,
                    isSelected: c.loop != null || widget.loopA != null,
                    icon: Icon(widget.loopA != null && c.loop == null ? Icons.start : Icons.repeat),
                    selectedIcon: Icon(c.loop != null ? Icons.repeat_on : Icons.start),
                    onPressed: widget.onLoop,
                  ),
                  if (c.loop != null) _trainer(context),
                  if (_hasHands)
                    _ChoiceMenu<String>(
                      key: const Key('hands'),
                      tooltip: 'Hands to play',
                      value: _handsValue,
                      values: _handsValues,
                      name: _handsName,
                      onSelected: _setHands,
                    ),
                  if (_isPiece)
                    _ChoiceMenu<Mode>(
                      key: const Key('modeMenu'),
                      tooltip: 'How the music moves',
                      value: c.mode,
                      values: Mode.values,
                      name: (m) => _modeNames[m]!,
                      onSelected: c.setMode,
                    ),
                  const SizedBox(width: 4),
                  TempoChip(c: c),
                  MicButton(heard: c.micHeard),
                  if (_isEar) IconButton(tooltip: 'Replay', icon: const Icon(Icons.hearing), onPressed: c.replay),
                ],
              ),
            ),
          ),
          MenuAnchor(
            menuChildren: [
              Consumer(
                // The menu's own context goes away when it closes; the dialog needs the toolbar's.
                builder: (_, ref, _) {
                  final on = ref.watch(metronomeProvider).value?.on ?? true;
                  return MenuItemButton(
                    leadingIcon: Icon(on ? Icons.av_timer : Icons.timer_off_outlined),
                    onPressed: () => showMetronomeDialog(context),
                    child: Text(on ? 'Metronome on' : 'Metronome off'),
                  );
                },
              ),
              if (c.request case PieceRequest(:final pieceId))
                MenuItemButton(
                  leadingIcon: const Icon(Icons.info_outline),
                  onPressed: () => _scoreInfo(context, pieceId),
                  child: const Text('About this score'),
                ),
              MenuItemButton(
                leadingIcon: const Icon(Icons.settings),
                onPressed: widget.onSettings,
                child: const Text('Settings'),
              ),
            ],
            builder: (context, menu, _) => IconButton(
              tooltip: 'More',
              icon: const Icon(Icons.more_vert),
              onPressed: () => menu.isOpen ? menu.close() : menu.open(),
            ),
          ),
        ],
      ),
    );
  }
}

/// A one-of-several choice shown as its current value, opening a menu of the others.
class _ChoiceMenu<T> extends StatelessWidget {
  const _ChoiceMenu({
    super.key,
    required this.tooltip,
    required this.value,
    required this.values,
    required this.name,
    required this.onSelected,
  });
  final String tooltip;
  final T value;
  final List<T> values;
  final String Function(T) name;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final v in values)
        MenuItemButton(
          leadingIcon: Icon(v == value ? Icons.check : null),
          onPressed: () => onSelected(v),
          child: Text(name(v)),
        ),
    ],
    builder: (context, menu, _) => Tooltip(
      message: tooltip,
      child: TextButton(
        style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.only(left: 8)),
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
        child: Row(mainAxisSize: MainAxisSize.min, children: [Text(name(value)), const Icon(Icons.arrow_drop_down)]),
      ),
    ),
  );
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

/// Notices that change what the player can do; layout and sound housekeeping stays in the settings.
class _IssueStrip extends ConsumerWidget {
  const _IssueStrip({required this.issues, required this.onClose});
  final List<ConfigIssue> issues;
  final VoidCallback onClose;

  static const _quiet = {
    ConfigRule.compactKeepsTouch,
    ConfigRule.compactThreeViews,
    ConfigRule.echoWithMidiOut,
    ConfigRule.echoWithOwnSound,
  };

  static List<ConfigIssue> shown(List<ConfigIssue> issues) => [
    for (final i in issues)
      if ((i.kind == IssueKind.fix || i.kind == IssueKind.hint) && !_quiet.contains(i.rule)) i,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final canListen = ref.watch(deviceInfoProvider).microphone && !ref.watch(micOnProvider);
    final noInput = issues.any((i) => i.rule == ConfigRule.noInput);
    return Material(
      key: const Key('notices'),
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.only(left: 12),
        child: Row(
          children: [
            const Icon(Icons.info_outline, size: 16),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                issues.map((i) => i.reason).join('  '),
                style: theme.textTheme.bodySmall,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (noInput && canListen)
              TextButton.icon(
                key: const Key('noticeMic'),
                icon: const Icon(Icons.mic, size: 18),
                label: const Text('Listen to me'),
                onPressed: () => toggleMic(context, ref, true),
              ),
            IconButton(
              tooltip: 'Hide',
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              icon: const Icon(Icons.close),
              onPressed: onClose,
            ),
          ],
        ),
      ),
    );
  }
}

/// How far through the piece the music is; tap or drag to move there.
class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.c});
  final SessionController c;

  @override
  Widget build(BuildContext context) {
    final end = c.session?.presentedScore.performanceEnd ?? 0;
    final scheme = Theme.of(context).colorScheme;
    if (end <= 0) return const SizedBox.shrink();
    void seekTo(double x, double width) {
      c.seek(((x / width).clamp(0.0, 1.0) * end).round());
      c.position.value = c.session?.positionTicks ?? c.position.value;
    }

    return LayoutBuilder(
      builder: (context, box) => GestureDetector(
        key: const Key('progress'),
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => seekTo(d.localPosition.dx, box.maxWidth),
        onHorizontalDragUpdate: (d) => seekTo(d.localPosition.dx, box.maxWidth),
        child: SizedBox(
          height: 10,
          child: Align(
            alignment: Alignment.topCenter,
            child: ValueListenableBuilder(
              valueListenable: c.position,
              builder: (context, pos, _) => LinearProgressIndicator(
                value: (pos / end).clamp(0.0, 1.0),
                minHeight: 4,
                backgroundColor: scheme.surfaceContainerHighest,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
