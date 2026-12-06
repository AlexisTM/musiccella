# Package contracts

Public API each package must expose so the others and the app can be built in parallel. Shapes only; bodies live in the packages. `docs/design.md` is the source of truth for behaviour; this file pins names. A package may add more public API, it may not rename or drop what is listed here.

Shared types already implemented in `packages/score_model` (read its `lib/src/*.dart`): `Score`, `Part`, `Staff`, `StaffMeasure`, `Voice`, `Element`/`Chord`/`Rest`, `NoteHead`, `Spelling`, `NotatedDuration`, `MeasureInfo`, `RepeatStructure` + marks, `PlaybackOrder`, `UnrolledMeasure`, `NoteEvent`, `ControlEvent`, `TempoMap`, `TimeSignature`, `KeySignature`, `Clef`, `PitchRange`, `TickRange`, `ScoreCodec`, `ScoreBuilder`, `splitTicks`, and the I/O types `Timestamp`, `MasterClock`, `ManualClock`, `NoteInput` (+ `InputCertainty`), `ControlInput`, `InputCapabilities`, `OutputCapabilities`, `SoundSink`, `NullSink`. `SoundSink.cancelScheduledAfter(Timestamp t)` drops events due after `t` that have not played; sounding notes keep sounding.

Conventions
- Importers leave `NoteEvent.role` as `unassignedRole` and set `NoteEvent.staff`. Roles are assigned later by `instrument_kit`.
- Notation and performance share one tick base (`Score.ticksPerQuarter`). Without repeats, written tick == performance tick. With repeats, `PlaybackOrder` segments give the shift.
- The words piano, hand, keyboard (and plurals) must not appear in `score_model`, `score_io`, `practice_engine` (identifiers, strings, comments). Use "role", "upper"/"lower", "instrument".

## score_io

- `abstract interface class ScoreImporter { bool canRead(Uint8List bytes, String name); Score read(Uint8List bytes, {String? name}); }`
- `MidiImporter`, `MusicXmlImporter` (`.musicxml`, `.xml`, `.mxl`), `MuseScoreImporter` (`.mscz`, `.mscx`, v3 and v4), `AbcImporter({int tune = 0})` with `static List<String> tuneTitles(String text)`.
- `class ImportRegistry { ImportRegistry([List<ScoreImporter>? importers]); Score read(Uint8List bytes, String name); }` throws `ImportException { String message; }`.
- `class MidiExporter { Uint8List write(Score score); }` (performance layer, SMF type 1, one track per part).
- `class RepeatUnroller { PlaybackOrder unroll(List<MeasureInfo> measures, RepeatStructure repeats); }`
- `class PerformanceDeriver { Score derive(Score notationOnly); }` unrolls, merges ties into one event per chain, applies articulation lengths, expands grace notes and ornaments into `ornament: true` events, reads pedal directions into `ControlEvent`s, builds the tempo map from tempo marks.
- `class Quantizer { Quantizer([QuantizerOptions options]); Score buildNotation(Score performanceOnly); }` grid snap, tuplets, voice separation, rests, ties across bars, key estimation, spelling. Performance layer untouched.
- `class RoleSplitter { List<NoteEvent> split(List<NoteEvent> notes, {required RoleId upper, required RoleId lower, required int maxSpan, int initialSplit = 60}); }` moving split point; each role's simultaneous notes never exceed `maxSpan` semitones.
- ABC staff grouping: voices inside `%%score { A | B }` (or `%%staves`) braces form one part with one staff per voice, in order. Voices outside braces are separate parts. No `%%score` line: each `V:` is its own part; a tune with no `V:` is one part, one staff.

## practice_engine

