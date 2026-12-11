import 'package:score_model/score_model.dart';

import 'bytes.dart';
import 'service.dart';

enum KeyLightMessage {
  /// Note-on with the profile velocity lights, note-off clears.
  noteOn,

  /// Polyphonic key pressure with the profile velocity lights, zero clears.
  polyPressure,
}

/// How one keyboard model lights its keys (7.2). Pure data, stored as JSON.
class KeyLightProfile {
  const KeyLightProfile({
    required this.id,
    required this.label,
    this.deviceNames = const [],
    this.channel = 0,
    this.message = KeyLightMessage.noteOn,
    this.velocity = 1,
    this.requiresLocalControlOff = false,
    required this.audible,
  });

  factory KeyLightProfile.fromJson(Map<String, Object?> json) {
    T field<T>(String key) {
      final v = json[key];
      if (v is T) return v;
      throw FormatException('KeyLightProfile: bad or missing "$key"', json);
    }

    final names = json['deviceNames'] ?? const <Object?>[];
    if (names is! List<Object?> || names.any((n) => n is! String)) {
      throw FormatException('KeyLightProfile: "deviceNames" must be a list of strings', json);
    }
    final messageName = field<String>('message');
    final message = KeyLightMessage.values.where((m) => m.name == messageName).firstOrNull;
    if (message == null) throw FormatException('KeyLightProfile: unknown message "$messageName"', json);
    final channel = field<int>('channel');
    final velocity = field<int>('velocity');
    if (channel < 0 || channel > 15) throw FormatException('KeyLightProfile: channel $channel out of 0..15', json);
    if (velocity < 1 || velocity > 127) {
      throw FormatException('KeyLightProfile: velocity $velocity out of 1..127', json);
    }
    return KeyLightProfile(
      id: field<String>('id'),
      label: field<String>('label'),
      deviceNames: List.unmodifiable(names.cast<String>()),
      channel: channel,
      message: message,
      velocity: velocity,
      requiresLocalControlOff: json['localControlOff'] as bool? ?? false,
      audible: field<bool>('audible'),
    );
  }

  final String id;
  final String label;

  /// Case-insensitive substrings of the device name. Empty: never matched by
  /// name, chosen by hand.
  final List<String> deviceNames;

  /// 0-based.
  final int channel;
  final KeyLightMessage message;
  final int velocity;
  final bool requiresLocalControlOff;

  /// Lighting a key also sounds it on the device.
  final bool audible;

  bool matches(String deviceName) {
    final name = deviceName.toLowerCase();
    return deviceNames.any((n) => n.trim().isNotEmpty && name.contains(n.trim().toLowerCase()));
  }

  List<int> onMessage(int pitch) => switch (message) {
    KeyLightMessage.noteOn => MidiBytes.noteOn(channel, pitch, velocity),
    KeyLightMessage.polyPressure => MidiBytes.polyPressure(channel, pitch, velocity),
  };

  List<int> offMessage(int pitch) => switch (message) {
    KeyLightMessage.noteOn => MidiBytes.noteOff(channel, pitch),
    KeyLightMessage.polyPressure => MidiBytes.polyPressure(channel, pitch, 0),
  };

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    'deviceNames': deviceNames,
    'channel': channel,
    'message': message.name,
    'velocity': velocity,
    'localControlOff': requiresLocalControlOff,
    'audible': audible,
  };

  KeyLightProfile copyWith({
    String? id,
    String? label,
    List<String>? deviceNames,
    int? channel,
    KeyLightMessage? message,
    int? velocity,
    bool? requiresLocalControlOff,
    bool? audible,
  }) => KeyLightProfile(
    id: id ?? this.id,
    label: label ?? this.label,
    deviceNames: deviceNames ?? this.deviceNames,
    channel: channel ?? this.channel,
    message: message ?? this.message,
    velocity: velocity ?? this.velocity,
    requiresLocalControlOff: requiresLocalControlOff ?? this.requiresLocalControlOff,
    audible: audible ?? this.audible,
  );

  @override
  bool operator ==(Object other) =>
      other is KeyLightProfile &&
      other.id == id &&
      other.label == label &&
      _sameList(other.deviceNames, deviceNames) &&
      other.channel == channel &&
      other.message == message &&
      other.velocity == velocity &&
      other.requiresLocalControlOff == requiresLocalControlOff &&
      other.audible == audible;

  @override
  int get hashCode =>
      Object.hash(id, label, Object.hashAll(deviceNames), channel, message, velocity, requiresLocalControlOff, audible);

  @override
  String toString() => 'KeyLightProfile($id, ch $channel, ${message.name}, v$velocity, audible: $audible)';

  static bool _sameList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

