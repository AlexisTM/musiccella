import 'dart:async';
import 'dart:math' as math;

import 'package:score_model/score_model.dart';

import '../config/config.dart';
import 'groups.dart';
import 'lights.dart';
import 'options.dart';
import 'range.dart';
import 'speed_trainer.dart';
import 'transport.dart';
import 'verdict.dart';
import 'windows.dart';

part 'autoplay.dart';

const _chordSpread = Duration(milliseconds: 50);
const _onsetsTogether = Duration(milliseconds: 300);
const _brushLength = Duration(milliseconds: 50);
const _brushVelocity = 20;
const _lightGap = Duration(milliseconds: 80);
const _lightLeadMin = Duration(milliseconds: 150);
const _lightLeadMax = Duration(seconds: 1);
const _holdShare = 0.7;
const _flawWeight = 0.25;

enum _Phase { stopped, active, paused, finished }

enum _OutKind { off, cc, click, on }

class _Out {
  _Out(this.tick, this.kind, this.s, {this.pitch = 0, this.value = 0, this.channel = 0});
  final Tick tick;
  final _OutKind kind;

  /// Score seconds of [tick].
  final double s;
  final int pitch;
  final int value;
  final int channel;
}

class _Onset {
  _Onset(this.at, this.source, {required this.releases, this.ambiguous = false, this.pitch});
  final Timestamp at;
  final SourceId source;
  final bool releases;
  final bool ambiguous;
  final int? pitch;
}

class _Wrong {
  _Wrong(this.input, this.octaveReliable);
  final NoteInput input;
  final bool octaveReliable;
}

class _Judge {
  _Judge(this.note);
  final NoteEvent note;
  bool matched = false;
  _Wrong? wrong;
}

/// State of one group occurrence (a group in one loop pass).
class _Run {
  _Run(this.occ, this.group) : notes = [for (final n in group.notes) _Judge(n)];
  final int occ;
  final NoteGroup group;
  final List<_Judge> notes;
  bool firstTry = true;
  int failures = 0;
  bool revealed = false;
  Timestamp? anyPitchAt;
  final fresh = <int, _Onset>{};
}

class _Record {
  _Record(this.note, this.verdict, {required this.scored, required this.original});
  final NoteEvent note;
  NoteVerdict verdict;
  final bool scored;
  final int original;
}

class _HoldWatch {
  _HoldWatch(this.record, this.source, this.pitch, this.targetU);
  final _Record record;
  final SourceId source;
  final int pitch;
  final double targetU;
  bool pedalHeld = false;
}

class _Lit {
  _Lit(this.pitch, this.role, this.on, this.off, this.occ, this.note);
  final int pitch;
  final RoleId role;
  Timestamp on;
  Timestamp off;
  final int occ;
  final NoteEventId note;
  bool offSent = false;
}

/// Something handed to the sound sink, kept until it is due so a tempo
/// change can take it back.
class _Sent {
  _Sent(this.at, this.u, this.undo);
  final Timestamp at;
  final double u;
  final void Function() undo;
}

/// Judged results of one loop pass, for the speed trainer.
class _PassTally {
  int expected = 0;
  int correct = 0;
  int extras = 0;
  int groups = 0;
  int firstTry = 0;
}

/// Walks a score with the transport, judges inputs against the expected
/// notes, and schedules accompaniment, autoplay, metronome and key lights.
class PracticeSession {
  PracticeSession({
    required Score score,
    required this.selection,
    required this.config,
    required this.clock,
    Map<SourceId, InputCapabilities> sources = const {},
    this.step = const StepOptions(),
    double tempoScale = 1,
    PitchRange? range,
    this.sound = const NullSink(),
    this.lights,
  }) : _original = score {
    final adaptation = range == null
        ? RangeAdaptation(
            presented: score,
            originalPitch: {for (final n in score.part(selection.partId).notes) n.id: n.pitch},
            appPlays: const {},
          )
        : RangeAdapter.adapt(score, selection.partId, range, config.outOfRange, played: selection.played);
    presentedScore = adaptation.presented;
    _originalPitch = adaptation.originalPitch;
    appPlays = Set.unmodifiable(adaptation.appPlays);

    final judgeOrnaments = config.judgeOrnaments || step.forceJudgeOrnaments;
    final part = presentedScore.part(selection.partId);
    final dropped = <NoteEvent>[];
    groups = List.unmodifiable(
      buildGroups(
        part.notes.where(
          (n) => selection.played.contains(n.role) && !appPlays.contains(n.id) && (judgeOrnaments || !n.ornament),
        ),
        presentedScore.tempoMap,
        dropped: dropped,
      ),
    );
    final grouped = {
      for (final g in groups)
        for (final n in g.notes) n.id,
    };
    _ignorable = [
      for (final p in presentedScore.parts)
        for (final n in p.notes)
          if (p.id != selection.partId || !grouped.contains(n.id)) n,
    ]..sort((a, b) => a.start - b.start);
    for (final n in _ignorable) {
      if (n.duration > _ignorableMaxLength) _ignorableMaxLength = n.duration;
    }

    _transport = Transport(presentedScore.tempoMap, scale: tempoScale);
    _setLoopIndices(selection.loop);
    _transport.setLoop(selection.loop);
    _startTick = selection.loop?.start ?? 0;

    final hasAutoplay = config.autoplay != AutoplayMode.off && mode != Mode.listen;
    _sources = {...sources, if (hasAutoplay) AutoplaySource.sourceId: InputCapabilities.autoplay};
    _outs = _buildOutputs();
    var end = 0;
    for (final g in groups) {
      end = math.max(end, g.end);
    }
    for (final o in _outs) {
      if (o.kind == _OutKind.off) end = math.max(end, o.tick);
    }
    _endTick = end > 0 ? end : presentedScore.performanceEnd;
    _autoplay = hasAutoplay ? AutoplaySource(this) : null;
  }

  /// How far ahead of the clock sound and lights are scheduled.
  static const lookahead = Duration(milliseconds: 150);

  final Score _original;
  final PracticeSelection selection;
  final ResolvedConfig config;
  final MasterClock clock;
  final StepOptions step;
  final LightSink? lights;
  final SoundSink sound;

  /// The score as shown and judged, after range adaptation.
  late final Score presentedScore;

  /// Notes the app sounds itself because they are out of range.
  late final Set<NoteEventId> appPlays;

  /// Expected note groups of the played roles, in order.
  late final List<NoteGroup> groups;

  late final Map<NoteEventId, int> _originalPitch;
  late final List<NoteEvent> _ignorable;
  int _ignorableMaxLength = 0;
  final _sounding = <int>[];
  int _soundingNext = 0;
  double _soundingPos = double.negativeInfinity;
  late final Transport _transport;
  late final Map<SourceId, InputCapabilities> _sources;
  late final List<_Out> _outs;
  late final Tick _endTick;
  late final AutoplaySource? _autoplay;

  final _feedback = StreamController<FeedbackEvent>.broadcast(sync: true);
  _Phase _phase = _Phase.stopped;
  int _generation = 0;
  Tick _startTick = 0;
  Tick _runStart = 0;
  int? _loopFirst;

  final _runs = <int, _Run>{};
  int? _currentOcc;
  int? _finalizeOcc;
  int _pastBefore = 0;
  Timestamp? _lastAnyOnset;

  final _history = <_Record>[];
  final _latest = <NoteEventId, _Record>{};
  final _verdictMap = <NoteEventId, NoteVerdict>{};
  final _watches = <_HoldWatch>[];
  int _extras = 0;
  int _waitGroups = 0;
  int _waitFirstTry = 0;
  final _revealed = <int>{};

