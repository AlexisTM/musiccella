import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';

Timestamp ms(num x) => Timestamp((x * 1000).round());

/// Two-staff part `P1`; staff 0 notes get role `upper`, staff 1 `lower`.
Score buildScore(void Function(ScoreBuilder b) f, {double bpm = 120, TimeSignature time = TimeSignature.common}) {
  final b = ScoreBuilder(bpm: bpm, time: time);
  b.addPart('P', staves: const [Clef.treble, Clef.bass], id: 'P1');
  f(b);
  return b.build().mapParts(
    (p) => p.copyWith(notes: [for (final n in p.notes) n.copyWith(role: n.staff == 0 ? 'upper' : 'lower')]),
  );
}

List<NoteEvent> notesOf(Score s, [RoleId? role]) => [
  for (final n in s.part('P1').notes)
    if (role == null || n.role == role) n,
];

class SoundEvent {
  SoundEvent(this.kind, this.pitch, this.at, {this.channel = 0, this.value = 0});
  final String kind;
  final int pitch;
  final Timestamp at;
  final int channel;
  final int value;

  @override
  String toString() => '$kind $pitch @${at.micros ~/ 1000}ms';
}

class RecordingSink implements SoundSink {
  final events = <SoundEvent>[];
  final cancels = <Timestamp>[];
  int allOffs = 0;

  Iterable<SoundEvent> of(String kind) => events.where((e) => e.kind == kind);

  /// What actually plays: each cancel drops the events recorded before it that were due after it.
  List<SoundEvent> get effective {
    final out = <SoundEvent>[];
    for (final e in events) {
      if (e.kind == 'cancel') {
        out.removeWhere((o) => o.at > e.at);
      } else {
        out.add(e);
      }
    }
    return out;
  }

  @override
  OutputCapabilities get capabilities => const OutputCapabilities(scheduled: true, reportsPresentedPosition: false);
  @override
  void scheduleNoteOn(int pitch, int velocity, Timestamp at, {int channel = 0}) =>
      events.add(SoundEvent('on', pitch, at, channel: channel, value: velocity));
  @override
  void scheduleNoteOff(int pitch, Timestamp at, {int channel = 0}) =>
      events.add(SoundEvent('off', pitch, at, channel: channel));
  @override
  void scheduleCc(int cc, int value, Timestamp at, {int channel = 0}) =>
      events.add(SoundEvent('cc', cc, at, channel: channel, value: value));
  @override
  void scheduleClick(Timestamp at, {bool accent = false}) => events.add(SoundEvent(accent ? 'accent' : 'click', 0, at));
  @override
  void cancelScheduledAfter(Timestamp t) {
    cancels.add(t);
    events.add(SoundEvent('cancel', 0, t));
  }

  @override
  void allNotesOff() => allOffs++;
}

class LightEvent {
  LightEvent(this.on, this.pitch, this.at, {this.cancel = false});
  final bool on;
  final bool cancel;
  final int pitch;
  final Timestamp? at;

  @override
  String toString() => '${on ? 'on' : 'off'} $pitch @${at == null ? '-' : at!.micros ~/ 1000}ms';
}

class RecordingLights implements LightSink {
  final events = <LightEvent>[];
  int allOffs = 0;

  /// Light changes that still happen once cancels are applied.
  List<LightEvent> get effective {
    final out = <LightEvent>[];
    for (final e in events) {
      if (e.cancel) {
        out.removeWhere((o) => o.at! > e.at!);
      } else {
        out.add(e);
      }
    }
    return out;
  }

  @override
  void lightOn(int pitch, RoleId role, Timestamp at) => events.add(LightEvent(true, pitch, at));
  @override
  void lightOff(int pitch, Timestamp at) => events.add(LightEvent(false, pitch, at));
  @override
  void cancelScheduledAfter(Timestamp t) => events.add(LightEvent(false, 0, t, cancel: true));
  @override
  void allOff() => allOffs++;
}

const sources = {'midi': InputCapabilities.midi, 'touch': InputCapabilities.touch, 'mic': InputCapabilities.mic};

/// Drives a session on a [ManualClock]. Times are ms relative to [t0], the
/// moment `start()` is called. Frames tick every 10 ms.
class Harness {
  Harness(
    this.score, {
    Mode mode = Mode.tempo,
    Set<RoleId> played = const {'upper'},
    Set<RoleId> accompanied = const {},
    ResolvedConfig? config,
    StepOptions step = const StepOptions(countInBars: 0),
    double tempoScale = 1,
    PitchRange? range,
    TickRange? loop,
    Map<SourceId, InputCapabilities> inputs = sources,
    this.t0 = 1000,
    RecordingSink? sink,
  }) : sink = sink ?? RecordingSink() {
    clock.set(ms(t0));
    session = PracticeSession(
      score: score,
      selection: PracticeSelection(partId: 'P1', played: played, accompanied: accompanied, loop: loop),
      config: (config ?? const ResolvedConfig()).copyWith(mode: mode),
      clock: clock,
      sources: inputs,
      step: step,
      tempoScale: tempoScale,
      range: range,
      sound: this.sink,
      lights: lights,
    );
    session.feedback.listen(events.add);
  }

  final Score score;
  final num t0;
  final clock = ManualClock();
  final RecordingSink sink;
  final lights = RecordingLights();
  final events = <FeedbackEvent>[];
  late final PracticeSession session;
  final _queue = <(num, Object)>[];
  num _now = 0;

  num get now => _now;

  Timestamp at(num relMs) => ms(t0 + relMs);

  void start() {
    session.start();
    _now = 0;
  }

  void press(
    int? pitch,
    num relMs, {
    SourceId source = 'midi',
    int velocity = 80,
    InputCertainty certainty = InputCertainty.certain,
  }) {
    _queue.add((
      relMs,
      NoteInput(pitch: pitch, at: at(relMs), on: true, velocity: velocity, source: source, certainty: certainty),
    ));
  }

  void release(int pitch, num relMs, {SourceId source = 'midi'}) =>
      _queue.add((relMs, NoteInput(pitch: pitch, at: at(relMs), on: false, source: source)));

  void play(int pitch, num onMs, num offMs, {SourceId source = 'midi', int velocity = 80}) {
    press(pitch, onMs, source: source, velocity: velocity);
    release(pitch, offMs, source: source);
  }

  void pedal(bool down, num relMs) =>
      _queue.add((relMs, ControlInput(controller: 64, value: down ? 127 : 0, at: at(relMs), source: 'midi')));

  /// Advances to [relMs], delivering queued inputs at their own times.
  void runTo(num relMs) {
    while (true) {
      _queue.sort((a, b) => a.$1.compareTo(b.$1));
      final nextFrame = (_now ~/ 10 + 1) * 10;
      final nextInput = _queue.isEmpty ? double.infinity : _queue.first.$1;
      final next = nextInput < nextFrame ? nextInput : nextFrame;
      if (next > relMs) break;
      _now = next;
      clock.set(at(_now));
      if (nextInput == next) {
        final item = _queue.removeAt(0).$2;
        if (item is NoteInput) session.input(item);
        if (item is ControlInput) session.control(item);
      } else {
        session.tick();
      }
    }
    _now = relMs;
    clock.set(at(_now));
    session.tick();
  }

  Iterable<T> feedback<T extends FeedbackEvent>() => events.whereType<T>();

  NoteVerdict verdictAt(int index, [RoleId role = 'upper']) =>
      session.verdicts[notesOf(session.presentedScore, role)[index].id]!;
}