abstract final class KeyLightProfiles {
  static const genericId = 'generic-note-on';

  /// Note-on on a chosen channel. Works with any device that lights keys for
  /// incoming notes, and sounds them, hence audible.
  static KeyLightProfile generic({int channel = 0, int velocity = 1}) => KeyLightProfile(
    id: genericId,
    label: 'Note on, channel ${channel + 1}',
    channel: channel,
    velocity: velocity,
    audible: true,
  );

  /// Only the generic profile: brand profiles ship once verified on hardware.
  static final List<KeyLightProfile> builtIn = List.unmodifiable([generic()]);

  /// First profile naming [deviceName], user profiles in [custom] first.
  /// Null when none does; the generic profile is then offered by hand.
  static KeyLightProfile? match(String deviceName, {Iterable<KeyLightProfile> custom = const []}) {
    for (final p in custom.followedBy(builtIn)) {
      if (p.matches(deviceName)) return p;
    }
    return null;
  }
}

enum KeyLightDraftIssue {
  labelEmpty(blocking: true),
  deviceNameBlank(blocking: true),
  channelOutOfRange(blocking: true),
  velocityOutOfRange(blocking: true),

  /// Lights on the channel the keyboard sends on: allowed, but a returned
  /// light message could look like a key press on an echoing device.
  sameChannelAsKeyboard(blocking: false);

  const KeyLightDraftIssue({required this.blocking});
  final bool blocking;
}

/// Editable state behind the manual profile editor.
class KeyLightProfileDraft {
  const KeyLightProfileDraft({
    this.id,
    this.label = '',
    this.deviceNames = const [],
    this.channel = 0,
    this.message = KeyLightMessage.noteOn,
    this.velocity = 1,
    this.requiresLocalControlOff = false,
    this.audible = true,
  });

  factory KeyLightProfileDraft.fromProfile(KeyLightProfile p) => KeyLightProfileDraft(
    id: p.id,
    label: p.label,
    deviceNames: p.deviceNames,
    channel: p.channel,
    message: p.message,
    velocity: p.velocity,
    requiresLocalControlOff: p.requiresLocalControlOff,
    audible: p.audible,
  );

  factory KeyLightProfileDraft.forDevice(String deviceName) =>
      KeyLightProfileDraft(label: deviceName, deviceNames: [deviceName]);

  /// Null for a new profile: [build] derives one from the label.
  final String? id;
  final String label;
  final List<String> deviceNames;
  final int channel;
  final KeyLightMessage message;
  final int velocity;
  final bool requiresLocalControlOff;
  final bool audible;

  KeyLightProfileDraft copyWith({
    String? label,
    List<String>? deviceNames,
    int? channel,
    KeyLightMessage? message,
    int? velocity,
    bool? requiresLocalControlOff,
    bool? audible,
  }) => KeyLightProfileDraft(
    id: id,
    label: label ?? this.label,
    deviceNames: deviceNames ?? this.deviceNames,
    channel: channel ?? this.channel,
    message: message ?? this.message,
    velocity: velocity ?? this.velocity,
    requiresLocalControlOff: requiresLocalControlOff ?? this.requiresLocalControlOff,
    audible: audible ?? this.audible,
  );

  List<KeyLightDraftIssue> validate({int? keyboardChannel}) => [
    if (label.trim().isEmpty) KeyLightDraftIssue.labelEmpty,
    if (deviceNames.any((n) => n.trim().isEmpty)) KeyLightDraftIssue.deviceNameBlank,
    if (channel < 0 || channel > 15) KeyLightDraftIssue.channelOutOfRange,
    if (velocity < 1 || velocity > 127) KeyLightDraftIssue.velocityOutOfRange,
    if (keyboardChannel != null && keyboardChannel == channel) KeyLightDraftIssue.sameChannelAsKeyboard,
  ];

  bool get isValid => !validate().any((i) => i.blocking);