  final _down = <(SourceId, int), Timestamp>{};
  final _recentOnsets = <int, Timestamp>{};
  final _pendingBrush = <NoteInput>[];
  bool _pedal = false;

  double _schedU = 0;
  final _sent = <_Sent>[];
  final _countIn = <({double u, bool accent})>[];
  final _activeOut = <(int, int), Timestamp>{};
  final _sustainChannels = <int>{};

  int? _lightOcc;
  final _lit = <_Lit>[];
  final _lightOffAt = <int, Timestamp>{};

  SpeedTrainer? _trainer;
  TrainerState? _trainerState;
  int _trainerFrom = 0;
  int _passesDone = 0;
  final _tallies = <int, _PassTally>{};

  final _pendingFeedback = <FeedbackEvent>[];
  int _depth = 0;
  bool _delivering = false;

  Mode get mode => config.mode;

  Stream<FeedbackEvent> get feedback => _feedback.stream;

  Map<NoteEventId, NoteVerdict> get verdicts => Map.unmodifiable(_verdictMap);

  double get tempoScale => _transport.scale;

  SpeedTrainer? get speedTrainer => _trainer;

  TrainerState? get trainerState => _trainerState;

  TickRange? get loop => _transport.loop;

  /// Indices into [groups] revealed after failed tries (ear steps).
  Set<int> get revealedGroups => Set.unmodifiable(_revealed);

  /// The group wait mode is holding for, if any.
  NoteGroup? get currentGroup => _currentOcc == null ? null : _groupOf(_currentOcc!);

  TransportState get state {
    switch (_phase) {
      case _Phase.stopped:
        return TransportState.stopped;
      case _Phase.paused:
        return TransportState.paused;
      case _Phase.finished:
        return TransportState.finished;
      case _Phase.active:
        final now = clock.now();
        if (_inCountIn(now)) return TransportState.countIn;
        final u = _transport.uAt(now);
        final h = _transport.holdU;
        if (h != null && u >= h) return TransportState.waiting;
        return TransportState.running;
    }
  }

  /// Fractional performance tick; negative-going below the start during count-in.
  double get positionTicks => switch (_phase) {
    _Phase.stopped => _startTick.toDouble(),
    _Phase.finished => _endTick.toDouble(),
    _ => _transport.positionAt(clock.now()),
  };

  /// When [tick] will be reached in the current loop pass, for scheduling.
  Timestamp timeOfTick(num tick) => _transport.timeOfTick(tick, pass: _transport.passAt(clock.now()));

  Set<int> get expectedPitches {
    if (mode == Mode.wait) {
      final occ = _currentOcc;
      if (occ == null || !_visible(occ)) return const {};
      return _groupOf(occ).pitches;
    }
    if (step.hideNotes || _phase == _Phase.stopped || _phase == _Phase.finished) return const {};
    final pos = positionTicks;
    return {
      for (final i in _soundingAt(pos))
        for (final n in groups[i].notes)
          if (n.start <= pos && pos < n.end) n.pitch,
    };
  }

  /// Indices of the groups sounding at [pos]. Kept between calls, as the
  /// getters run every frame; going back rescans from the start.
  List<int> _soundingAt(double pos) {
    if (pos < _soundingPos) {
      _sounding.clear();
      _soundingNext = 0;
    }
    _soundingPos = pos;
    while (_soundingNext < groups.length && groups[_soundingNext].start <= pos) {
      _sounding.add(_soundingNext++);
    }
    _sounding.removeWhere((i) => groups[i].end <= pos);
    return _sounding;
  }

  /// What to light on the keys: like [expectedPitches], but in tempo mode only
  /// for the first half beat of each note, so a long note does not keep
  /// pointing at its key after the moment to play it. In Listen mode, the
  /// whole note.
  Set<int> get cuedPitches {
    if (mode == Mode.wait) return expectedPitches;
    if (step.hideNotes || _phase == _Phase.stopped || _phase == _Phase.finished) return const {};
    final pos = positionTicks;
    if (mode == Mode.listen) {
      // The keys show what is played: down for the whole note, up for an instant
      // before its end so a repeated note shows twice.
      final lift = presentedScore.ticksPerQuarter / 16;
      return {
        for (final i in _soundingAt(pos))
          for (final n in groups[i].notes)
            if (n.start <= pos && pos < n.end - math.min(lift, (n.end - n.start) / 8)) n.pitch,
      };
    }
    final cue = presentedScore.ticksPerQuarter / 2;
    final out = <int>{};
    for (var i = _firstGroupAfter(pos) - 1; i >= 0; i--) {
      final g = groups[i];
      if (g.start + cue < pos) break;
      for (final n in g.notes) {
        if (n.start <= pos && pos < math.min(n.end, n.start + cue)) out.add(n.pitch);
      }
    }
    return out;
  }

  Set<int> get pressedPitches {
    final now = clock.now();
    return {
      for (final k in _down.keys) k.$2,
      for (final e in _recentOnsets.entries)
        if (now.difference(e.value) < _onsetsTogether) e.key,
    };
  }

  // Control.

  void start() => _guarded(_start);

  void _start() {
    if (_phase == _Phase.active || _phase == _Phase.paused) return;
    final now = clock.now();
    _drainBrush();
    _history.clear();
    _latest.clear();
    _verdictMap.clear();
    _watches.clear();
    _revealed.clear();
    _extras = 0;
    _waitGroups = 0;
    _waitFirstTry = 0;

    final trainer = _trainer;
    if (trainer != null) _setTempo(trainer.start, TempoChangeReason.trainer);
    final from = _clampToLoop(_startTick);
    final m = presentedScore.unrolledAt(from)?.measure ?? 0;
    final ts = presentedScore.timeAt(m);
    final ppq = presentedScore.ticksPerQuarter;
    final lead = mode == Mode.tempo && step.countInBars > 0 ? step.countInBars * ts.measureTicks(ppq) : 0;
    _transport.start(from, now, lead: lead);
    _countIn.clear();
    if (lead > 0 && config.sounding.contains(Sounding.metronome)) {
      for (var t = 0; t < lead; t += ts.beatTicks(ppq)) {
        _countIn.add((u: _transport.secondsOf(from - lead + t), accent: t % ts.measureTicks(ppq) == 0));
      }
    }
    _runStart = from;
    _schedU = _transport.secondsOf(from - lead);
    _phase = _Phase.active;
    _lastAnyOnset = null;
    _generation++;
    _beginOccurrences(now);
    _update(now);
  }

  void pause() {
    if (_phase != _Phase.active) return;
    final now = clock.now();
    _transport.pause(now);
    _phase = _Phase.paused;
    _silence(now);
    _lightsReset();
  }

  void resume() => _guarded(_resume);

  void _resume() {
    if (_phase != _Phase.paused) return;
    final now = clock.now();
    _drainBrush();
    _transport.resume(now);
    _phase = _Phase.active;
    _schedU = _transport.uAt(now);
    _lightsRestart(now);
    _update(now);
  }

  void stop() => _guarded(_stop);

  void _stop() {
    if (_phase == _Phase.stopped) return;
    final now = clock.now();
    _transport.stop();
    _phase = _Phase.stopped;
    _silence(now);
    _lightsReset();
    _autoplay?._releaseAll(now);
    _currentOcc = null;
    for (final w in _watches) {
      w.record.verdict = w.record.verdict.withHold(HoldVerdict.notJudged);
      _publish(w.record);
    }
    _watches.clear();
  }

