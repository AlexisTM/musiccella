import 'package:score_model/score_model.dart';

enum Mode { wait, tempo, listen }

enum HighlightVirtual { off, expected, pressed, both }

enum HighlightPhysical { off, expected }

enum NoteNames { off, letters, solfege }

enum AutoplayMode { off, playedRoles, all }

enum SoundOutput { speakerSynth, midiOut, none }

enum Sounding { userEcho, accompaniment, autoplay, metronome }

enum LayoutClass { regular, compact }

/// On-screen key input. `auto` is on only when no instrument input is present.
enum TouchMode { auto, on, off }

enum OutOfRangePolicy { appPlays, transpose, fold }

T _enumOr<T extends Enum>(List<T> values, Object? name, T fallback) {
  if (name is! String) return fallback;
  for (final v in values) {
    if (v.name == name) return v;
  }
  return fallback;
}

/// What the user asked for. Never used directly: see `ConfigResolver`.
class SessionConfig {
  const SessionConfig({
    this.staff = true,
    this.fallingNotes = true,
    this.visualizer = true,
    this.highlightVirtual = HighlightVirtual.both,
    this.highlightPhysical = HighlightPhysical.off,
    this.noteNames = NoteNames.off,
    this.fingering = false,
    this.midiIn = true,
    this.mic = false,
    this.touch = TouchMode.auto,
    this.autoplay = AutoplayMode.off,
    this.judgeOrnaments = false,
    this.sound = SoundOutput.speakerSynth,
    this.sounding = const {Sounding.userEcho, Sounding.accompaniment, Sounding.autoplay, Sounding.metronome},
    this.lightsAudibleOptIn = false,
    this.outOfRange = OutOfRangePolicy.appPlays,
  });

  static const defaults = SessionConfig();

  final bool staff;
  final bool fallingNotes;
  final bool visualizer;
  final HighlightVirtual highlightVirtual;
  final HighlightPhysical highlightPhysical;
  final NoteNames noteNames;
  final bool fingering;
  final bool midiIn;
  final bool mic;
  final TouchMode touch;
  final AutoplayMode autoplay;
  final bool judgeOrnaments;
  final SoundOutput sound;
  final Set<Sounding> sounding;
  final bool lightsAudibleOptIn;
  final OutOfRangePolicy outOfRange;

  SessionConfig copyWith({
    bool? staff,
    bool? fallingNotes,
    bool? visualizer,
    HighlightVirtual? highlightVirtual,
    HighlightPhysical? highlightPhysical,
    NoteNames? noteNames,
    bool? fingering,
    bool? midiIn,
    bool? mic,
    TouchMode? touch,
    AutoplayMode? autoplay,
    bool? judgeOrnaments,
    SoundOutput? sound,
    Set<Sounding>? sounding,
    bool? lightsAudibleOptIn,
    OutOfRangePolicy? outOfRange,
  }) => SessionConfig(
    staff: staff ?? this.staff,
    fallingNotes: fallingNotes ?? this.fallingNotes,
    visualizer: visualizer ?? this.visualizer,
    highlightVirtual: highlightVirtual ?? this.highlightVirtual,
    highlightPhysical: highlightPhysical ?? this.highlightPhysical,
    noteNames: noteNames ?? this.noteNames,
    fingering: fingering ?? this.fingering,
    midiIn: midiIn ?? this.midiIn,
    mic: mic ?? this.mic,
    touch: touch ?? this.touch,
    autoplay: autoplay ?? this.autoplay,
    judgeOrnaments: judgeOrnaments ?? this.judgeOrnaments,
    sound: sound ?? this.sound,
    sounding: sounding ?? this.sounding,
    lightsAudibleOptIn: lightsAudibleOptIn ?? this.lightsAudibleOptIn,
    outOfRange: outOfRange ?? this.outOfRange,
  );

  Map<String, Object?> toJson() => {
    'staff': staff,
    'fallingNotes': fallingNotes,
    'visualizer': visualizer,
    'highlightVirtual': highlightVirtual.name,
    'highlightPhysical': highlightPhysical.name,
    'noteNames': noteNames.name,
    'fingering': fingering,
    'midiIn': midiIn,
    'mic': mic,
    'touch': touch.name,
    'autoplay': autoplay.name,
    'judgeOrnaments': judgeOrnaments,
    'sound': sound.name,
    'sounding': [
      for (final s in Sounding.values)
        if (sounding.contains(s)) s.name,
    ],
    'lightsAudibleOptIn': lightsAudibleOptIn,
    'outOfRange': outOfRange.name,
  };

