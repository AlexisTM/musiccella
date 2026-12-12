import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:audio_io/audio_io.dart' show MicStream;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:midi_io/midi_io.dart';
import 'package:practice_engine/practice_engine.dart';
import 'package:score_io/score_io.dart';
import 'package:score_model/score_model.dart';

import '../curriculum/course.dart';
import '../data/library_repository.dart';
import '../data/repositories.dart';
import '../platform/device_info.dart';
import '../state/guitar.dart';
import '../state/metronome.dart';
import '../state/providers.dart';
import '../state/heard_notes.dart';
import '../state/services.dart';
import '../theme.dart';
import '../views/keyboard.dart';
import 'play_request.dart';

const accompanimentRole = 'acc';
const touchSource = 'touch';

/// Everything a player needs before the session can be built.
class PreparedPiece {
  const PreparedPiece({
    required this.score,
    required this.partId,
    required this.roles,
    required this.defaultPlayed,
    required this.defaultAccompanied,
    required this.mode,
    required this.step,
    required this.requested,
    required this.skills,
    this.tempoScale = 1.0,
    this.targetTempo = 1.0,
  });

  final Score score;
  final PartId partId;

  /// Roles of the played part that the user can choose between.
  final List<RoleId> roles;
  final Set<RoleId> defaultPlayed;
  final Set<RoleId> defaultAccompanied;
  final Mode mode;
  final StepOptions step;
  final SessionConfig requested;
  final List<String> skills;

  /// Tempo the session opens at.
  final double tempoScale;

  /// Tempo the piece is meant to be played at: 100%, or a lesson step's own.
  final double targetTempo;

  PreparedPiece withScore(Score s, {Set<RoleId>? defaultAccompanied}) => PreparedPiece(
    score: s,
    partId: partId,
    roles: roles,
    defaultPlayed: defaultPlayed,
    defaultAccompanied: defaultAccompanied ?? this.defaultAccompanied,
    mode: mode,
    step: step,
    requested: requested,
    skills: skills,
    tempoScale: tempoScale,
    targetTempo: targetTempo,
  );
}

/// Places the played part on the neck. Accompaniment merged into it keeps its notes, so it never takes a string
/// from what the player plays; notes the neck can't take become accompaniment.
Future<Score> placeOnNeck(Score score, PartId playId, GuitarTuning tuning) async {
  final part = score.part(playId);
  final own = [
    for (final n in part.notes)
      if (n.role != accompanimentRole) n,
  ];
  final backing = [
    for (final n in part.notes)
      if (n.role == accompanimentRole) n,
  ];
  final alone = score.copyWith(parts: [part.copyWith(notes: own)]);
  final job = (GuitarArranger(tuning: tuning), alone);
  // Long pieces take a noticeable moment to place, so they leave the UI isolate.
  final placed = own.length > 1500 ? await compute(_arrange, job) : _arrange(job);
  final arranged = placed.parts.single;
  final notes = [for (final n in arranged.notes) n.fret == null ? n.copyWith(role: accompanimentRole) : n, ...backing]
    ..sort((a, b) => a.start != b.start ? a.start.compareTo(b.start) : a.pitch.compareTo(b.pitch));
  // The arranged staves carry the heads moved with octave folds.
  return score.mapParts((p) => p.id == playId ? p.copyWith(notes: notes, staves: arranged.staves) : p);
}

Score _arrange((GuitarArranger, Score) job) => job.$1.arrange(job.$2);

class SessionController extends ChangeNotifier {
  SessionController(this._ref, this.request) : _micService = _ref.read(micServiceProvider);

  static const tempoStep = 0.05;

  final WidgetRef _ref;
  final MicService _micService;
  LightSink? _lights;
  final PlayRequest request;

  late PreparedPiece piece;
  late InstrumentProfile profile;
  late ResolvedConfig config;
  List<ConfigIssue> issues = const [];
  SessionConfig requested = SessionConfig.defaults;
  late Mode mode;

  /// What the user picked; [mode] is what the resolver made of it.
  late Mode requestedMode;
  late Set<RoleId> played;
  double tempoScale = 1.0;
  TickRange? loop;
  SpeedTrainer? trainer;
  LayoutClass layoutClass = LayoutClass.regular;
  double keyWidthMm = 20;