  void seek(Tick t) => _guarded(() => _seek(t));

  void _seek(Tick t) {
    _startTick = _clampToLoop(t);
    if (_phase == _Phase.active || _phase == _Phase.paused) _restart(_startTick, clock.now());
  }

  void setTempoScale(double scale) => _guarded(() => _setTempo(scale, TempoChangeReason.user));

  /// Runs [trainer] on the A-B loop from its start tempo; null stops it and
  /// keeps the tempo where it is.
  void setSpeedTrainer(SpeedTrainer? trainer) => _guarded(() {
    _trainer = trainer;
    if (trainer == null) {
      _trainerState = null;
      return;
    }
    _setTempo(trainer.start, TempoChangeReason.trainer);
    final now = clock.now();
    final midRun = (_phase == _Phase.active || _phase == _Phase.paused) && !_inCountIn(now);
    _resetTrainer(from: midRun ? _transport.passAt(now) + 1 : null);
  });

  /// Streaks start over at the current tempo. Passes before [from] do not
  /// count; by default a first pass that starts inside the loop does not.
  void _resetTrainer({int? from}) {
    if (_trainer == null) return;
    _trainerState = TrainerState(_transport.scale);
    final loop = _transport.loop;
    _trainerFrom = from ?? (loop != null && _runStart > loop.start ? 1 : 0);
  }

  void _setTempo(double scale, TempoChangeReason reason) {
    final now = clock.now();
    final old = _transport.scale;
    _transport.setScale(scale, now);
    final s = _transport.scale;
    if (s == old) return;
    if (reason == TempoChangeReason.user && _trainer != null) _trainerState = TrainerState(s);
    if (_phase == _Phase.active) _retime(now, old / s);
    _emit(TempoChanged(s, reason));
  }

  /// Takes back sound and lights scheduled past [now] and sends them again
  /// at the new tempo. [ratio] is old scale over new.
  void _retime(Timestamp now, double ratio) {
    double? from;
    for (var i = _sent.length - 1; i >= 0; i--) {
      final e = _sent[i];
      if (e.at <= now) continue;
      if (from == null) sound.cancelScheduledAfter(now);
      e.undo();
      from = from == null ? e.u : math.min(from, e.u);
      _sent.removeAt(i);
    }
    if (from != null && from < _schedU) _schedU = from;
    _retimeLights(now, ratio);
    _scheduleSound(now);
    _scheduleLights(now);
  }

  void setLoop(TickRange? loop) => _guarded(() => _setLoop(loop));

  void _setLoop(TickRange? loop) {
    final now = clock.now();
    final running = _phase == _Phase.active || _phase == _Phase.paused;
    final pos = running && _inCountIn(now) ? _runStart : positionTicks.floor();
    _setLoopIndices(loop);
    _transport.setLoop(loop);
    if (running) {
      _restart(_clampToLoop(pos), now);
    } else {
      _startTick = _clampToLoop(_startTick);
    }
  }

  // Input.

  void input(NoteInput e) => _guarded(() => _input(e));

  void _input(NoteInput e) {
    final caps = _capsOf(e.source);
    final p = e.pitch;
    if (e.on && p != null && _isBrushCandidate(e, caps)) {
      _pendingBrush.add(e);
      return;
    }
    if (!e.on && p != null) {
      final i = _pendingBrush.indexWhere((b) => b.pitch == p && b.source == e.source);
      if (i >= 0) {
        final b = _pendingBrush[i];
        if (e.at.difference(b.at) < _brushLength) {
          _pendingBrush.removeAt(i);
          return;
        }
        // Older held-back presses go first: tempo mode only judges forward.
        final due = _pendingBrush.sublist(0, i + 1);
        _pendingBrush.removeRange(0, i + 1);
        due.forEach(_process);
      }
    }
    _flushBrush(e.at);
    _process(e);
  }

  void control(ControlInput c) => _guarded(() => _control(c));

  void _control(ControlInput c) {
    if (c.controller != 64) return;
    final down = c.value >= 64;
    if (_pedal && !down) {
      final u = _transport.uAt(c.at);
      for (final w in _watches.where((w) => w.pedalHeld).toList()) {
        _resolveHold(w, u >= w.targetU - 1e-9 ? HoldVerdict.ok : HoldVerdict.short);
      }
    }
    _pedal = down;
  }

  /// Stops the session and closes [feedback].
  void dispose() {
    stop();
    _feedback.close();
  }

  /// Call every frame.
  void tick() => _guarded(() {
    if (_phase == _Phase.active) _update(clock.now());
  });

  SessionResult result() {
    var expected = 0, correct = 0, flaws = 0, shortHolds = 0;
    final histogram = <int, int>{};
    for (final r in _history) {
      if (!r.scored) continue;
      expected++;
      final v = r.verdict;
      final pitchOk = v.pitch == PitchVerdict.ok || (step.anyPitch && v.pitch == PitchVerdict.notJudged);
      if (pitchOk && v.onset != OnsetVerdict.missed) {
        correct++;
        if (v.onset == OnsetVerdict.early || v.onset == OnsetVerdict.late) flaws++;
      }
      if (v.hold == HoldVerdict.short) shortHolds++;
      final off = v.offset;
      if (off != null && v.onset != OnsetVerdict.missed) {
        final bucket = (off.inMicroseconds / 10000).round() * 10;
        histogram[bucket] = (histogram[bucket] ?? 0) + 1;
      }
    }
    double accuracy, starScore;
    if (mode == Mode.wait) {
      accuracy = _waitGroups == 0 ? 0 : _waitFirstTry / _waitGroups;
      starScore = accuracy - (expected == 0 ? 0 : _flawWeight * shortHolds / expected);
    } else {
      final denominator = expected + _extras;
      accuracy = denominator == 0 ? 0 : correct / denominator;
      starScore = denominator == 0 ? 0 : (correct - _flawWeight * (flaws + shortHolds)) / denominator;
    }
    return SessionResult(
      accuracy: accuracy,
      timingHistogram: histogram,
      verdicts: [for (final r in _history) r.verdict],
      stars: step.stars.starsFor(starScore.clamp(0, 1).toDouble()),
      extras: _extras,
      recording: [
        for (final r in _history)
          RecordedNote(
            note: r.note.id,
            originalPitch: r.original,
            presentedPitch: r.note.pitch,
            playedPitch: r.verdict.playedPitch,
            verdict: r.verdict,
          ),
      ],
    );
  }

  // Occurrences: a group in one loop pass, encoded as pass * groups.length + index.

  int get _n => groups.length;
  NoteGroup _groupOf(int occ) => groups[occ % _n];
  int _passOf(int occ) => occ ~/ _n;
  double _occU(int occ) => _transport.uOf(_groupOf(occ).start, _passOf(occ));
  Timestamp _occTime(int occ) => _transport.timeOfU(_occU(occ));
  Timestamp _noteTime(NoteEvent n, int occ) => _transport.timeOfU(_transport.uOf(n.start, _passOf(occ)));

  void _setLoopIndices(TickRange? loop) {
    _loopFirst = null;
    if (loop == null || loop.length <= 0) return;
    for (var i = 0; i < groups.length; i++) {
      if (groups[i].start >= loop.start && groups[i].start < loop.end) {
        _loopFirst = i;
        return;
      }
    }
  }

  Tick _clampToLoop(Tick t) {
    final l = _transport.loop;
    if (l == null || l.contains(t)) return t;
    return l.start;
  }

