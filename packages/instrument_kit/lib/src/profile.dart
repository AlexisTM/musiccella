import 'package:score_model/score_model.dart';

import 'fretboard.dart';
import 'inharmonicity.dart' show TuningCurve;
import 'lanes.dart';

class Role {
  const Role(this.id, this.label, this.colour);

  final RoleId id;
  final String label;

  /// ARGB.
  final int colour;

  Map<String, Object?> toJson() => {'id': id, 'label': label, 'colour': colour};
  factory Role.fromJson(Map<String, Object?> j) => Role(j['id'] as String, j['label'] as String, j['colour'] as int);

  @override
  bool operator ==(Object other) => other is Role && other.id == id && other.label == label && other.colour == colour;

  @override
  int get hashCode => Object.hash(id, label, colour);
}

enum VisualizerKind { keyboard, pitchMeter, fretboard }

class InstrumentProfile {
  const InstrumentProfile({
    required this.id,
    required this.name,
    required this.range,
    this.transposition = 0,
    required this.polyphonic,
    required this.clefs,
    required this.roles,
    required this.visualizer,
    this.stretchCentsPerOctave = 0,
    this.maxSpan = 16,
    this.stiffStrings = false,
  });

  final String id;
  final String name;

  /// Sounding range of this particular instrument (after calibration).
  final PitchRange range;

  /// Written to sounding interval in semitones.
  final int transposition;
  final bool polyphonic;
  final List<Clef> clefs;
  final List<Role> roles;
  final VisualizerKind visualizer;

  /// Inharmonic stretch used by the mic detector.
  final double stretchCentsPerOctave;

  /// Widest interval one role can hold at once, in semitones.
  final int maxSpan;

  /// Partials run sharp, so tuning follows a [TuningCurve] instead of
  /// equal temperament.
  final bool stiffStrings;

  Role role(RoleId id) => roles.firstWhere((r) => r.id == id, orElse: () => roles.first);

  LaneLayout? lanes() => switch (visualizer) {
    VisualizerKind.keyboard => KeyboardLayout(range),
    VisualizerKind.pitchMeter => null,
    VisualizerKind.fretboard => FretboardLayout(),
  };

  bool get fretted => visualizer == VisualizerKind.fretboard;

  InstrumentProfile copyWith({String? name, PitchRange? range}) => InstrumentProfile(
    id: id,
    name: name ?? this.name,
    range: range ?? this.range,
    transposition: transposition,
    polyphonic: polyphonic,
    clefs: clefs,
    roles: roles,
    visualizer: visualizer,
    stretchCentsPerOctave: stretchCentsPerOctave,
    maxSpan: maxSpan,
    stiffStrings: stiffStrings,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'range': range.toJson(),
    'transposition': transposition,
    'polyphonic': polyphonic,
    'clefs': [for (final c in clefs) c.toJson()],
    'roles': [for (final r in roles) r.toJson()],
    'visualizer': visualizer.name,
    'stretch': stretchCentsPerOctave,
    'maxSpan': maxSpan,
    'stiffStrings': stiffStrings,
  };

  factory InstrumentProfile.fromJson(Map<String, Object?> j) => InstrumentProfile(
    id: j['id'] as String,
    name: j['name'] as String,
    range: PitchRange.fromJson(j['range'] as Map<String, Object?>),
    transposition: j['transposition'] as int? ?? 0,
    polyphonic: j['polyphonic'] as bool,
    clefs: [for (final c in j['clefs'] as List) Clef.fromJson(c as Map<String, Object?>)],
    roles: [for (final r in j['roles'] as List) Role.fromJson(r as Map<String, Object?>)],
    visualizer: VisualizerKind.values.byName(j['visualizer'] as String),
    stretchCentsPerOctave: (j['stretch'] as num?)?.toDouble() ?? 0,
    maxSpan: j['maxSpan'] as int? ?? 16,
    stiffStrings: j['stiffStrings'] as bool? ?? j['id'] == 'piano',
  );
}

abstract final class PianoRoles {
  static const right = Role('rh', 'Right hand', 0xFF3D7DF5);
  static const left = Role('lh', 'Left hand', 0xFFF08A24);
}

abstract final class GuitarRoles {
  static const melody = Role('melody', 'Melody', 0xFF3D7DF5);
  static const bass = Role('bass', 'Bass', 0xFFF08A24);
}

abstract final class Profiles {
  static const fullRange = PitchRange(21, 108);

  static InstrumentProfile piano([PitchRange range = fullRange]) => InstrumentProfile(
    id: 'piano',
    name: 'Piano',
    range: range,
    polyphonic: true,
    clefs: const [Clef.treble, Clef.bass],
    roles: const [PianoRoles.right, PianoRoles.left],
    visualizer: VisualizerKind.keyboard,
    stretchCentsPerOctave: 1.5,
    // A tenth.
    maxSpan: 16,
    stiffStrings: true,
  );

  /// Soprano recorder: monophonic, mic only, sounds an octave above written.
  static InstrumentProfile recorder() => const InstrumentProfile(
    id: 'recorder',
    name: 'Recorder',
    range: PitchRange(72, 98),
    transposition: 12,
    polyphonic: false,
    clefs: [Clef.treble],
    roles: [Role('melody', 'Melody', 0xFF2BAE66)],
    visualizer: VisualizerKind.pitchMeter,
    maxSpan: 0,
  );

  /// Six-string guitar over [tuning]'s reach, written as it sounds since library scores aren't guitar parts.
  static InstrumentProfile guitar([GuitarTuning tuning = GuitarTuning.standard]) => InstrumentProfile(
    id: 'guitar',
    name: 'Guitar',
    range: PitchRange(tuning.lowest, tuning.highest),
    polyphonic: true,
    clefs: const [Clef.treble],
    roles: const [GuitarRoles.melody, GuitarRoles.bass],
    visualizer: VisualizerKind.fretboard,
    // Open low E under a high melody note.
    maxSpan: 36,
  );

  static InstrumentProfile byId(String id, [PitchRange? range]) => switch (id) {
    'recorder' => recorder(),
    'guitar' => guitar(),
    _ => piano(range ?? fullRange),
  };
}

abstract final class KeyboardSizes {
  static const sizes = [25, 37, 49, 61, 73, 76, 88];

  static PitchRange rangeFor(int keys) => switch (keys) {
    25 => const PitchRange(48, 72),
    37 => const PitchRange(48, 84),
    49 => const PitchRange(36, 84),
    61 => const PitchRange(36, 96),
    73 => const PitchRange(28, 100),
    76 => const PitchRange(28, 103),
    88 => const PitchRange(21, 108),
    _ => throw ArgumentError.value(keys, 'keys', 'not a standard size'),
  };

  /// Closest standard size for a measured range, or null if none fits.
  static int? sizeOf(PitchRange r) => sizes.contains(r.span) ? r.span : null;
}