Config
- `enum Mode { wait, tempo, listen }`
- `enum HighlightVirtual { off, expected, pressed, both }`, `enum HighlightPhysical { off, expected }`, `enum NoteNames { off, letters, solfege }`, `enum AutoplayMode { off, playedRoles, all }`, `enum SoundOutput { speakerSynth, midiOut, none }`, `enum Sounding { userEcho, accompaniment, autoplay, metronome }`, `enum LayoutClass { regular, compact }`, `enum OutOfRangePolicy { appPlays, transpose, fold }`.
- `class SessionConfig` fields: `staff`, `fallingNotes`, `visualizer` (bool), `highlightVirtual`, `highlightPhysical`, `noteNames`, `fingering` (bool), `midiIn`, `mic` (bool), `touch` (`TouchMode { auto, on, off }`, auto = on when no instrument input), `autoplay`, `judgeOrnaments` (bool), `sound`, `sounding` (`Set<Sounding>`), `lightsAudibleOptIn` (bool), `outOfRange`. `copyWith`, `toJson`, `fromJson`, `static const defaults`.
- `class Capabilities` fields: `midiIn` (`InputCapabilities?`, null when no device), `micAvailable`, `touchAvailable` (false on TV), `keyWidthMm` (double), `visualizerHasLanes`, `keyLightDriver` (bool), `keyLightsAudible` (bool), `midiOutAvailable`.
- `enum ConfigSwitch` one value per switch in 6.3, plus `mode`. `enum IssueKind { fix, block, blockUntilOptIn, hint }`. `class ConfigIssue { ConfigSwitch target; IssueKind kind; ConfigRule rule; String reason; }`
- `class ResolvedConfig` same fields as `SessionConfig` (effective values) plus `Mode mode`, `bool keyRuler` (keyboard drawn as ruler), `bool touchDisplayOnly`.
- `abstract final class ConfigResolver { static ({ResolvedConfig config, List<ConfigIssue> issues}) resolve(SessionConfig c, Capabilities caps, LayoutClass layout, Mode mode); }`

Session
- `class PracticeSelection { PartId partId; Set<RoleId> played; Set<RoleId> accompanied; TickRange? loop; }`
- `class StarThresholds { double one, two, three; }` (accuracy needed per star).
- `class StepOptions { bool anyPitch; bool hideNotes; bool forceJudgeOrnaments; int revealAfterFailures; StarThresholds stars; int countInBars; }` with sensible defaults (`revealAfterFailures: 3`, `countInBars: 1`).
- `class PracticeSession` constructor named args: `Score score`, `PracticeSelection selection`, `ResolvedConfig config`, `MasterClock clock`, `Map<SourceId, InputCapabilities> sources`, `StepOptions step`, `double tempoScale` (0.25..1.5), `PitchRange? range`, `SoundSink sound`, `LightSink? lights`.
  - Control: `start()`, `pause()`, `resume()`, `stop()`, `seek(Tick t)`, `setTempoScale(double)` (any time; output already scheduled is re-timed), `setLoop(TickRange?)`, `setSpeedTrainer(SpeedTrainer?)` (jumps to its start tempo; null stops it).
  - Input: `input(NoteInput)`, `control(ControlInput)`.
  - `void tick()` called every frame; advances transport, emits misses, schedules output ahead (accompaniment, autoplay, metronome, lights) into `sound`/`lights`.
  - Views: `double get positionTicks` (fractional), `TransportState get state`, `Set<int> get expectedPitches`, `Set<int> get pressedPitches`, `Stream<FeedbackEvent> get feedback`, `Map<NoteEventId, NoteVerdict> get verdicts`, `Score get presentedScore` (after range adaptation), `Set<NoteEventId> get appPlays`, `double get tempoScale`, `SpeedTrainer? get speedTrainer`, `TrainerState? get trainerState`.
  - `SessionResult result()`.
- `enum TransportState { stopped, countIn, running, waiting, paused, finished }`
- `abstract interface class LightSink { void lightOn(int pitch, RoleId role, Timestamp at); void lightOff(int pitch, Timestamp at); void cancelScheduledAfter(Timestamp t); void allOff(); }`
- `class SpeedTrainer { double start; double target; double step; int cleanLoopsPerStep; int poorLoopsPerStep; double cleanAccuracy; TrainerState next(TrainerState s, double passAccuracy); }` with defaults 0.6, 1.0, 0.05, 2, 2, 0.9; `class TrainerState { double scale; int clean; int poor; }`.
- `sealed class FeedbackEvent` with `NoteJudged(NoteVerdict)`, `WrongNote(int? pitch, InputCertainty certainty, Timestamp at)`, `GroupSatisfied(int groupIndex, bool firstTry)`, `GroupRevealed(int groupIndex)`, `TempoChanged(double scale, TempoChangeReason reason)` (`enum TempoChangeReason { user, trainer }`), `Finished(SessionResult)`.
- `enum PitchVerdict { ok, wrongOctave, wrong, notJudged }`, `enum OnsetVerdict { perfect, early, late, missed }`, `enum HoldVerdict { ok, short, notJudged }`, `class NoteVerdict { NoteEventId note; PitchVerdict pitch; OnsetVerdict onset; HoldVerdict hold; Duration? offset; int? playedPitch; }`
- `class SessionResult { double accuracy; Map<int, int> timingHistogram; List<NoteVerdict> verdicts; int stars; int extras; List<RecordedNote> recording; }`, `class RecordedNote { NoteEventId note; int originalPitch; int presentedPitch; int? playedPitch; NoteVerdict verdict; }`
- `class AutoplaySource` feeds expected notes as `NoteInput`s with perfect timing (source id `autoplay`).
- `class RangeAdapter { static RangeAdaptation adapt(Score s, PartId part, PitchRange range, OutOfRangePolicy policy); }` returns presented score, `Map<NoteEventId, int> originalPitch`, `Set<NoteEventId> appPlays`.