  int? _firstOcc() {
    if (_n == 0) return null;
    final loop = _transport.loop;
    for (var i = 0; i < _n; i++) {
      final g = groups[i];
      if (g.start < _runStart) continue;
      if (loop != null && g.start >= loop.end) break;
      return i;
    }
    final lf = _loopFirst;
    return loop == null || lf == null ? null : _n + lf;
  }

  int? _nextOcc(int occ) {
    final pass = _passOf(occ);
    final i = occ % _n + 1;
    final loop = _transport.loop;
    if (loop == null) return i < _n ? i : null;
    if (i < _n && groups[i].start < loop.end) return pass * _n + i;
    final lf = _loopFirst;
    return lf == null ? null : (pass + 1) * _n + lf;
  }

  _Run _run(int occ) => _runs[occ] ?? _keep(_Run(occ, _groupOf(occ)));

  /// Registers [run], clearing what the group's previous occurrence left.
  _Run _keep(_Run run) => _runs.putIfAbsent(run.occ, () {
    final g = run.group;
    _revealed.remove(g.index);
    for (final n in g.notes) {
      _verdictMap.remove(n.id);
      _latest.remove(n.id);
    }
    return run;
  });

  bool _visible(int occ) => !step.hideNotes || (_runs[occ]?.revealed ?? false);

  int _firstGroupAfter(double pos) {
    var lo = 0, hi = groups.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (groups[mid].start <= pos) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  void _beginOccurrences(Timestamp now) {
    _runs.clear();
    _tallies.clear();
    _passesDone = 0;
    _resetTrainer();
    final first = _firstOcc();
    _finalizeOcc = first;
    _pastBefore = first ?? 0;
    _lightOcc = first;
    _lit.clear();
    _currentOcc = null;
    if (mode == Mode.wait) _makeCurrent(first, now);
  }

  void _restart(Tick t, Timestamp now) {
    _silence(now);
    _lightsReset();
    _transport.jump(t, now);
    _runStart = t;
    _countIn.clear();
    _schedU = _transport.secondsOf(t);
    for (final w in _watches) {
      w.record.verdict = w.record.verdict.withHold(HoldVerdict.notJudged);
      _publish(w.record);
    }
    _watches.clear();
    _lastAnyOnset = null;
    _generation++;
    _beginOccurrences(now);
    if (_phase == _Phase.active) _update(now);
  }

  // Frame update.

  void _update(Timestamp now) {
    _flushBrush(now);
    _autoplay?._feed();
    if (_phase != _Phase.active) return;
    if (mode == Mode.tempo) _finalizeDue(now);
    if (mode == Mode.listen && _transport.loop != null) {
      final pass = _transport.passAt(now);
      while (_passesDone < pass) {
        _passDone(_passesDone);
      }
    }
    _resolveHoldsByTime(now);
    _scheduleSound(now);
    _scheduleLights(now);
    _checkFinished(now);
  }

  void _checkFinished(Timestamp now) {
    if (_transport.loop != null) return;
    if (_transport.positionAt(now) < _endTick) return;
    if (mode == Mode.wait && _currentOcc != null) return;
    if (mode == Mode.tempo && _finalizeOcc != null) return;
    for (final w in _watches.toList()) {
      _resolveHold(w, w.pedalHeld && !_pedal ? HoldVerdict.short : HoldVerdict.ok);
    }
    _phase = _Phase.finished;
    _transport.stop();
    for (final k in _activeOut.keys) {
      sound.scheduleNoteOff(k.$2, now, channel: k.$1);
    }
    _activeOut.clear();
    _sent.clear();
    _lightsReset();
    _autoplay?._releaseAll(now);
    _emit(Finished(result()));
  }

  void _emit(FeedbackEvent e) => _pendingFeedback.add(e);

  /// Events go out when the outermost call returns, so listeners always see
  /// a consistent session and may call back into it.
  void _guarded(void Function() body) {
    _depth++;
    try {
      body();
    } finally {
      _depth--;
      if (_depth == 0) _deliver();
    }
  }

  void _deliver() {
    if (_delivering) return;
    _delivering = true;
    try {
      while (_pendingFeedback.isNotEmpty) {
        final e = _pendingFeedback.removeAt(0);
        if (!_feedback.isClosed) _feedback.add(e);
      }
    } finally {
      _delivering = false;
    }
  }

  bool _inCountIn(Timestamp at) {
    final u = _transport.uAt(at);
    return _transport.locate(u).pass == 0 && u < _transport.secondsOf(_runStart) - 1e-9;
  }

  // Input processing.

  InputCapabilities _capsOf(SourceId s) => _sources[s] ?? InputCapabilities.touch;

  bool _isBrushCandidate(NoteInput e, InputCapabilities caps) =>
      e.source != AutoplaySource.sourceId &&
      caps.velocity == VelocityAccuracy.full &&
      caps.releaseDetected &&
      e.velocity <= _brushVelocity;

  /// Settles soft presses held back while not judging, so they are not judged later.
  void _drainBrush() {
    for (final b in _pendingBrush) {
      _process(b);
    }
    _pendingBrush.clear();
  }

  /// Processes held-back soft presses that lasted long enough to be real notes.
  void _flushBrush(Timestamp now) {
    while (_pendingBrush.isNotEmpty && now.difference(_pendingBrush.first.at) >= _brushLength) {
      _process(_pendingBrush.removeAt(0));
    }
  }

  void _process(NoteInput e) {
    final caps = _capsOf(e.source);
    final p = e.pitch;
    if (p != null) {
      if (caps.releaseDetected) {
        if (e.on) {
          _down[(e.source, p)] = e.at;
        } else {
          _down.remove((e.source, p));
        }
      } else if (e.on) {
        _recentOnsets[p] = e.at;
      }
    }
    if (mode == Mode.listen) return;
    if (!e.on) {
      // Also while paused, or the hold would pass as ok after resume.
      if (p != null) _release(e);
      return;
    }
    if (_phase != _Phase.active) return;
    if (mode == Mode.wait) {
      _waitOn(e, caps);
    } else {
      _tempoOn(e, caps);
    }
  }

  bool _absorbedChordOnset(NoteInput e) {
    final last = _lastAnyOnset;
    if (last != null && e.at.difference(last).abs() < _chordSpread) return true;
    _lastAnyOnset = e.at;
    return false;
  }

  // Wait mode.

  void _makeCurrent(int? occ, Timestamp at) {
    _currentOcc = occ;
    if (occ == null) {
      _transport.hold(null);
      return;
    }
    final run = _run(occ);
    run.fresh.clear();
    _transport.hold(_occU(occ));
    if (_visible(occ)) _lightGroupOn(run, at);
  }

  void _waitOn(NoteInput e, InputCapabilities caps) {
    final occ = _currentOcc;
    if (occ == null) return;
    final run = _run(occ);
    final g = run.group;
    if (step.anyPitch) {
      if (_absorbedChordOnset(e)) return;
      if (_tooEarly(e.at, caps)) return _wrong(run, e);
      for (final p in g.pitches) {
        run.fresh[p] = _Onset(e.at, e.source, releases: false, pitch: e.pitch);
      }
      _catchUp(e.at);
      _satisfy(run, e.at);
      return;
    }
    final p = e.pitch;
    if (e.certainty == InputCertainty.ambiguous) {
      int? target;
      if (p != null && g.pitches.contains(p)) {
        target = p;
      } else if (p == null) {
        for (final q in g.pitches) {
          if (!run.fresh.containsKey(q)) {
            target = q;
            break;
          }
        }
      }
      if (target == null || _tooEarly(e.at, caps)) return;
      run.fresh[target] = _Onset(e.at, e.source, releases: false, ambiguous: true, pitch: p);
      _catchUp(e.at);
      _checkWait(run, e.at);
      return;
    }
    if (p == null) return;
    if (e.certainty == InputCertainty.certain && g.pitches.contains(p)) {
      if (_tooEarly(e.at, caps)) return _wrong(run, e);
      run.fresh[p] = _Onset(e.at, e.source, releases: caps.releaseDetected, pitch: p);
      _catchUp(e.at);
      _checkWait(run, e.at);
      return;
    }
    if (_ignorableNearGroup(p, g)) return;
    _wrong(run, e);
  }

  /// Right notes may come a little ahead of the transport, but not further
  /// than a tempo-mode miss.
  bool _tooEarly(Timestamp at, InputCapabilities caps) {
    final h = _transport.holdU;
    if (h == null) return false;
    final ahead = (h - _transport.uAt(at)) / _transport.scale;
    if (ahead <= 0) return false;
    final occ = _currentOcc;
    final quarter = _transport.quarterAt(occ == null ? 0 : _groupOf(occ).start);
    return ahead * 1e6 > TimingWindows.forSource(quarter, caps).outer.inMicroseconds;
  }

  /// The user plays the current group before the transport reaches it: the
  /// transport jumps there, and app notes in the skipped stretch end now.
  void _catchUp(Timestamp at) {
    final h = _transport.holdU;
    if (h == null || _transport.uAt(at) >= h - 1e-9) return;
    var cancelled = false;
    for (var i = _sent.length - 1; i >= 0; i--) {
      final e = _sent[i];
      if (e.at <= at) continue;
      if (!cancelled) sound.cancelScheduledAfter(at);
      cancelled = true;
      e.undo();
      _sent.removeAt(i);
    }
    _endOutputs(at);
    _schedU = h;
    _transport.jumpToHold(at);
  }

  void _checkWait(_Run run, Timestamp at) {
    for (final p in run.group.pitches) {
      final o = run.fresh[p];
      if (o == null) return;
      if (o.releases) {
        if (!_down.containsKey((o.source, p))) return;
      } else if (at.difference(o.at) > _onsetsTogether) {
        return;
      }
    }
    _satisfy(run, at);
  }

  void _satisfy(_Run run, Timestamp at) {
    final pass = _passOf(run.occ);
    for (final j in run.notes) {
      final o = run.fresh[j.note.pitch];
      final ambiguous = o?.ambiguous ?? false;
      final source = o?.source;
      final holdJudged =
          !step.anyPitch && source != null && !ambiguous && _capsOf(source).releaseDetected && _holdJudged(j.note);
      j.matched = true;
      final r = _record(
        j.note,
        NoteVerdict(
          note: j.note.id,
          pitch: step.anyPitch || ambiguous ? PitchVerdict.notJudged : PitchVerdict.ok,
          onset: OnsetVerdict.perfect,
          hold: HoldVerdict.notJudged,
          playedPitch: o?.pitch,
          holdPending: holdJudged,
        ),
        scored: !ambiguous,
        occ: run.occ,
      );
      if (holdJudged) {
        final target = j.note.start + _holdShare * j.note.duration;
        _watches.add(_HoldWatch(r, source, j.note.pitch, _transport.uOf(target, pass)));
      }
      _emit(NoteJudged(r.verdict));
    }
    _waitGroups++;
    final tally = _tally(pass)..groups += 1;
    if (run.firstTry) {
      _waitFirstTry++;
      tally.firstTry++;
    }
    _emit(GroupSatisfied(run.group.index, run.firstTry));
    _lightGroupOff(run, at);
    _transport.releaseHold(at);
    _runs.remove(run.occ);
    final next = _nextOcc(run.occ);
    _makeCurrent(next, at);
    if (next == null || _passOf(next) > pass) _passDone(pass);
  }

  void _wrong(_Run run, NoteInput e) {
    _emit(WrongNote(e.pitch, e.certainty, e.at));
    run.firstTry = false;
    run.failures++;
    if (step.hideNotes && !run.revealed && run.failures >= step.revealAfterFailures) {
      run.revealed = true;
      _revealed.add(run.group.index);
      _emit(GroupRevealed(run.group.index));
      if (mode == Mode.wait && run.occ == _currentOcc) _lightGroupOn(run, e.at);
    }
  }

  /// Notes nobody judges (other roles, ungraded ornaments, out of range)
  /// that sound between the neighbouring groups.
  bool _ignorableNearGroup(int pitch, NoteGroup g) {
    final from = g.index > 0 ? groups[g.index - 1].start : 0;
    final to = g.index + 1 < groups.length ? groups[g.index + 1].start : g.end;
    return _ignorableIn(pitch, from, to);
  }

  bool _ignorableIn(int pitch, num from, num to) {
    var lo = 0, hi = _ignorable.length;
    final first = from - _ignorableMaxLength;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_ignorable[mid].start < first) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    for (var i = lo; i < _ignorable.length; i++) {
      final n = _ignorable[i];
      if (n.start > to) break;
      if (n.pitch == pitch && n.end >= from) return true;
    }
    return false;
  }