  PracticeSession? session;
  SessionResult? result;
  String? error;
  bool ready = false;

  /// Ear steps: phase 1 listens, phase 2 asks the learner to play it back.
  int earPhase = 1;

  final position = ValueNotifier<double>(0);
  final highlights = ValueNotifier(const KeyHighlights());
  final noteColours = ValueNotifier<Map<NoteEventId, Color>>(const {});
  final expectedNotifier = ValueNotifier<Set<int>>(const {});
  final heardNotifier = ValueNotifier<int?>(null);

  /// What the microphone heard last, for the player to check it hears them right.
  final micHeard = HeardNotes();
  final transport = ValueNotifier<TransportState>(TransportState.stopped);

  Ticker? _ticker;
  final _subs = <StreamSubscription<Object?>>[];
  final _flash = <int, (Color, DateTime)>{};
  final _touchDown = <int>{};
  SoundSink _sound = const NullSink();
  MicStream? _mic;
  DateTime? _startedAt;
  Map<int, List<NoteEvent>> _byPitch = const {};
  var _colours = <NoteEventId, Color>{};
  int _buildGen = 0;
  int _retuneGen = 0;
  bool _disposed = false;
  bool _watchedRecorded = false;
  late Score _unplaced;

  DeviceInfo get _device => _ref.read(deviceInfoProvider);

  Future<void> load() async {
    try {
      profile = await _ref.read(activeInstrumentProvider.future);
      piece = await _prepare();
      _unplaced = piece.score;
      if (profile.fretted) piece = _placed(await placeOnNeck(piece.score, piece.partId, await _tuning()));
      if (profile.id == 'recorder') {
        final line = const RecorderArranger().arrange(
          piece.score,
          piece.partId,
          profile.range,
          accompaniment: accompanimentRole,
        );
        piece = _placed(line);
      }
      mode = requestedMode = piece.mode;
      played = {...piece.defaultPlayed};
      tempoScale = piece.tempoScale;
      requested = piece.requested;
      ready = true;
    } on Object catch (e) {
      error = '$e';
    }
    if (_disposed) return;
    notifyListeners();
  }

  Future<GuitarTuning> _tuning() async => (await _ref.read(guitarProvider.future)).tuning;

  PreparedPiece _placed(Score s) {
    final leftOver = s.part(piece.partId).notes.any((n) => n.role == accompanimentRole);
    return piece.withScore(s, defaultAccompanied: leftOver ? {...piece.defaultAccompanied, accompanimentRole} : null);
  }

  /// Places the piece again for a new tuning; true when the caller should rebuild the session.
  Future<bool> retune() async {
    if (!ready || !profile.fretted) return false;
    final gen = ++_retuneGen;
    try {
      final p = await _ref.read(activeInstrumentProvider.future);
      final placed = await placeOnNeck(_unplaced, piece.partId, await _tuning());
      if (gen != _retuneGen || _disposed) return false;
      profile = p;
      piece = _placed(placed);
      return true;
    } on Object catch (e) {
      if (gen != _retuneGen || _disposed) return false;
      error = '$e';
      notifyListeners();
      return false;
    }
  }

