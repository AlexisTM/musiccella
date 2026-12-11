/// A point on the master clock (7.6), in microseconds.
extension type const Timestamp(int micros) implements Object {
  static const zero = Timestamp(0);

  double get seconds => micros / 1e6;

  Timestamp operator +(Duration d) => Timestamp(micros + d.inMicroseconds);
  Timestamp operator -(Duration d) => Timestamp(micros - d.inMicroseconds);
  Duration difference(Timestamp other) => Duration(microseconds: micros - other.micros);
  bool operator <(Timestamp o) => micros < o.micros;
  bool operator <=(Timestamp o) => micros <= o.micros;
  bool operator >(Timestamp o) => micros > o.micros;
  bool operator >=(Timestamp o) => micros >= o.micros;
}

typedef SourceId = String;

/// The one clock everything derives time from (7.6). Implementations convert
/// to and from the platform monotonic clock that MIDI timestamps use.
abstract interface class MasterClock {
  Timestamp now();
  Timestamp fromMonotonicNanos(int nanos);
  int toMonotonicNanos(Timestamp t);
}

/// How sure a source is about [NoteInput.pitch].
enum InputCertainty {
  certain,

  /// Best guess of an unverified onset (mic), shown as a guess.
  guessed,

  /// Same pitch as the app's own sound, too close to call: never judged.
  ambiguous,
}

/// One key press or release, or an unpitched onset when [pitch] is null.
class NoteInput {
  const NoteInput({
    required this.pitch,
    required this.at,
    required this.on,
    this.velocity = 80,
    required this.source,
    this.certainty = InputCertainty.certain,
  });

  const NoteInput.onset({required this.at, required this.source, this.velocity = 80})
    : pitch = null,
      on = true,
      certainty = InputCertainty.certain;

  final int? pitch;
  final Timestamp at;
  final bool on;
  final int velocity;
  final SourceId source;
  final InputCertainty certainty;

  bool get unpitched => pitch == null;

  @override
  String toString() => 'NoteInput(${pitch ?? 'onset'} ${on ? 'on' : 'off'} @${at.micros}us v$velocity $source)';
}

/// A sustain/soft/sostenuto pedal change from an input source.
class ControlInput {
  const ControlInput({required this.controller, required this.value, required this.at, required this.source});
  final int controller;
  final int value;
  final Timestamp at;
  final SourceId source;
}

enum PitchAccuracy { exact, estimated, none }

enum VelocityAccuracy { full, rough, none }

/// What an input source can deliver (7.1).
class InputCapabilities {
  const InputCapabilities({
    required this.pitch,
    required this.octaveReliable,
    required this.releaseDetected,
    required this.velocity,
    required this.unpitchedOnsets,
    this.timestamped = true,
    this.makesOwnSound = false,
  });

  final PitchAccuracy pitch;
  final bool octaveReliable;
  final bool releaseDetected;
  final VelocityAccuracy velocity;
  final bool unpitchedOnsets;

  /// Events carry their own time; false means arrival time is used.
  final bool timestamped;

  /// The instrument sounds by itself when played (an acoustic or digital instrument).
  final bool makesOwnSound;

  static const midi = InputCapabilities(
    pitch: PitchAccuracy.exact,
    octaveReliable: true,
    releaseDetected: true,
    velocity: VelocityAccuracy.full,
    unpitchedOnsets: false,
    makesOwnSound: true,
  );

  static const touch = InputCapabilities(
    pitch: PitchAccuracy.exact,
    octaveReliable: true,
    releaseDetected: true,
    velocity: VelocityAccuracy.none,
    unpitchedOnsets: true,
  );

  static const mic = InputCapabilities(
    pitch: PitchAccuracy.estimated,
    octaveReliable: false,
    releaseDetected: false,
    velocity: VelocityAccuracy.rough,
    unpitchedOnsets: true,
    makesOwnSound: true,
  );

  static const autoplay = InputCapabilities(
    pitch: PitchAccuracy.exact,
    octaveReliable: true,
    releaseDetected: true,
    velocity: VelocityAccuracy.full,
    unpitchedOnsets: true,
  );

  InputCapabilities copyWith({bool? timestamped, bool? makesOwnSound}) => InputCapabilities(
    pitch: pitch,
    octaveReliable: octaveReliable,
    releaseDetected: releaseDetected,
    velocity: velocity,
    unpitchedOnsets: unpitchedOnsets,
    timestamped: timestamped ?? this.timestamped,
    makesOwnSound: makesOwnSound ?? this.makesOwnSound,
  );
}

/// What an output sink can deliver.
class OutputCapabilities {
  const OutputCapabilities({required this.scheduled, required this.reportsPresentedPosition, this.audible = true});

  /// Events can be stamped ahead of time and land on schedule.
  final bool scheduled;

  /// Can serve as the master clock.
  final bool reportsPresentedPosition;

  final bool audible;
}

/// Anything that can make sound on schedule: the native synth, MIDI out to
/// the instrument, or nothing. Times are master clock timestamps.
abstract interface class SoundSink {
  OutputCapabilities get capabilities;
  void scheduleNoteOn(int pitch, int velocity, Timestamp at, {int channel = 0});
  void scheduleNoteOff(int pitch, Timestamp at, {int channel = 0});
  void scheduleCc(int cc, int value, Timestamp at, {int channel = 0});
  void scheduleClick(Timestamp at, {bool accent = false});

  /// Drops events scheduled after [t] that have not played yet. Notes already
  /// sounding keep sounding. Events already handed to hardware may still land.
  void cancelScheduledAfter(Timestamp t);
  void allNotesOff();
}

/// A [SoundSink] that renders ahead of the clock: anything scheduled before
/// [earliestOnTime] is heard late.
abstract interface class RenderHorizon implements SoundSink {
  Timestamp get earliestOnTime;
}

class NullSink implements SoundSink {
  const NullSink();
  @override
  OutputCapabilities get capabilities =>
      const OutputCapabilities(scheduled: true, reportsPresentedPosition: false, audible: false);
  @override
  void scheduleNoteOn(int pitch, int velocity, Timestamp at, {int channel = 0}) {}
  @override
  void scheduleNoteOff(int pitch, Timestamp at, {int channel = 0}) {}
  @override
  void scheduleCc(int cc, int value, Timestamp at, {int channel = 0}) {}
  @override
  void scheduleClick(Timestamp at, {bool accent = false}) {}
  @override
  void cancelScheduledAfter(Timestamp t) {}
  @override
  void allNotesOff() {}
}

/// Clock set manually, for tests and offline rendering.
class ManualClock implements MasterClock {
  ManualClock([this._now = Timestamp.zero]);
  Timestamp _now;
  void set(Timestamp t) => _now = t;
  void advance(Duration d) => _now = _now + d;
  @override
  Timestamp now() => _now;
  @override
  Timestamp fromMonotonicNanos(int nanos) => Timestamp(nanos ~/ 1000);
  @override
  int toMonotonicNanos(Timestamp t) => t.micros * 1000;
}