  // Tempo mode.

  TimingWindows _windowsAt(Timestamp at, InputCapabilities caps) {
    final tick = _transport.positionAt(at);
    return TimingWindows.forSource(_transport.quarterAt(math.max(0, tick)), caps);
  }

  /// Windows of [occ] use the tempo at its start, as [_maxOuter] does, so an
  /// input that could still pair never finds the occurrence finalized.
  TimingWindows _windowsOf(int occ, InputCapabilities caps) =>
      TimingWindows.forSource(_transport.quarterAt(_groupOf(occ).start), caps);

  Duration _maxOuter(int occ) {
    var out = _windowsOf(occ, InputCapabilities.touch).outer;
    for (final caps in _sources.values) {
      final o = _windowsOf(occ, caps).outer;
      if (o > out) out = o;
    }
    return out;
  }

  /// The widest outer window [caps] gets anywhere in the score.
  Duration _reach(InputCapabilities caps) {
    var slowest = Duration.zero;
    for (final c in presentedScore.tempoMap.changes) {
      final q = _transport.quarterAt(c.at);
      if (q > slowest) slowest = q;
    }
    return TimingWindows.forSource(slowest, caps).outer;
  }

  /// Nearest judge in a live occurrence, within its outer window of [at], that
  /// passes [test]. Runs not created yet are probed without creating them.
  (_Run, _Judge, Duration)? _nearest(Timestamp at, InputCapabilities caps, bool Function(_Run, _Judge) test) {
    (_Run, _Judge, Duration)? best;
    final reach = _reach(caps);
    var occ = _finalizeOcc;
    while (occ != null) {
      if (_occTime(occ) - _chordSpread > at + reach) break;
      if (occ >= _pastBefore) {
        final run = _runs[occ] ?? _Run(occ, _groupOf(occ));
        final outer = _windowsOf(occ, caps).outer;
        for (final j in run.notes) {
          final d = at.difference(_noteTime(j.note, occ));
          if (d.abs() > outer || !test(run, j)) continue;
          if (best == null || d.abs() < best.$3.abs()) best = (run, j, d);
        }
      }
      occ = _nextOcc(occ);
    }
    return best;
  }