  Future<PreparedPiece> _prepare() async {
    final assigner = const RoleAssigner();
    final phone =
        _device.formFactor(
          WidgetsBinding.instance.platformDispatcher.views.first.physicalSize /
              WidgetsBinding.instance.platformDispatcher.views.first.devicePixelRatio,
        ) ==
        FormFactor.phone;
    switch (request) {
      case final LessonStepRequest r:
        final step = r.step;
        var score = AbcImporter().read(Uint8List.fromList(utf8.encode(step.abc ?? _silentAbc)), name: 'step.abc');
        final partId = score.parts.first.id;
        score = assigner.assign(
          score,
          profile,
          staffRoles: step.staffRoles == null ? null : {partId: step.staffRoles!},
        );
        final roles = score.parts.first.roles.where((r) => r != unassignedRole).toList();
        var cfg = SessionConfig.defaults.copyWith(fallingNotes: false, staff: true, visualizer: true);
        cfg = _applyPartial(cfg, r.lesson.config);
        cfg = _applyPartial(cfg, step.config);
        if (step.kind == StepKind.intro) cfg = cfg.copyWith(autoplay: AutoplayMode.all);
        return PreparedPiece(
          score: score,
          partId: partId,
          roles: roles,
          defaultPlayed: step.play.toSet(),
          defaultAccompanied: step.accompany.toSet(),
          mode: step.kind == StepKind.ear ? Mode.listen : step.mode,
          step: step.options,
          requested: cfg,
          skills: step.skills,
          tempoScale: step.tempoScale,
          targetTempo: step.tempoScale,
        );
      case final PieceRequest r:
        final repo = _ref.read(libraryRepoProvider);
        final raw = await repo.load(r.pieceId);
        final mapping = await repo.mapping(r.pieceId);
        final score = assigner.assign(
          raw,
          profile,
          staffRoles: {
            for (final m in mapping)
              if (m.staffRoles != null) m.partId: m.staffRoles!,
          },
        );
        final playId = mapping.firstWhere((m) => m.mode == PartMode.play, orElse: () => mapping.first).partId;
        final accompanyIds = {
          for (final m in mapping)
            if (m.mode == PartMode.accompany && m.partId != playId) m.partId,
        };
        final merged = _withAccompaniment(score, playId, accompanyIds);
        final roles = score.part(playId).roles.where((r) => r != unassignedRole).toList();
        final saved = await _ref.read(presetRepoProvider).lastUsed(r.pieceId);
        final cfg =
            saved ??
            (phone
                ? SessionConfig.defaults.copyWith(staff: false, fallingNotes: true, visualizer: true)
                : SessionConfig.defaults);
        return PreparedPiece(
          score: merged,
          partId: playId,
          roles: roles,
          defaultPlayed: roles.toSet(),
          defaultAccompanied: {if (accompanyIds.isNotEmpty) accompanimentRole},
          mode: Mode.values.asNameMap()[await _ref.read(databaseProvider).setting(_pieceModeKey)] ?? Mode.wait,
          step: const StepOptions(),
          requested: cfg,
          skills: [for (final role in roles) 'role:$role'],
        );
      case final DrillRequest r:
        final cfg = phone ? SessionConfig.defaults.copyWith(fallingNotes: false) : SessionConfig.defaults;
        return PreparedPiece(
          score: r.score,
          partId: r.score.parts.first.id,
          roles: [r.role],
          defaultPlayed: {r.role},
          defaultAccompanied: const {},
          mode: Mode.tempo,
          step: const StepOptions(),
          requested: cfg,
          skills: r.skills,
        );
    }
  }

  static const _silentAbc = 'X:1\nT:Rest\nM:4/4\nL:1/4\nK:C\nz4|\n';

  /// Other parts set to "hear" ride along in the played part under one role,
  /// so the session schedules them with the accompaniment.
  static Score _withAccompaniment(Score s, PartId playId, Set<PartId> accompany) {
    if (accompany.isEmpty) return s;
    final extra = <NoteEvent>[
      for (final p in s.parts)
        if (accompany.contains(p.id))
          for (final n in p.notes) n.copyWith(role: accompanimentRole, staff: -1),
    ];
    return s.mapParts(
      (p) => p.id != playId
          ? p
          : p.copyWith(
              notes: [...p.notes, ...extra]..sort((a, b) => a.start != b.start ? a.start - b.start : a.pitch - b.pitch),
            ),
    );
  }

  static SessionConfig _applyPartial(SessionConfig base, Map<String, Object?> partial) {
    if (partial.isEmpty) return base;
    return SessionConfig.fromJson({...base.toJson(), ...partial});
  }

  Future<Capabilities> capabilities() async {
    final midi = _ref.read(midiProvider);
    final device = _device;
    final c = midi.connection;
    return Capabilities(
      midiIn: c == null
          ? null
          : InputCapabilities.midi.copyWith(
              timestamped: c.capabilities.timestampedIn,
              makesOwnSound: midi.makesOwnSound,
            ),
      micAvailable: await _micService.available(),
      touchAvailable: device.touch && !device.tv,
      keyWidthMm: keyWidthMm,
      visualizerHasLanes: profile.lanes() != null,
      keyLightDriver: midi.lights != null,
      keyLightsAudible: midi.lights?.audible ?? false,
      midiOutAvailable: c != null && c.device.hasOutput,
    );
  }