Curriculum logic
- `class SkillMastery { double score; DateTime updated; }`, `abstract final class Mastery { static SkillMastery update(SkillMastery? old, double result, DateTime now); static double current(SkillMastery m, DateTime now); }`
- `class GeneratorRole { RoleId id; Clef clef; int staff; PitchRange comfortable; }`
- `class ExerciseGenerator { Score generate(Map<String, double> weakSkills, GeneratorRole role, int bars, int seed); }` skills use tags `note:C4`, `role:<id>`, `rhythm:quarters|halves|eighths|dotted`, `interval:second|third|fourth|fifth|octave`, `chord:C|F|G|Am...`.
- `abstract final class Workout { static WorkoutPlan plan(Map<String, SkillMastery> mastery, List<String> knownSongIds, int seed, DateTime now); }` → three drills plus one song.

## instrument_kit

- `class Role { RoleId id; String label; int colour; }`
- `enum VisualizerKind { keyboard, pitchMeter }`
- `class InstrumentProfile { String id; String name; PitchRange range; int transposition; bool polyphonic; List<Clef> clefs; List<Role> roles; VisualizerKind visualizer; double stretchCentsPerOctave; bool stiffStrings; }`, `copyWith`, `toJson`, `fromJson`, `LaneLayout? lanes()`.
- `class InharmonicityModel { InharmonicityModel({typical = uprightCurve, Map<int, BMeasurement> measured}); double b(int pitch); double log10B(int pitch); InharmonicityModel withMeasurement(int pitch, BMeasurement m); withoutMeasurements(); measuredToJson(); withMeasuredJson(json); }`, `class BMeasurement { double b; double sigmaLog10; DateTime at; BMeasurement.fromFit(b, sigmaB, at); merge(newer); }`.
- `class TuningCurve { TuningCurve.solve(double Function(int pitch) b, {PitchRange range, double a4 = 440}); double fundamentalHz(int pitch); double partialHz(int pitch, int n); double centsFromEqual(int pitch); double beatHz(lower, p, upper, q); double mismatchCents(lower, p, upper, q); }`.
- `abstract interface class LaneLayout { int get laneCount; LaneSlot? slotOf(NoteEvent n); }`, `class LaneSlot { int lane; double left; double width; bool raised; }` (normalized 0..1 across the visualizer).
- `class KeyboardLayout implements LaneLayout` with `KeyGeometry key(int pitch)`, `List<int> get whiteKeys`, `bool isBlack(int pitch)`.
- `abstract final class Profiles { static InstrumentProfile piano([PitchRange range]); static InstrumentProfile recorder(); }`
- `abstract final class KeyboardSizes { static const sizes = [25, 37, 49, 61, 73, 76, 88]; static PitchRange rangeFor(int keys); }`
- `class RoleAssigner { Score assign(Score s, InstrumentProfile p, {Map<PartId, List<RoleId>>? staffRoles}); }`
- `class MidiRangeCalibration`, `class MicRangeCalibration` state machines.

## midi_io