  OnsetVerdict _onsetFor(Duration offset, TimingWindows w) => offset.abs() <= w.perfect
      ? OnsetVerdict.perfect
      : offset.isNegative
      ? OnsetVerdict.early
      : OnsetVerdict.late;

  void _tempoOn(NoteInput e, InputCapabilities caps) {
    if (step.anyPitch) {
      _anyPitchTempo(e, caps);
      return;
    }
    final p = e.pitch;
    if (p == null) return;
    if (e.certainty != InputCertainty.guessed) {
      final best = _nearest(e.at, caps, (_, j) => !j.matched && j.note.pitch == p);
      if (best != null) {
        _pair(_keep(best.$1), best.$2, best.$3, e, caps);
        return;
      }
    }
    if (e.certainty == InputCertainty.ambiguous) return;
    if (_ignorableAt(p, e.at, _windowsAt(e.at, caps).outer)) return;
    final target = _nearest(e.at, caps, (_, j) => !j.matched && j.wrong == null);
    if (target == null) {
      if (_inCountIn(e.at)) return;
      _extra(_transport.passAt(e.at));
      _emit(WrongNote(p, e.certainty, e.at));
      return;
    }
    final run = _keep(target.$1);
    var pick = target.$2;
    for (final j in run.notes) {
      if (j.matched || j.wrong != null) continue;
      final better = ((j.note.pitch - p) % 12 == 0) != ((pick.note.pitch - p) % 12 == 0)
          ? (j.note.pitch - p) % 12 == 0
          : (j.note.pitch - p).abs() < (pick.note.pitch - p).abs();
      if (better) pick = j;
    }
    pick.wrong = _Wrong(e, caps.octaveReliable && e.certainty == InputCertainty.certain);
    _wrong(run, e);
  }

  void _pair(_Run run, _Judge j, Duration offset, NoteInput e, InputCapabilities caps) {
    final ambiguous = e.certainty == InputCertainty.ambiguous;
    if (j.wrong != null) {
      _extra(_passOf(run.occ));
      j.wrong = null;
    }
    j.matched = true;
    if (run.occ > _pastBefore) _pastBefore = run.occ;
    final n = j.note;
    final holdJudged = !ambiguous && caps.releaseDetected && _holdJudged(n);
    final r = _record(
      n,
      NoteVerdict(
        note: n.id,
        pitch: ambiguous ? PitchVerdict.notJudged : PitchVerdict.ok,
        onset: _onsetFor(offset, _windowsOf(run.occ, caps)),
        hold: HoldVerdict.notJudged,
        offset: offset,
        playedPitch: e.pitch,
        holdPending: holdJudged,
      ),
      scored: !ambiguous,
      occ: run.occ,
    );
    if (holdJudged) {
      final pass = _passOf(run.occ);
      final startU = _transport.uOf(n.start, pass);
      final holdU = _transport.uOf(n.start + _holdShare * n.duration, pass) - startU;
      _watches.add(_HoldWatch(r, e.source, n.pitch, math.max(_transport.uAt(e.at), startU) + holdU));
    }
    _emit(NoteJudged(r.verdict));
    _lightPlayed(run.occ, n, e.at);
  }

  void _anyPitchTempo(NoteInput e, InputCapabilities caps) {
    if (_absorbedChordOnset(e)) return;
    (int, Duration)? best;
    final reach = _reach(caps);
    var occ = _finalizeOcc;
    while (occ != null) {
      final t = _occTime(occ);
      if (t > e.at + reach) break;
      if (occ >= _pastBefore) {
        final d = e.at.difference(t);
        final free = _runs[occ]?.anyPitchAt == null;
        if (free && d.abs() <= _windowsOf(occ, caps).outer && (best == null || d.abs() < best.$2.abs())) {
          best = (occ, d);
        }
      }
      occ = _nextOcc(occ);
    }
    if (best == null) {
      if (_inCountIn(e.at)) return;
      _extra(_transport.passAt(e.at));
      _emit(WrongNote(e.pitch, e.certainty, e.at));
      return;
    }
    final run = _run(best.$1);
    final offset = best.$2;
    final w = _windowsOf(run.occ, caps);
    run.anyPitchAt = e.at;
    if (run.occ > _pastBefore) _pastBefore = run.occ;
    for (final j in run.notes) {
      j.matched = true;
      final r = _record(
        j.note,
        NoteVerdict(
          note: j.note.id,
          pitch: PitchVerdict.notJudged,
          onset: _onsetFor(offset, w),
          hold: HoldVerdict.notJudged,
          offset: offset,
          playedPitch: e.pitch,
        ),
        scored: true,
        occ: run.occ,
      );
      _emit(NoteJudged(r.verdict));
      _lightPlayed(run.occ, j.note, e.at);
    }
  }

  bool _ignorableAt(int pitch, Timestamp at, Duration outer) {
    final u = _transport.uAt(at);
    final tick = _transport.locate(u).tick;
    final spt = _transport.quarterAt(math.max(0, tick)).inMicroseconds / presentedScore.ticksPerQuarter;
    final margin = outer.inMicroseconds / spt;
    return _ignorableIn(pitch, tick - margin, tick + margin);
  }

  void _finalizeDue(Timestamp now) {
    while (_finalizeOcc != null) {
      final occ = _finalizeOcc!;
      var last = _occTime(occ);
      for (final n in _groupOf(occ).notes) {
        final t = _noteTime(n, occ);
        if (t > last) last = t;
      }
      if (now <= last + _maxOuter(occ)) break;
      _finalize(occ);
      final next = _finalizeOcc = _nextOcc(occ);
      if (next == null || _passOf(next) > _passOf(occ)) _passDone(_passOf(occ));
    }
  }

  void _finalize(int occ) {
    final run = _run(occ);
    for (final j in run.notes) {
      if (j.matched) continue;
      final wrong = j.wrong;
      NoteVerdict v;
      if (wrong == null || step.anyPitch) {
        v = NoteVerdict(
          note: j.note.id,
          pitch: PitchVerdict.notJudged,
          onset: OnsetVerdict.missed,
          hold: HoldVerdict.notJudged,
        );
      } else {
        final played = wrong.input.pitch!;
        final offset = wrong.input.at.difference(_noteTime(j.note, occ));
        final w = _windowsOf(occ, _capsOf(wrong.input.source));
        v = NoteVerdict(
          note: j.note.id,
          pitch: wrong.octaveReliable && (played - j.note.pitch) % 12 == 0
              ? PitchVerdict.wrongOctave
              : PitchVerdict.wrong,
          onset: _onsetFor(offset, w),
          hold: HoldVerdict.notJudged,
          offset: offset,
          playedPitch: played,
        );
      }
      final r = _record(j.note, v, scored: true, occ: occ);
      _emit(NoteJudged(r.verdict));
    }
    if (occ + 1 > _pastBefore) _pastBefore = occ + 1;
    _runs.remove(occ);
  }

  // Holds.

  bool _holdJudged(NoteEvent n) {
    final m = presentedScore.unrolledAt(n.start)?.measure ?? 0;
    final beat = presentedScore.timeAt(m).beatTicks(presentedScore.ticksPerQuarter);
    return n.duration * 2 >= beat;
  }

  void _release(NoteInput e) {
    final u = _transport.uAt(e.at);
    for (final w in _watches.toList()) {
      if (w.pedalHeld || w.source != e.source || w.pitch != e.pitch) continue;
      if (u >= w.targetU - 1e-9) {
        _resolveHold(w, HoldVerdict.ok);
      } else if (_pedal) {
        w.pedalHeld = true;
      } else {
        _resolveHold(w, HoldVerdict.short);
      }
    }
  }