  /// Missing or unknown values fall back to [defaults], so old presets load.
  factory SessionConfig.fromJson(Map<String, Object?> j) {
    const d = defaults;
    bool b(String k, bool fallback) => j[k] is bool ? j[k] as bool : fallback;
    final rawSounding = j['sounding'];
    final rawTouch = j['touch'];
    return SessionConfig(
      staff: b('staff', d.staff),
      fallingNotes: b('fallingNotes', d.fallingNotes),
      visualizer: b('visualizer', d.visualizer),
      highlightVirtual: _enumOr(HighlightVirtual.values, j['highlightVirtual'], d.highlightVirtual),
      highlightPhysical: _enumOr(HighlightPhysical.values, j['highlightPhysical'], d.highlightPhysical),
      noteNames: _enumOr(NoteNames.values, j['noteNames'], d.noteNames),
      fingering: b('fingering', d.fingering),
      midiIn: b('midiIn', d.midiIn),
      mic: b('mic', d.mic),
      touch: rawTouch is bool
          ? (rawTouch ? TouchMode.on : TouchMode.off)
          : _enumOr(TouchMode.values, rawTouch, d.touch),
      autoplay: _enumOr(AutoplayMode.values, j['autoplay'], d.autoplay),
      judgeOrnaments: b('judgeOrnaments', d.judgeOrnaments),
      sound: _enumOr(SoundOutput.values, j['sound'], d.sound),
      sounding: rawSounding is List
          ? {
              for (final s in Sounding.values)
                if (rawSounding.contains(s.name)) s,
            }
          : d.sounding,
      lightsAudibleOptIn: b('lightsAudibleOptIn', d.lightsAudibleOptIn),
      outOfRange: _enumOr(OutOfRangePolicy.values, j['outOfRange'], d.outOfRange),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SessionConfig &&
      other.staff == staff &&
      other.fallingNotes == fallingNotes &&
      other.visualizer == visualizer &&
      other.highlightVirtual == highlightVirtual &&
      other.highlightPhysical == highlightPhysical &&
      other.noteNames == noteNames &&
      other.fingering == fingering &&
      other.midiIn == midiIn &&
      other.mic == mic &&
      other.touch == touch &&
      other.autoplay == autoplay &&
      other.judgeOrnaments == judgeOrnaments &&
      other.sound == sound &&
      other.sounding.length == sounding.length &&
      other.sounding.containsAll(sounding) &&
      other.lightsAudibleOptIn == lightsAudibleOptIn &&
      other.outOfRange == outOfRange;

  @override
  int get hashCode => Object.hash(
    staff,
    fallingNotes,
    visualizer,
    highlightVirtual,
    highlightPhysical,
    noteNames,
    fingering,
    midiIn,
    mic,
    touch,
    autoplay,
    judgeOrnaments,
    sound,
    Object.hashAllUnordered(sounding),
    lightsAudibleOptIn,
    outOfRange,
  );
}

/// What the device and connected hardware can do (7.1).
class Capabilities {
  const Capabilities({
    this.midiIn,
    this.micAvailable = false,
    this.touchAvailable = true,
    this.keyWidthMm = 10,
    this.visualizerHasLanes = true,
    this.keyLightDriver = false,
    this.keyLightsAudible = false,
    this.midiOutAvailable = false,
  });

  /// Null when no MIDI input device is connected.
  final InputCapabilities? midiIn;
  final bool micAvailable;

  /// False on a TV.
  final bool touchAvailable;

  /// Narrowest on-screen key width.
  final double keyWidthMm;
  final bool visualizerHasLanes;
  final bool keyLightDriver;
  final bool keyLightsAudible;
  final bool midiOutAvailable;

  Capabilities copyWith({
    InputCapabilities? midiIn,
    bool clearMidiIn = false,
    bool? micAvailable,
    bool? touchAvailable,
    double? keyWidthMm,
    bool? visualizerHasLanes,
    bool? keyLightDriver,
    bool? keyLightsAudible,
    bool? midiOutAvailable,
  }) => Capabilities(
    midiIn: clearMidiIn ? null : (midiIn ?? this.midiIn),
    micAvailable: micAvailable ?? this.micAvailable,
    touchAvailable: touchAvailable ?? this.touchAvailable,
    keyWidthMm: keyWidthMm ?? this.keyWidthMm,
    visualizerHasLanes: visualizerHasLanes ?? this.visualizerHasLanes,
    keyLightDriver: keyLightDriver ?? this.keyLightDriver,
    keyLightsAudible: keyLightsAudible ?? this.keyLightsAudible,
    midiOutAvailable: midiOutAvailable ?? this.midiOutAvailable,
  );
}

/// One value per switch of 6.3, plus [mode] for the listen fallback.
enum ConfigSwitch {
  staff,
  fallingNotes,
  visualizer,
  highlightVirtual,
  highlightPhysical,
  noteNames,
  fingering,
  midiIn,
  mic,
  touch,
  autoplay,
  judgeOrnaments,
  sound,
  sounding,
  mode,
}

enum IssueKind {
  /// Applied, shown as a hint.
  fix,

  /// The switch is disabled with the reason next to it.
  block,

  /// Disabled until `SessionConfig.lightsAudibleOptIn` is set.
  blockUntilOptIn,

  /// Allowed, with advice.
  hint,
}

/// Which resolver rule raised an issue, so the app can pick its own text.
enum ConfigRule {
  noView,
  noInput,
  fallingNoLanes,
  lightsNoDriver,
  lightsAudible,
  echoWithMidiOut,
  echoWithOwnSound,
  micWithSpeaker,
  touchSmallKeys,
  compactThreeViews,
  compactKeepsTouch,
  touchUnavailable,
  micUnavailable,
  midiInUnavailable,
  midiOutUnavailable,
  touchNeedsVisualizer,
}

class ConfigIssue {
  const ConfigIssue({required this.target, required this.kind, required this.reason, required this.rule});

  final ConfigSwitch target;
  final IssueKind kind;
  final String reason;
  final ConfigRule rule;

  @override
  String toString() => 'ConfigIssue(${rule.name} ${kind.name} on ${target.name})';
}

/// Effective values after `ConfigResolver`: every view and input listed here
/// actually works on the device.
class ResolvedConfig {
  const ResolvedConfig({
    this.staff = true,
    this.fallingNotes = true,
    this.visualizer = true,
    this.highlightVirtual = HighlightVirtual.both,
    this.highlightPhysical = HighlightPhysical.off,
    this.noteNames = NoteNames.off,
    this.fingering = false,
    this.midiIn = false,
    this.mic = false,
    this.touch = true,
    this.autoplay = AutoplayMode.off,
    this.judgeOrnaments = false,
    this.sound = SoundOutput.speakerSynth,
    this.sounding = const {Sounding.userEcho, Sounding.accompaniment, Sounding.autoplay, Sounding.metronome},
    this.lightsAudibleOptIn = false,
    this.outOfRange = OutOfRangePolicy.appPlays,
    this.mode = Mode.wait,
    this.keyRuler = false,
    this.touchDisplayOnly = false,
  });

  final bool staff;
  final bool fallingNotes;

  /// The full visualizer is drawn. See [keyRuler] for the thin ruler.
  final bool visualizer;
  final HighlightVirtual highlightVirtual;
  final HighlightPhysical highlightPhysical;
  final NoteNames noteNames;
  final bool fingering;
  final bool midiIn;
  final bool mic;
  final bool touch;
  final AutoplayMode autoplay;
  final bool judgeOrnaments;
  final SoundOutput sound;
  final Set<Sounding> sounding;
  final bool lightsAudibleOptIn;
  final OutOfRangePolicy outOfRange;
  final Mode mode;

  /// The visualizer is reduced to a key ruler under the falling notes.
  final bool keyRuler;

  /// On-screen keys are too narrow to play; the visualizer says so.
  final bool touchDisplayOnly;

  bool get anyView => staff || fallingNotes || visualizer;
  bool get anyInput => midiIn || mic || touch;

  ResolvedConfig copyWith({
    bool? staff,
    bool? fallingNotes,
    bool? visualizer,
    HighlightVirtual? highlightVirtual,
    HighlightPhysical? highlightPhysical,
    NoteNames? noteNames,
    bool? fingering,
    bool? midiIn,
    bool? mic,
    bool? touch,
    AutoplayMode? autoplay,
    bool? judgeOrnaments,
    SoundOutput? sound,
    Set<Sounding>? sounding,
    bool? lightsAudibleOptIn,
    OutOfRangePolicy? outOfRange,
    Mode? mode,
    bool? keyRuler,
    bool? touchDisplayOnly,
  }) => ResolvedConfig(
    staff: staff ?? this.staff,
    fallingNotes: fallingNotes ?? this.fallingNotes,
    visualizer: visualizer ?? this.visualizer,
    highlightVirtual: highlightVirtual ?? this.highlightVirtual,
    highlightPhysical: highlightPhysical ?? this.highlightPhysical,
    noteNames: noteNames ?? this.noteNames,
    fingering: fingering ?? this.fingering,
    midiIn: midiIn ?? this.midiIn,
    mic: mic ?? this.mic,
    touch: touch ?? this.touch,
    autoplay: autoplay ?? this.autoplay,
    judgeOrnaments: judgeOrnaments ?? this.judgeOrnaments,
    sound: sound ?? this.sound,
    sounding: sounding ?? this.sounding,
    lightsAudibleOptIn: lightsAudibleOptIn ?? this.lightsAudibleOptIn,
    outOfRange: outOfRange ?? this.outOfRange,
    mode: mode ?? this.mode,
    keyRuler: keyRuler ?? this.keyRuler,
    touchDisplayOnly: touchDisplayOnly ?? this.touchDisplayOnly,
  );

  /// The effective values as a request. Device fallbacks are baked in, so
  /// never save this as a preset; save the requested [SessionConfig].
  SessionConfig toSessionConfig() => SessionConfig(
    staff: staff,
    fallingNotes: fallingNotes,
    visualizer: visualizer,
    highlightVirtual: highlightVirtual,
    highlightPhysical: highlightPhysical,
    noteNames: noteNames,
    fingering: fingering,
    midiIn: midiIn,
    mic: mic,
    touch: touch ? TouchMode.on : TouchMode.off,
    autoplay: autoplay,
    judgeOrnaments: judgeOrnaments,
    sound: sound,
    sounding: sounding,
    lightsAudibleOptIn: lightsAudibleOptIn,
    outOfRange: outOfRange,
  );
}