  /// Resolves the requested switches for the current hardware and screen.
  Future<void> resolve() async {
    // The metronome is one setting for the whole app, not per piece.
    final on = (await _ref.read(metronomeProvider.future)).on;
    // Like the metronome, the mic is the player's choice for every piece.
    final mic = await _ref.read(inputDeviceProvider.future) == 'mic';
    if (_disposed) return;
    final sounding = {...requested.sounding}..remove(Sounding.metronome);
    final r = ConfigResolver.resolve(
      requested.copyWith(sounding: {...sounding, if (on) Sounding.metronome}, mic: mic),
      await capabilities(),
      layoutClass,
      requestedMode,
    );
    config = r.config;
    issues = r.issues;
    mode = config.mode;
  }

  /// Returns false when a newer build or dispose superseded this one, or it failed.
  Future<bool> build() async {
    final gen = ++_buildGen;
    bool stale() => _disposed || gen != _buildGen;
    try {
      await _teardown();
      if (stale()) return false;
      await resolve();
      if (stale()) return false;
      final hub = _ref.read(clockHubProvider);
      final midi = _ref.read(midiProvider);
      switch (config.sound) {
        case SoundOutput.speakerSynth:
          final (clock, sink) = await _ref.read(audioServiceProvider).speaker();
          if (stale()) return false;
          hub.current = clock;
          _sound = sink;
        case SoundOutput.midiOut:
          hub.current = _ref.read(monotonicClockProvider);
          final c = midi.connection;
          final latency = c == null
              ? null
              : await _ref.read(latencyRepoProvider).get(c.device.name, LatencyDirection.midiOut);
          if (stale()) return false;
          _sound = c != null
              ? MidiOutSink(c, latency: latency ?? MidiOutSink.defaultLatency, avoidChannels: c.transmitChannels)
              : const NullSink();
        case SoundOutput.none:
          hub.current = _ref.read(monotonicClockProvider);
          _sound = const NullSink();
      }
      if (config.mic) {
        if (_mic == null) {
          final m = await _micService.open();
          if (m != null) {
            if (_mic != null || stale()) {
              await _micService.close();
            } else {
              _mic = m;
            }
          }
        }
      } else if (_mic != null) {
        _mic = null;
        await _micService.close();
      }
      if (stale()) return false;
      final sources = <SourceId, InputCapabilities>{};
      if (config.midiIn && midi.connection != null) {
        final c = midi.connection!;
        sources['midi:${c.device.id}'] = InputCapabilities.midi.copyWith(
          timestamped: c.capabilities.timestampedIn,
          makesOwnSound: midi.makesOwnSound,
        );
      }
      if (config.touch) sources[touchSource] = InputCapabilities.touch;
      if (config.mic) {
        if (_mic != null) {
          sources['mic'] = InputCapabilities.mic;
        } else {
          issues = [
            ...issues,
            const ConfigIssue(
              target: ConfigSwitch.mic,
              kind: IssueKind.hint,
              reason: 'The microphone could not be opened.',
              rule: ConfigRule.micUnavailable,
            ),
          ];
        }
      }

      final step =
          mode == Mode.wait && request is LessonStepRequest && (request as LessonStepRequest).step.kind == StepKind.ear
          ? piece.step
          : StepOptions(
              anyPitch: piece.step.anyPitch,
              hideNotes: false,
              forceJudgeOrnaments: piece.step.forceJudgeOrnaments,
              revealAfterFailures: piece.step.revealAfterFailures,
              stars: piece.step.stars,
              countInBars: piece.step.countInBars,
            );

      final s = PracticeSession(
        score: piece.score,
        selection: PracticeSelection(
          partId: piece.partId,
          played: played,
          accompanied: {...piece.defaultAccompanied, ...piece.roles.where((r) => !played.contains(r))},
          loop: loop,
        ),
        config: config,
        clock: hub,
        sources: sources,
        step: step,
        tempoScale: tempoScale,
        range: profile.visualizer == VisualizerKind.keyboard ? profile.range : null,
        sound: _sound,
        lights: _lights = config.highlightPhysical == HighlightPhysical.expected && midi.lights != null
            ? LightAdapter(midi.lights!)
            : null,
      );
      session = s;
      _indexPitches(s.presentedScore);

      if (config.midiIn && midi.connection != null) {
        _subs.add(midi.connection!.notes.listen(_userInput));
        _subs.add(midi.connection!.controls.listen((c) => session?.control(c)));
      }
      if (config.mic) {
        if (_mic != null) {
          _mic!.setInstrument(
            profile.range,
            polyphonic: profile.polyphonic,
            stretchCentsPerOctave: profile.stretchCentsPerOctave,
          );
          _subs.add(
            _mic!.notes.listen((n) {
              micHeard.add(n);
              _userInput(n);
            }),
          );
        }
      }
      _subs.add(s.feedback.listen(_onFeedback));
      if (trainer != null && loop != null) s.setSpeedTrainer(trainer);
      _colours = {};
      noteColours.value = const {};
      result = null;
      _watchedRecorded = false;
      position.value = s.positionTicks;
      transport.value = s.state;
      notifyListeners();
      return true;
    } on Object catch (e) {
      if (stale()) return false;
      error = '$e';
      notifyListeners();
      return false;
    }
  }