  void _resolveHoldsByTime(Timestamp now) {
    if (_watches.isEmpty) return;
    final u = _transport.uAt(now);
    for (final w in _watches.toList()) {
      if (u < w.targetU - 1e-9) continue;
      if (!w.pedalHeld || _pedal) _resolveHold(w, HoldVerdict.ok);
    }
  }

  void _resolveHold(_HoldWatch w, HoldVerdict h) {
    _watches.remove(w);
    w.record.verdict = w.record.verdict.withHold(h);
    _publish(w.record);
    _emit(NoteJudged(w.record.verdict));
  }

  _Record _record(NoteEvent n, NoteVerdict v, {required bool scored, required int occ}) {
    final r = _Record(n, v, scored: scored, original: _originalPitch[n.id] ?? n.pitch);
    _history.add(r);
    _latest[n.id] = r;
    _verdictMap[n.id] = v;
    if (scored) {
      final t = _tally(_passOf(occ))..expected += 1;
      final pitchOk = v.pitch == PitchVerdict.ok || (step.anyPitch && v.pitch == PitchVerdict.notJudged);
      if (pitchOk && v.onset != OnsetVerdict.missed) t.correct++;
    }
    return r;
  }

  // Loop passes and the speed trainer.

  _PassTally _tally(int pass) => _tallies.putIfAbsent(pass, _PassTally.new);

  void _extra(int pass) {
    _extras++;
    // Extras after a pass's last window count toward the next pass.
    _tally(math.max(pass, _passesDone)).extras++;
  }

  double _passAccuracy(_PassTally? t) {
    if (t == null || mode == Mode.listen) return 1;
    if (mode == Mode.wait) return t.groups == 0 ? 1 : t.firstTry / t.groups;
    final d = t.expected + t.extras;
    return d == 0 ? 1 : t.correct / d;
  }

  /// Every group of loop [pass] is judged.
  void _passDone(int pass) {
    if (_transport.loop == null || pass < _passesDone) return;
    _passesDone = pass + 1;
    final accuracy = _passAccuracy(_tallies.remove(pass));
    final trainer = _trainer;
    final state = _trainerState;
    if (trainer == null || state == null || pass < _trainerFrom) return;
    final next = trainer.next(state, accuracy);
    _trainerState = next;
    if ((next.scale - _transport.scale).abs() > 1e-9) _setTempo(next.scale, TempoChangeReason.trainer);
  }

  void _publish(_Record r) {
    if (identical(_latest[r.note.id], r)) _verdictMap[r.note.id] = r.verdict;
  }

  // Output.

  List<_Out> _buildOutputs() {
    final out = <_Out>[];
    if (config.sound == SoundOutput.none) return out;
    final tempo = presentedScore.tempoMap;
    final accompaniment = config.sounding.contains(Sounding.accompaniment);
    final autoplay = config.sounding.contains(Sounding.autoplay);
    final autoplayOn = mode == Mode.listen || config.autoplay != AutoplayMode.off;
    for (var pi = 0; pi < _original.parts.length; pi++) {
      final part = _original.parts[pi];
      final channel = (part.midiChannel ?? (pi >= 9 ? pi + 1 : pi)) % 16;
      final selected = part.id == selection.partId;
      var any = false;
      for (final n in part.notes) {
        final bool play;
        if (selected && selection.played.contains(n.role)) {
          play = appPlays.contains(n.id) ? accompaniment : autoplayOn && autoplay;
        } else if (selection.accompanied.contains(n.role)) {
          play = accompaniment;
        } else {
          play = config.autoplay == AutoplayMode.all && autoplay;
        }
        if (!play) continue;
        any = true;
        out.add(
          _Out(n.start, _OutKind.on, tempo.secondsAt(n.start), pitch: n.pitch, value: n.velocity, channel: channel),
        );
        out.add(_Out(n.end, _OutKind.off, tempo.secondsAt(n.end), pitch: n.pitch, channel: channel));
      }
      if (!any) continue;
      for (final c in part.controls) {
        final cc = switch (c.kind) {
          ControlKind.sustain => 64,
          ControlKind.sostenuto => 66,
          ControlKind.soft => 67,
        };
        out.add(_Out(c.at, _OutKind.cc, tempo.secondsAt(c.at), pitch: cc, value: c.value, channel: channel));
      }
    }
    if (config.sounding.contains(Sounding.metronome)) {
      for (final b in presentedScore.beats()) {
        out.add(_Out(b.at, _OutKind.click, tempo.secondsAt(b.at), value: b.downbeat ? 1 : 0));
      }
    }
    out.sort((a, b) => a.tick != b.tick ? a.tick - b.tick : a.kind.index - b.kind.index);
    return out;
  }

  int _firstOutAtOrAfter(double s) {
    var lo = 0, hi = _outs.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_outs[mid].s < s - 1e-9) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  void _scheduleSound(Timestamp now) {
    _sent.removeWhere((e) => e.at <= now);
    var horizon = now + lookahead;
    final s = sound;
    if (s is RenderHorizon) {
      final earliest = s.earliestOnTime;
      if (earliest > horizon) horizon = earliest;
    }
    final hi = _transport.uAt(horizon);
    final lo = _schedU;
    if (hi <= lo) return;
    _schedU = hi;
    if (config.sound == SoundOutput.none) return;
    for (final c in _countIn) {
      if (c.u >= lo - 1e-9 && c.u < hi - 1e-9) {
        final at = _transport.timeOfU(c.u);
        sound.scheduleClick(at, accent: c.accent);
        _sent.add(_Sent(at, c.u, _noop));
      }
    }
    final loop = _transport.loop;
    final firstPass = _transport.locate(lo).pass;
    final lastPass = _transport.locate(hi).pass;
    for (var k = firstPass; k <= lastPass; k++) {
      final span = _transport.passSpan(k);
      if (k > 0 && span.start >= lo - 1e-9 && span.start < hi) {
        _endOutputs(_transport.timeOfU(span.start), u: span.start);
      }
      final segLo = math.max(lo, span.start);
      final segHi = math.min(hi, span.end);
      if (segHi <= segLo) continue;
      // Not uOf(0, 0): during the count-in it is lead-aware.
      final shift = k == 0 ? 0.0 : _transport.uOf(0, k) - presentedScore.tempoMap.secondsAt(0);
      for (var i = _firstOutAtOrAfter(segLo - shift); i < _outs.length; i++) {
        final o = _outs[i];
        if (o.s + shift >= segHi - 1e-9) break;
        if (k == 0 && o.tick < _runStart) continue;
        if (k > 0 && loop != null && (o.tick < loop.start || o.tick >= loop.end)) continue;
        if (k == 0 && loop != null && o.tick >= loop.end) continue;
        final u = o.s + shift;
        _send(o, _transport.timeOfU(u), u);
      }
    }
  }

  static void _noop() {}

