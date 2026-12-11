import 'notation.dart';
import 'time.dart';

typedef RoleId = String;
typedef NoteEventId = int;

/// Role left empty by importers; assigned later by an instrument profile.
const RoleId unassignedRole = '';

/// A sounding note on the performance timeline. A whole tied chain is one
/// event pointing at its first head.
class NoteEvent {
  const NoteEvent({
    required this.id,
    required this.pitch,
    required this.start,
    required this.duration,
    this.velocity = 80,
    this.role = unassignedRole,
    this.head,
    this.pass = 1,
    this.ornament = false,
    this.staff = 0,
    this.voice = 1,
    this.stringNumber,
    this.fret,
  });

  final NoteEventId id;

  /// Sounding MIDI pitch.
  final int pitch;
  final Tick start;
  final Tick duration;
  final int velocity;
  final RoleId role;
  final NoteHeadId? head;
  final int pass;
  final bool ornament;

  /// Staff index inside the part, used for role assignment.
  final int staff;
  final int voice;

  /// Fretted position when known: string 1 is the highest-pitched string, fret 0 is open.
  final int? stringNumber;
  final int? fret;

  Tick get end => start + duration;

  NoteEvent copyWith({
    NoteEventId? id,
    int? pitch,
    Tick? start,
    Tick? duration,
    int? velocity,
    RoleId? role,
    NoteHeadId? head,
    bool clearHead = false,
    int? pass,
    bool? ornament,
    int? staff,
    int? voice,
    int? stringNumber,
    int? fret,
    bool clearPosition = false,
  }) => NoteEvent(
    id: id ?? this.id,
    pitch: pitch ?? this.pitch,
    start: start ?? this.start,
    duration: duration ?? this.duration,
    velocity: velocity ?? this.velocity,
    role: role ?? this.role,
    head: clearHead ? null : (head ?? this.head),
    pass: pass ?? this.pass,
    ornament: ornament ?? this.ornament,
    staff: staff ?? this.staff,
    voice: voice ?? this.voice,
    stringNumber: clearPosition ? null : (stringNumber ?? this.stringNumber),
    fret: clearPosition ? null : (fret ?? this.fret),
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'p': pitch,
    's': start,
    'd': duration,
    'v': velocity,
    if (role != unassignedRole) 'r': role,
    if (head != null) 'h': head,
    if (pass != 1) 'pass': pass,
    if (ornament) 'orn': true,
    if (staff != 0) 'st': staff,
    if (voice != 1) 'vo': voice,
    if (stringNumber != null) 'str': stringNumber,
    if (fret != null) 'fr': fret,
  };

  factory NoteEvent.fromJson(Map<String, Object?> j) => NoteEvent(
    id: j['id'] as int,
    pitch: j['p'] as int,
    start: j['s'] as int,
    duration: j['d'] as int,
    velocity: j['v'] as int,
    role: j['r'] as String? ?? unassignedRole,
    head: j['h'] as int?,
    pass: j['pass'] as int? ?? 1,
    ornament: j['orn'] as bool? ?? false,
    staff: j['st'] as int? ?? 0,
    voice: j['vo'] as int? ?? 1,
    stringNumber: j['str'] as int?,
    fret: j['fr'] as int?,
  );

  @override
  bool operator ==(Object other) =>
      other is NoteEvent &&
      other.id == id &&
      other.pitch == pitch &&
      other.start == start &&
      other.duration == duration &&
      other.velocity == velocity &&
      other.role == role &&
      other.head == head &&
      other.pass == pass &&
      other.ornament == ornament &&
      other.staff == staff &&
      other.voice == voice &&
      other.stringNumber == stringNumber &&
      other.fret == fret;

  @override
  int get hashCode =>
      Object.hash(id, pitch, start, duration, velocity, role, head, pass, ornament, staff, voice, stringNumber, fret);

  @override
  String toString() => 'NoteEvent(#$id p$pitch @$start+$duration $role)';
}

enum ControlKind { sustain, soft, sostenuto }

class ControlEvent {
  const ControlEvent(this.at, this.kind, this.value);

  final Tick at;
  final ControlKind kind;

  /// 0..127, 64 and above means down.
  final int value;

  bool get down => value >= 64;

  Map<String, Object?> toJson() => {'at': at, 'k': kind.name, 'v': value};
  factory ControlEvent.fromJson(Map<String, Object?> j) =>
      ControlEvent(j['at'] as int, ControlKind.values.byName(j['k'] as String), j['v'] as int);

  @override
  bool operator ==(Object other) =>
      other is ControlEvent && other.at == at && other.kind == kind && other.value == value;

  @override
  int get hashCode => Object.hash(at, kind, value);
}