  /// [taken] holds the ids already stored, so a new profile never reuses one.
  KeyLightProfile build({Set<String> taken = const {}}) {
    final blocking = validate().where((i) => i.blocking).toList();
    if (blocking.isNotEmpty) throw StateError('Invalid key light profile: ${blocking.map((i) => i.name).join(', ')}');
    var slug = label.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    if (slug.isEmpty) slug = 'profile';
    var newId = 'custom-$slug';
    for (var n = 2; taken.contains(newId); n++) {
      newId = 'custom-$slug-$n';
    }
    return KeyLightProfile(
      id: id ?? newId,
      label: label.trim(),
      deviceNames: List.unmodifiable(deviceNames.map((n) => n.trim())),
      channel: channel,
      message: message,
      velocity: velocity,
      requiresLocalControlOff: requiresLocalControlOff,
      audible: audible,
    );
  }
}

/// Drives a keyboard's key lights from a [KeyLightProfile]. Same methods as
/// practice_engine's LightSink, so the app adapts it without a dependency.
class KeyLightDriver {
  KeyLightDriver(this.connection, this.profile) {
    if (profile.requiresLocalControlOff) connection.setLocalControl(false);
  }

  /// Gap before relighting a key that is still lit, so the change shows.
  static const darkGap = Duration(milliseconds: 80);

  final MidiConnection connection;
  final KeyLightProfile profile;
  final _lit = <int>{};
  final _touched = <int>{};
  Timestamp? _quietUntil;

  /// Light changes still ahead, with whether the key was lit before each.
  final _ahead = <({Timestamp at, int pitch, bool wasLit})>[];

  bool get audible => profile.audible;

  Set<int> get lit => Set.unmodifiable(_lit);

  void lightOn(int pitch, RoleId role, Timestamp at) {
    if (pitch < 0 || pitch > 127) return;
    at = _afterQuiet(at);
    var when = at;
    if (_lit.contains(pitch)) {
      _remember(at, pitch, true);
      connection.send(profile.offMessage(pitch), at: at, tag: this);
      when = at + darkGap;
    }
    _remember(when, pitch, false);
    _lit.add(pitch);
    _touched.add(pitch);
    connection.send(profile.onMessage(pitch), at: when, tag: this);
  }

  void lightOff(int pitch, Timestamp at) {
    if (!_lit.remove(pitch)) return;
    at = _afterQuiet(at);
    _remember(at, pitch, true);
    connection.send(profile.offMessage(pitch), at: at, tag: this);
  }

  /// Nothing may land before the delayed offs of [allOff].
  Timestamp _afterQuiet(Timestamp at) {
    final quiet = _quietUntil;
    return quiet != null && at < quiet ? quiet : at;
  }

  void _remember(Timestamp at, int pitch, bool wasLit) {
    final now = connection.clock.now();
    _ahead.removeWhere((a) => a.at <= now);
    if (at > now) _ahead.add((at: at, pitch: pitch, wasLit: wasLit));
  }

  /// Drops light changes scheduled after [t]; lit keys stay lit.
  void cancelScheduledAfter(Timestamp t) {
    connection.cancelPendingAfter(this, t);
    // Changes already handed to the platform still land.
    final released = connection.clock.now() + connection.platformLookahead;
    for (var i = _ahead.length - 1; i >= 0; i--) {
      final a = _ahead[i];
      if (a.at <= t || a.at <= released) continue;
      if (a.wasLit) {
        _lit.add(a.pitch);
      } else {
        _lit.remove(a.pitch);
      }
      _ahead.removeAt(i);
    }
  }

  void allOff() {
    connection.cancelPending(this);
    final ahead = connection.platformLookahead;
    final quiet = connection.clock.now() + ahead;
    // Pending offs were cancelled too, so clear every key lit since the last allOff.
    for (final pitch in _touched) {
      connection.send(profile.offMessage(pitch), tag: this);
      if (ahead > Duration.zero) connection.send(profile.offMessage(pitch), at: quiet, tag: this);
    }
    if (ahead > Duration.zero) _quietUntil = quiet;
    _lit.clear();
    _touched.clear();
    _ahead.clear();
  }

  /// Turns every light off and restores local control.
  void dispose() {
    allOff();
    if (profile.requiresLocalControlOff) connection.setLocalControl(true);
  }
}