  /// Sends [o] at [at] (score time [u]) and remembers how to take it back.
  void _send(_Out o, Timestamp at, double u) {
    final key = (o.channel, o.pitch);
    void Function() undo = _noop;
    switch (o.kind) {
      case _OutKind.on:
        final before = _activeOut[key];
        _activeOut[key] = at;
        sound.scheduleNoteOn(o.pitch, o.value, at, channel: o.channel);
        undo = () => before == null ? _activeOut.remove(key) : _activeOut[key] = before;
      case _OutKind.off:
        final on = _activeOut.remove(key);
        if (on == null) return;
        sound.scheduleNoteOff(o.pitch, at, channel: o.channel);
        undo = () => _activeOut[key] = on;
      case _OutKind.cc:
        if (o.pitch == 64) {
          final held = _sustainChannels.contains(o.channel);
          if (o.value >= 64) {
            _sustainChannels.add(o.channel);
          } else {
            _sustainChannels.remove(o.channel);
          }
          undo = () => held ? _sustainChannels.add(o.channel) : _sustainChannels.remove(o.channel);
        }
        sound.scheduleCc(o.pitch, o.value, at, channel: o.channel);
      case _OutKind.click:
        sound.scheduleClick(at, accent: o.value == 1);
    }
    _sent.add(_Sent(at, u, undo));
  }

  /// Ends notes and pedal still held when the loop or the transport jumps.
  /// With [u] it is part of the schedule and a tempo change can take it back.
  void _endOutputs(Timestamp at, {double? u}) {
    if (u != null) {
      final active = Map.of(_activeOut);
      final sustained = Set.of(_sustainChannels);
      _sent.add(
        _Sent(at, u, () {
          _activeOut.addAll(active);
          _sustainChannels.addAll(sustained);
        }),
      );
    }
    for (final e in _activeOut.entries) {
      final off = e.value >= at ? e.value + const Duration(milliseconds: 1) : at;
      sound.scheduleNoteOff(e.key.$2, off, channel: e.key.$1);
    }
    _activeOut.clear();
    for (final c in _sustainChannels) {
      sound.scheduleCc(64, 0, at, channel: c);
    }
    _sustainChannels.clear();
  }

  void _silence(Timestamp now) {
    sound.cancelScheduledAfter(now);
    for (final e in _activeOut.entries) {
      final at = e.value > now ? e.value + const Duration(milliseconds: 1) : now;
      sound.scheduleNoteOff(e.key.$2, at, channel: e.key.$1);
    }
    _activeOut.clear();
    for (final c in _sustainChannels) {
      sound.scheduleCc(64, 0, now, channel: c);
    }
    _sustainChannels.clear();
    _sent.clear();
    sound.allNotesOff();
  }

  // Key lights.

  bool get _lightsOn => lights != null && config.highlightPhysical == HighlightPhysical.expected;

  void _lightGroupOn(_Run run, Timestamp at) {
    final sink = lights;
    if (!_lightsOn || sink == null) return;
    for (final n in run.group.notes) {
      final gapEnd = _lightOffAt[n.pitch];
      final on = gapEnd != null && gapEnd + _lightGap > at ? gapEnd + _lightGap : at;
      sink.lightOn(n.pitch, n.role, on);
    }
  }

  void _lightGroupOff(_Run run, Timestamp at) {
    final sink = lights;
    if (!_lightsOn || sink == null) return;
    for (final p in run.group.pitches) {
      sink.lightOff(p, at);
      _lightOffAt[p] = at;
    }
  }

  void _lightsReset() {
    _lit.clear();
    _lightOffAt.clear();
    if (_lightsOn) lights!.allOff();
  }

  void _lightsRestart(Timestamp now) {
    _lit.clear();
    if (mode == Mode.wait) {
      final occ = _currentOcc;
      if (occ != null && _visible(occ)) _lightGroupOn(_run(occ), now);
    } else {
      _lightOcc = mode == Mode.tempo ? _finalizeOcc : _firstOccAt(now);
    }
  }

  int? _firstOccAt(Timestamp now) {
    var occ = _firstOcc();
    while (occ != null && _transport.timeOfU(_transport.uOf(_groupOf(occ).end, _passOf(occ))) <= now) {
      occ = _nextOcc(occ);
    }
    return occ;
  }

  Duration _lightLead(int occ) {
    final g = _groupOf(occ);
    final m = presentedScore.unrolledAt(g.start)?.measure ?? 0;
    final ppq = presentedScore.ticksPerQuarter;
    final beat = presentedScore.timeAt(m).beatTicks(ppq);
    final lead = _transport.quarterAt(g.start) * (beat / ppq);
    return lead < _lightLeadMin ? _lightLeadMin : (lead > _lightLeadMax ? _lightLeadMax : lead);
  }

  /// Start of the next occurrence of [pitch] after [occ], if it begins before [until].
  Timestamp? _nextSameStart(int occ, int pitch, Timestamp until) {
    var o = _nextOcc(occ);
    while (o != null) {
      final t = _occTime(o);
      if (t > until) return null;
      if (_groupOf(o).pitches.contains(pitch)) return t;
      o = _nextOcc(o);
    }
    return null;
  }

  void _scheduleLights(Timestamp now) {
    final sink = lights;
    if (!_lightsOn || sink == null || mode == Mode.wait) return;
    final horizon = now + lookahead;
    for (final l in _lit) {
      if (l.offSent || l.off > horizon) continue;
      sink.lightOff(l.pitch, l.off);
      l.offSent = true;
    }
    _lit.removeWhere((l) => l.offSent && l.off <= now);
    while (_lightOcc != null) {
      final occ = _lightOcc!;
      final groupTime = _occTime(occ);
      if (groupTime - _lightLead(occ) > horizon) break;
      if (!step.hideNotes) {
        final run = mode == Mode.tempo ? _runs[occ] : null;
        for (var i = 0; i < _groupOf(occ).notes.length; i++) {
          final n = _groupOf(occ).notes[i];
          if (run != null && run.notes[i].matched) continue;
          final start = _noteTime(n, occ);
          var off = _transport.timeOfU(_transport.uOf(n.end, _passOf(occ)));
          final next = _nextSameStart(occ, n.pitch, off + _lightGap);
          if (next != null && next - _lightGap < off) off = next - _lightGap;
          if (off < start) off = start;
          if (off <= now) continue;
          var on = start - _lightLead(occ);
          final prevOff = _lightOffAt[n.pitch];
          if (prevOff != null && prevOff + _lightGap > on) on = prevOff + _lightGap;
          if (on < now) on = now;
          if (on >= off) continue;
          sink.lightOn(n.pitch, n.role, on);
          _lightOffAt[n.pitch] = off;
          _lit.add(_Lit(n.pitch, n.role, on, off, occ, n.id));
        }
      }
      _lightOcc = _nextOcc(occ);
    }
  }

  void _lightPlayed(int occ, NoteEvent n, Timestamp at) {
    final sink = lights;
    if (!_lightsOn || sink == null || mode == Mode.wait) return;
    final i = _lit.indexWhere((l) => l.occ == occ && l.note == n.id && !l.offSent);
    if (i < 0) return;
    final l = _lit.removeAt(i);
    sink.lightOff(l.pitch, at > l.on ? at : l.on);
  }

  /// Lights already scheduled keep their place in the music: times past [now]
  /// stretch by [ratio] (old scale over new).
  void _retimeLights(Timestamp now, double ratio) {
    final sink = lights;
    if (!_lightsOn || sink == null || mode == Mode.wait || _lit.isEmpty) return;
    sink.cancelScheduledAfter(now);
    Timestamp stretch(Timestamp t) => t > now ? now + t.difference(now) * ratio : t;
    for (final l in _lit) {
      final pending = l.on > now;
      final oldOff = l.off;
      l.on = stretch(l.on);
      l.off = stretch(l.off);
      if (pending) sink.lightOn(l.pitch, l.role, l.on);
      if (oldOff > now) l.offSent = false;
      if (_lightOffAt[l.pitch] == oldOff) _lightOffAt[l.pitch] = l.off;
    }
  }
}