- `class MidiDeviceInfo { String id; String name; MidiLink link; bool hasInput; bool hasOutput; }`, `enum MidiLink { usb, ble, network, virtual }`
- `class MidiPortCapabilities { bool timestampedIn; bool timestampedOut; bool echoesInput; }`
- `class MidiService { MidiService({required MasterClock clock, MidiBackend? backend}); Stream<List<MidiDeviceInfo>> get devices; Future<void> startScan({bool ble = true}); Future<void> stopScan(); Future<MidiConnection> connect(MidiDeviceInfo d); Future<void> dispose(); }`
- `class MidiConnection { MidiDeviceInfo device; MidiPortCapabilities capabilities; Stream<NoteInput> get notes; Stream<ControlInput> get controls; int? get transmitChannel; void send(List<int> bytes, {Timestamp? at, Object? tag}); void cancelPending(Object tag); void cancelPendingAfter(Object tag, Timestamp t); Future<void> close(); }`
- `class MidiOutSink implements SoundSink`, `class LoopGuard`, `class KeyLightProfile` (data, JSON), `class KeyLightDriver` (same methods as `LightSink`, adapted by the app) `{ bool get audible; void cancelScheduledAfter(Timestamp t); }`, `abstract final class KeyLightProfiles { static List<KeyLightProfile> builtIn; static KeyLightProfile? match(String deviceName); }`.

## audio_io

- `class AudioEngine { static Future<AudioEngine> start({int sampleRate = 48000}); NativeSynth get synth; MasterClock get clock; Duration get outputLatency; void setLatencyCorrection(Duration d); Future<MicStream> openMic(); Future<void> dispose(); }`
- `abstract interface class Synth { Future<void> loadInstrument(SoundSource s); void scheduleNoteOn(int pitch, int velocity, int atFrame, {int channel}); void scheduleNoteOff(int pitch, int atFrame, {int channel}); void scheduleCc(int cc, int value, int atFrame, {int channel}); int get presentedFrame; void allNotesOff(); }`
- `class NativeSynth implements SoundSink { void cancelAfterFrame(int frame); }` (native event `AI_EV_CANCEL_AFTER` drops queued events after the frame); its frame-based `Synth` is `synth.frames` (Timestamp is an extension type over int, so one class cannot overload both).
- `class SoundSource { String id; String name; SoundSourceKind kind; String path; }`, `enum SoundSourceKind { sf2, sf3, npno }`, `abstract final class SoundSourceImporter { static Future<SoundSource> import(Uint8List bytes, String name, Directory into); }`.
- `class MicStream { Stream<NoteInput> get notes; void setExpected(Set<int> pitches); void setInstrument(PitchRange range, {required bool polyphonic, double stretchCentsPerOctave}); Stream<double> get level; Future<void> close(); }`
- `class SalienceDetector`, `class OnsetDetector`, `class PitchTracker` (YIN/MPM) usable on raw `Float32List` frames, so tests run without devices.
- `class Tuner { Tuner({int sampleRate, PitchRange range, double stretchCentsPerOctave, double referenceHz = 440, double Function(int pitch)? target, double Function(int pitch)? priorB}); TunerReading? process(Float32List samples); void dispose(); }`, `class TunerReading { double hz; double confidence; int pitch; double cents; double? targetHz; PartialFit? fit; double? b; }`.
- `class PartialAnalyzer { PartialAnalyzer({int sampleRate, int maxPartials = 24, double? maxHz, double minSnr = 20, bool exact = false}); PartialFit? analyze(List<double> samples, double roughHz, {double priorB, double? fixedB}); void dispose(); }`, `class PartialFit { double f0; double b; double sigmaCents; double sigmaB; List<Partial> partials; double seconds; double get fundamentalHz; double partialHz(int n); }`, `class Partial { int n; double hz; double snr; double power; }`. Native: `ai_spec_create/destroy/power` (double precision real FFT), `ai_dtft_power` (batched exact DTFT), `ai_decimate`.
- `class LoopbackCalibrator { Future<LoopbackResult> run(AudioEngine e); }`, `class LoopbackResult { Duration micLatency; Map<int, double> ownLevelByBand; }`.

## notation_render

- `class StaffLayout { factory StaffLayout.compute(Score score, {required PartId part, double? pixelsPerQuarter, NoteNames noteNames, bool fingering}); double get pixelsPerQuarter; double xOfTick(num performanceTick); double get height; static double autoPixelsPerQuarter(Score score, PartId part); }` (`NoteNames` here is a local enum `{ off, letters, solfege }` to avoid depending on practice_engine.)
- `class StaffPainter extends CustomPainter { StaffPainter({required StaffLayout layout, required ValueListenable<double> position, double playheadFraction = 0.25, Map<NoteEventId, Color> noteColours, Color Function(RoleId)? roleColour, bool hideNotes, Set<NoteEventId> appPlays}); }`
- `class StaffView extends StatefulWidget` with pinch zoom over `pixelsPerQuarter`.
- Font: Bravura (SIL OFL) at `packages/notation_render/fonts/Bravura.otf`, licence file next to it.
