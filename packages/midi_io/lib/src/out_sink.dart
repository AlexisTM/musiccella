import 'package:score_model/score_model.dart';

import 'bytes.dart';
import 'service.dart';

/// Plays through the instrument's own engine over MIDI (7.5). Logical
/// channel 0 goes to the app channel, the lowest channel the keyboard does
/// not transmit on, so a key press never equals a sent message. Further
/// logical channels take the next free ones. The metronome is a GM
/// percussion note on channel 10.
class MidiOutSink implements SoundSink {
  MidiOutSink(
    this.connection, {
    this.latency = defaultLatency,
    Set<int> avoidChannels = const {},
    this.clickPitch = 77,
    this.accentClickPitch = 76,
    this.clickVelocity = 90,
    this.accentClickVelocity = 120,
    this.clickLength = const Duration(milliseconds: 60),
  }) : avoidChannels = Set.unmodifiable(avoidChannels);

  /// Small fixed default for MIDI out to the instrument (7.6), adjustable.
  static const defaultLatency = Duration(milliseconds: 10);

  final MidiConnection connection;

  /// Sends go out this much before their due time.
  Duration latency;

  /// Channels kept free, for example a key light channel.
  final Set<int> avoidChannels;

  /// GM Low Wood Block and Hi Wood Block.
  final int clickPitch;
  final int accentClickPitch;
  final int clickVelocity;
  final int accentClickVelocity;
  final Duration clickLength;

  final _live = <(int, int), List<int>>{};
  final _routes = <int, Set<int>>{};
  final _held = <int, Map<int, int>>{};
  final _touched = <(int, int)>{};
  final _usedChannels = <int>{};
  Set<int>? _channelsFor;
  List<int> _appChannels = const [];
  Timestamp? _quietUntil;

  @override
  OutputCapabilities get capabilities =>
      OutputCapabilities(scheduled: true, reportsPresentedPosition: false, audible: connection.hasOutput);

  /// Physical channels for logical channels 0, 1, 2...
  List<int> get appChannels {
    final sent = connection.transmitChannels;
    if (identical(sent, _channelsFor)) return _appChannels;
    _channelsFor = sent;
    final busy = sent.isEmpty ? const {0} : sent;
    final free = [
      for (var ch = 0; ch < 16; ch++)
        if (ch != MidiBytes.percussionChannel && !busy.contains(ch) && !avoidChannels.contains(ch)) ch,
    ];
    return _appChannels = List.unmodifiable(
      free.isNotEmpty
          ? free
          : [
              for (var ch = 15; ch >= 0; ch--)
                if (ch != MidiBytes.percussionChannel && !busy.contains(ch)) ch,
            ],
    );
  }

  int get appChannel => physicalChannel(0);

  int physicalChannel(int logical) {
    final list = appChannels;
    if (list.isEmpty) return 15;
    return list[logical % list.length];
  }

  Timestamp _due(Timestamp at) => at - latency;

  /// Nothing may land before the delayed silence of [allNotesOff].
  Timestamp? _afterQuiet(Timestamp? at) {
    final quiet = _quietUntil;
    return at != null && quiet != null && at < quiet ? quiet : at;
  }

  void _send(List<int> bytes, Timestamp? at) => connection.send(bytes, at: _afterQuiet(at), tag: this);

  @override
  void scheduleNoteOn(int pitch, int velocity, Timestamp at, {int channel = 0}) {
    if (pitch < 0 || pitch > 127) return;
    final ch = physicalChannel(channel);
    // The mapping moves when the keyboard starts sending on our channel; carry held pedals over.
    if (_routes.putIfAbsent(channel, () => {}).add(ch)) {
      for (final MapEntry(key: cc, value: v) in (_held[channel] ?? const <int, int>{}).entries) {
        _send(MidiBytes.controlChange(ch, cc, v), _due(at));
      }
    }
    _live.putIfAbsent((channel, pitch), () => []).add(ch);
    _touched.add((ch, pitch));
    _usedChannels.add(ch);
    _send(MidiBytes.noteOn(ch, pitch, velocity.clamp(1, 127)), _due(at));
  }

  @override
  void scheduleNoteOff(int pitch, Timestamp at, {int channel = 0}) {
    if (pitch < 0 || pitch > 127) return;
    final chs = _live[(channel, pitch)];
    final ch = chs == null || chs.isEmpty ? physicalChannel(channel) : chs.removeAt(0);
    if (chs != null && chs.isEmpty) _live.remove((channel, pitch));
    _send(MidiBytes.noteOff(ch, pitch), _due(at));
  }

  @override
  void scheduleCc(int cc, int value, Timestamp at, {int channel = 0}) {
    final ch = physicalChannel(channel);
    final v = value.clamp(0, 127);
    final routes = _routes.putIfAbsent(channel, () => {})..add(ch);
    _usedChannels.add(ch);
    _held.putIfAbsent(channel, () => {})[cc] = v;
    for (final r in routes) {
      _send(MidiBytes.controlChange(r, cc, v), _due(at));
    }
  }

  @override
  void scheduleClick(Timestamp at, {bool accent = false}) {
    const ch = MidiBytes.percussionChannel;
    final pitch = accent ? accentClickPitch : clickPitch;
    _touched.add((ch, pitch));
    _send(MidiBytes.noteOn(ch, pitch, accent ? accentClickVelocity : clickVelocity), _due(at));
    // Untagged so cancelScheduledAfter never strands a click that already sounded.
    connection.send(MidiBytes.noteOff(ch, pitch), at: _afterQuiet(_due(at + clickLength)));
  }

  /// Sends already handed to the platform (one [MidiConnection.platformLookahead]
  /// ahead) still land.
  @override
  void cancelScheduledAfter(Timestamp t) => connection.cancelPendingAfter(this, _due(t));

  @override
  void allNotesOff() {
    connection.cancelPending(this);
    void silence(Timestamp? at) {
      for (final (ch, pitch) in _touched) {
        _send(MidiBytes.noteOff(ch, pitch), at);
      }
      for (final ch in _usedChannels) {
        _send(MidiBytes.controlChange(ch, MidiBytes.sustain, 0), at);
        _send(MidiBytes.controlChange(ch, MidiBytes.sostenuto, 0), at);
        _send(MidiBytes.controlChange(ch, MidiBytes.soft, 0), at);
        _send(MidiBytes.controlChange(ch, MidiBytes.allNotesOffController, 0), at);
      }
    }

    silence(null);
    // Note-ons already handed to the platform still land; silence after them too.
    final ahead = connection.platformLookahead;
    if (ahead > Duration.zero) {
      final quiet = connection.clock.now() + ahead;
      silence(quiet);
      _quietUntil = quiet;
    }
    _touched.clear();
    _live.clear();
    _routes.clear();
    _held.clear();
    _usedChannels.clear();
  }
}