  void _indexPitches(Score score) {
    final map = <int, List<NoteEvent>>{};
    for (final p in score.parts) {
      if (p.id != piece.partId) continue;
      for (final n in p.notes) {
        if (played.contains(n.role)) (map[n.pitch] ??= []).add(n);
      }
    }
    for (final l in map.values) {
      l.sort((a, b) => a.start - b.start);
    }
    _byPitch = map;
  }

  RoleId _roleOfExpected(int pitch) {
    final list = _byPitch[pitch];
    if (list == null || list.isEmpty) {
      return played.isNotEmpty ? played.first : piece.roles.firstOrNull ?? unassignedRole;
    }
    final at = position.value;
    var lo = 0;
    var hi = list.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (list[mid].start < at) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo == list.length) return list.last.role;
    if (lo == 0) return list.first.role;
    final before = list[lo - 1];
    final after = list[lo];
    return at - before.start <= after.start - at ? before.role : after.role;
  }

  Color roleColour(RoleId id) => id == accompanimentRole ? const Color(0xFF8A8F98) : Color(profile.role(id).colour);

  void _userInput(NoteInput n) {
    final s = session;
    if (s == null) return;
    if (n.pitch != null && n.on) heardNotifier.value = n.pitch;
    s.input(n);
  }

  /// On-screen key pressed or released.
  void touchKey(int pitch, bool down) {
    if (down) {
      _touchDown.add(pitch);
    } else {
      _touchDown.remove(pitch);
    }
    final hub = _ref.read(clockHubProvider);
    final now = hub.now();
    if (config.sounding.contains(Sounding.userEcho)) {
      if (down) {
        _sound.scheduleNoteOn(pitch, 90, now);
      } else {
        _sound.scheduleNoteOff(pitch, now);
      }
    }
    if (config.touch) {
      _userInput(NoteInput(pitch: pitch, at: now, on: down, velocity: 90, source: touchSource));
    }
  }

  void _onFeedback(FeedbackEvent e) {
    switch (e) {
      case NoteJudged(:final verdict):
        final c = switch (verdict) {
          NoteVerdict(pitch: PitchVerdict.wrong) ||
          NoteVerdict(pitch: PitchVerdict.wrongOctave) => FeedbackColours.wrong,
          NoteVerdict(onset: OnsetVerdict.missed) => FeedbackColours.missed,
          NoteVerdict(onset: OnsetVerdict.early) || NoteVerdict(onset: OnsetVerdict.late) => FeedbackColours.early,
          _ => FeedbackColours.good,
        };
        // A new view over the same map: painters compare identity, and copying is O(n) per note.
        _colours[verdict.note] = c;
        noteColours.value = UnmodifiableMapView(_colours);
      case WrongNote(:final pitch):
        if (pitch != null) _flash[pitch] = (FeedbackColours.wrong, DateTime.now());
      case TempoChanged(:final scale):
        tempoScale = scale;
        notifyListeners();
      case GroupSatisfied():
      case GroupRevealed():
        break;
      case Finished(result: final r):
        unawaited(
          _finish(r).catchError((Object e) {
            if (_disposed) return;
            error = '$e';
            notifyListeners();
          }),
        );
    }
  }

  Future<void> _finish(SessionResult r) async {
    if (request is LessonStepRequest && (request as LessonStepRequest).step.kind == StepKind.ear && earPhase == 1) {
      earPhase = 2;
      requestedMode = Mode.wait;
      if (await build()) start();
      return;
    }
    if (_disposed) return;
    result = r;
    _ticker?.stop();
    notifyListeners();
    if (mode == Mode.listen) return;
    final progress = _ref.read(progressRepoProvider);
    final presets = _ref.read(presetRepoProvider);
    final req = request;
    await progress.record(
      pieceId: req is PieceRequest ? req.pieceId : null,
      lessonId: req is LessonStepRequest ? req.lesson.id : null,
      stepIndex: req is LessonStepRequest ? req.stepIndex : null,
      mode: mode,
      tempoScale: tempoScale,
      startedAt: _startedAt ?? DateTime.now(),
      duration: DateTime.now().difference(_startedAt ?? DateTime.now()),
      result: r,
      skills: piece.skills,
    );
    if (req is PieceRequest) await presets.saveLastUsed(req.pieceId, requested);
  }

  /// Lesson intro steps are watched, not graded, but still count as done.
  Future<void> markWatched() async {
    final req = request;
    if (req is! LessonStepRequest || req.step.kind != StepKind.intro || _watchedRecorded) return;
    _watchedRecorded = true;
    try {
      await _ref
          .read(progressRepoProvider)
          .record(
            lessonId: req.lesson.id,
            stepIndex: req.stepIndex,
            mode: Mode.listen,
            tempoScale: tempoScale,
            startedAt: _startedAt ?? DateTime.now(),
            duration: Duration.zero,
            result: SessionResult(
              accuracy: 1,
              timingHistogram: const {},
              verdicts: const [],
              stars: 3,
              extras: 0,
              recording: const [],
            ),
            skills: const [],
          );
    } catch (_) {
      // Lets the next call try the write again.
      _watchedRecorded = false;
      rethrow;
    }
  }

  void attachTicker(TickerProvider vsync) {
    _ticker?.dispose();
    _ticker = vsync.createTicker(_onFrame);
  }

  void _onFrame(Duration _) {
    final s = session;
    if (s == null) return;
    s.tick();
    position.value = s.positionTicks;
    if (transport.value != s.state) transport.value = s.state;
    final expected = s.expectedPitches;
    if (!setEquals(expected, expectedNotifier.value)) {
      expectedNotifier.value = expected;
      _mic?.setExpected(expected);
    }
    final now = DateTime.now();
    _flash.removeWhere((_, v) => now.difference(v.$2) > const Duration(milliseconds: 350));
    final hv = config.highlightVirtual;
    final showExpected =
        !(piece.step.hideNotes && earPhase == 2) && (hv == HighlightVirtual.expected || hv == HighlightVirtual.both);
    final showPressed = hv == HighlightVirtual.pressed || hv == HighlightVirtual.both;
    final next = KeyHighlights(
      expected: showExpected ? {for (final p in s.cuedPitches) p: roleColour(_roleOfExpected(p))} : const {},
      pressed: showPressed ? {...s.pressedPitches, ..._touchDown} : const {},
      flash: {for (final e in _flash.entries) e.key: e.value.$1},
    );
    final cur = highlights.value;
    if (!mapEquals(next.expected, cur.expected) ||
        !setEquals(next.pressed, cur.pressed) ||
        !mapEquals(next.flash, cur.flash)) {
      highlights.value = next;
    }
  }

  void start() {
    final s = session;
    if (s == null || _disposed) return;
    _startedAt = DateTime.now();
    s.start();
    if (!(_ticker?.isActive ?? true)) _ticker?.start();
    transport.value = s.state;
  }

  void pause() {
    session?.pause();
    _ticker?.stop();
    _sound.allNotesOff();
    transport.value = session?.state ?? TransportState.paused;
  }

  void resume() {
    session?.resume();
    if (!(_ticker?.isActive ?? true)) _ticker?.start();
    transport.value = session?.state ?? TransportState.running;
  }

  void togglePlay() {
    switch (session?.state) {
      case TransportState.running || TransportState.waiting || TransportState.countIn:
        pause();
      case TransportState.paused:
        resume();
      default:
        restart();
    }
  }

  Future<void> restart() async {
    earPhase = 1;
    if (request is LessonStepRequest && (request as LessonStepRequest).step.kind == StepKind.ear) {
      requestedMode = Mode.listen;
    }
    if (await build()) start();
  }

  void seek(Tick t) => session?.seek(t);

  double get targetTempo => piece.targetTempo;

  void setTempoScale(double v) {
    tempoScale = Transport.clampScale(v);
    session?.setTempoScale(tempoScale);
    notifyListeners();
  }

  /// Moves the tempo [steps] of 5% on the 5% grid.
  void nudgeTempo(int steps) => setTempoScale(((tempoScale / tempoStep).round() + steps) * tempoStep);

  void resetTempo() => setTempoScale(targetTempo);

  /// Runs [t] on the A-B loop; the session moves the tempo and reports it back.
  void setSpeedTrainer(SpeedTrainer? t) {
    trainer = t;
    session?.setSpeedTrainer(t);
    notifyListeners();
  }

  void setLoop(TickRange? r) {
    loop = r;
    session?.setLoop(r);
    if (r == null && trainer != null) setSpeedTrainer(null);
    notifyListeners();
  }

  Future<void> setPlayed(Set<RoleId> roles) async {
    if (roles.isEmpty) return;
    played = roles;
    await build();
  }

  /// The mode library pieces open in: the last one picked for any piece.
  static const _pieceModeKey = 'pieceMode';

  /// Switches mode where the music is; it keeps playing, and Listen starts right away.
  Future<void> setMode(Mode m) async {
    final s = session;
    final state = s?.state;
    final playing =
        state == TransportState.running || state == TransportState.waiting || state == TransportState.countIn;
    final at = state == null || state == TransportState.stopped || state == TransportState.finished
        ? null
        : s!.positionTicks.round();
    requestedMode = m;
    if (request is LessonStepRequest && (request as LessonStepRequest).step.kind == StepKind.ear) {
      earPhase = m == Mode.listen ? 1 : 2;
    }
    if (request is PieceRequest) unawaited(_ref.read(databaseProvider).putSetting(_pieceModeKey, m.name));
    if (!await build()) return;
    if (at != null) seek(at);
    if (playing || m == Mode.listen) start();
  }

  Future<void> updateRequested(SessionConfig c) async {
    requested = c;
    await build();
  }

  /// Plays the phrase again without judging (ear steps).
  void replay() {
    final s = session;
    if (s == null) return;
    final hub = _ref.read(clockHubProvider);
    var start = hub.now() + const Duration(milliseconds: 250);
    final sound = _sound;
    if (sound is RenderHorizon) {
      final earliest = sound.earliestOnTime;
      if (earliest > start) start = earliest;
    }
    final score = s.presentedScore;
    final tempo = score.tempoMap;
    final from = loop == null ? 0.0 : tempo.secondsAt(loop!.start);
    for (final p in score.parts) {
      if (p.id != piece.partId) continue;
      for (final n in p.notes) {
        if (!played.contains(n.role)) continue;
        if (loop != null && (n.start < loop!.start || n.start >= loop!.end)) continue;
        final on = start + Duration(microseconds: ((tempo.secondsAt(n.start) - from) * 1e6 / tempoScale).round());
        final off = start + Duration(microseconds: ((tempo.secondsAt(n.end) - from) * 1e6 / tempoScale).round());
        _sound.scheduleNoteOn(n.pitch, n.velocity, on);
        _sound.scheduleNoteOff(n.pitch, off);
      }
    }
  }

  Future<void> _teardown() async {
    final subs = [..._subs];
    _subs.clear();
    await Future.wait(subs.map((s) => s.cancel()));
    session?.stop();
    session = null;
    _sound.allNotesOff();
    _lights?.allOff();
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker?.dispose();
    unawaited(_teardown());
    if (_mic != null) {
      _mic = null;
      unawaited(_micService.close());
    }
    position.dispose();
    highlights.dispose();
    noteColours.dispose();
    expectedNotifier.dispose();
    heardNotifier.dispose();
    micHeard.dispose();
    transport.dispose();
    super.dispose();
  }
}
