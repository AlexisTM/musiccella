part of 'service.dart';

/// An open device: timestamped notes and pedals in, scheduled messages out,
/// loop guard in between. Created by [MidiService.connect].
class MidiConnection {
  MidiConnection._(this._service, this.device, this._timing, {required bool input, required bool output})
    : _input = input,
      _output = output,
      _caps = MidiPortCapabilities(
        timestampedIn: input && _timing.timestampedIn,
        timestampedOut: output && _timing.timestampedOut,
        echoesInput: false,
      ) {
    _scheduler = SendScheduler(clock: _service.clock, release: _write);
    _scheduler.horizon = _platformHorizon;
  }

  /// Undefined controller 102 on channel 16, value 42.
  static const probeMessage = [0xBF, 0x66, 0x2A];

  /// How far ahead messages are handed to a platform that schedules them.
  static const osHorizon = Duration(milliseconds: 50);

  static const _pedals = {MidiBytes.sustain, MidiBytes.sostenuto, MidiBytes.soft};

  final MidiService _service;
  final MidiDeviceInfo device;
  final MidiTiming _timing;
  bool _input;
  bool _output;
  final LoopGuard _guard = LoopGuard();
  late final SendScheduler _scheduler;
  MidiPortCapabilities _caps;
  final _notes = StreamController<NoteInput>.broadcast();
  final _controls = StreamController<ControlInput>.broadcast();
  final _capsCtrl = StreamController<MidiPortCapabilities>.broadcast();
  final _done = Completer<void>();
  final _noteOns = List<int>.filled(16, 0);
  final _channels = <int>{};
  Set<int>? _channelsView;
  var _lateEchoes = 0;
  int? _transmitChannel;
  var _sustain = false;
  var _localControlOff = false;
  var _open = true;
  final _held = <(int, int)>{};
  var _glitched = false;

  /// While glitched, a velocity 127 press not yet released; its release proves the keyboard healthy.
  int? _recovering;
  final _glitchCtrl = StreamController<bool>.broadcast();

  /// For Rockjam keyboards, which after a key held at power-up send each press
  /// as two garbled note-ons and no release. Their sound is always velocity 127,
  /// so anything else is the glitch: it is dropped, held keys are released, and
  /// [glitched] stays true until a clean press is released, as the glitch never
  /// sends releases. Off for any other instrument.
  bool rockjamGuard = false;

  bool get glitched => _glitched;

  Stream<bool> get glitchChanges => _glitchCtrl.stream;
  Completer<void>? _probeEcho;

  MidiPortCapabilities get capabilities => _caps;

  /// Fires when a capability changes after connect: a late echo, or input
  /// timestamps turning unusable or usable again.
  Stream<MidiPortCapabilities> get capabilityChanges => _capsCtrl.stream;

  SourceId get sourceId => 'midi:${device.id}';

  MasterClock get clock => _service.clock;

  bool get hasInput => _input;
  bool get hasOutput => _output;
  bool get isOpen => _open;

  /// Completes when the connection closes, from either side.
  Future<void> get done => _done.future;

  Stream<NoteInput> get notes => _notes.stream;

  /// Sustain (64), sostenuto (66) and soft (67) pedal changes.
  Stream<ControlInput> get controls => _controls.stream;

  /// Last CC64 state from the device.
  bool get sustain => _sustain;

  /// The channel the device sends most notes on, null until it sends.
  int? get transmitChannel => _transmitChannel;

  /// Every channel the device has sent channel messages on.
  /// The same instance until a new channel shows up.
  Set<int> get transmitChannels => _channelsView ??= Set.unmodifiable(_channels);

  /// How far ahead of their due time sends may already be committed to the
  /// platform, out of reach of [cancelPending].
  Duration get platformLookahead => _scheduler.horizon;

  bool get _usesOsTimestamps => _timing.timestampedOut && !_caps.echoesInput;

  Duration get _platformHorizon => _usesOsTimestamps ? osHorizon : Duration.zero;

  /// Sends [bytes] now, or at [at] on the master clock. [tag] groups pending
  /// sends for [cancelPending].
  void send(List<int> bytes, {Timestamp? at, Object? tag}) {
    if (!_open || !_output || bytes.isEmpty) return;
    // Behind queued sends whose timer has not fired yet, so they keep wire order.
    if (at == null || (at <= clock.now() + _scheduler.horizon && _scheduler.pending == 0)) {
      _write(bytes, at);
    } else {
      _scheduler.add(List.of(bytes), at, tag);
    }
  }

  /// Drops sends tagged [tag] that have not reached the platform yet.
  void cancelPending(Object tag) => _scheduler.cancel(tag);

  /// Drops sends tagged [tag] due after [t] that have not reached the platform yet.
  void cancelPendingAfter(Object tag, Timestamp t) => _scheduler.cancelAfter(tag, t);

  /// Local control (CC122) on every channel; restored to on by [close].
  void setLocalControl(bool on) {
    if (!_open || !_output) return;
    for (var ch = 0; ch < 16; ch++) {
      _write(MidiBytes.controlChange(ch, MidiBytes.localControl, on ? 127 : 0), null);
    }
    _localControlOff = !on;
  }

  Future<void> close() async {
    if (!_open) return;
    if (_localControlOff) setLocalControl(true);
    if (identical(_service._connections[device.id], this)) _service._connections.remove(device.id);
    _finish();
    await _service._backend.disconnect(device);
  }

  void _write(List<int> bytes, Timestamp? at) {
    final now = clock.now();
    int? ts;
    if (at != null && at > now && _usesOsTimestamps) {
      ts = _timing.sendTime(clock.toMonotonicNanos(at));
    }
    if (_input) _guard.sent(bytes, now);
    _service._backend.send(device.id, Uint8List.fromList(bytes), timestamp: ts);
  }

  Future<void> _probe(Duration timeout) async {
    final echo = _probeEcho = Completer<void>();
    _write(probeMessage, null);
    try {
      await echo.future.timeout(timeout);
    } on TimeoutException {
      // No echo: the device does not loop input back.
    }
  }

  /// Adds directions in place, so holders of this connection keep working.
  void _upgrade({required bool input, required bool output}) {
    _input |= input;
    _output |= output;
    final caps = _caps.copyWith(
      timestampedIn: _input && _timing.timestampedIn,
      timestampedOut: _output && _timing.timestampedOut && !_caps.echoesInput,
    );
    _scheduler.horizon = _platformHorizon;
    if (caps != _caps) {
      _caps = caps;
      _capsCtrl.add(_caps);
    }
  }

  void _markEcho() {
    if (!_caps.echoesInput) {
      _guard.enabled = true;
      _caps = _caps.copyWith(echoesInput: true, timestampedOut: false);
      // Fire at the due time so the guard queue matches the wire order.
      _scheduler.horizon = _platformHorizon;
      _capsCtrl.add(_caps);
    }
    final echo = _probeEcho;
    if (echo != null && !echo.isCompleted) echo.complete();
  }

  void _receive(Uint8List bytes, int raw, Timestamp arrival) {
    if (!_open || !_input) return;
    Timestamp? at;
    for (final m in MidiBytes.split(bytes)) {
      if (MidiBytes.equal(m, probeMessage)) {
        _markEcho();
        continue;
      }
      final kind = m[0] & 0xF0;
      // Only notes and CCs are ever sent, so nothing else can be an echo.
      if (kind == 0x80 || kind == 0x90 || kind == 0xB0) {
        if (_guard.drop(m, arrival)) continue;
        // An echo the probe missed. Channels the keyboard plays on are its own; note-offs
        // are too easy to play to count, and one match can be the user, so it takes two.
        if (!_guard.enabled && !_channels.contains(m[0] & 0x0F)) {
          final off = LoopGuard.isNoteOff(m);
          if ((!off || _lateEchoes > 0) && _guard.take(m, arrival)) {
            if (!off && ++_lateEchoes > 1) _markEcho();
            continue;
          }
        }
      }
      _handle(m, at ??= _timeOf(raw, arrival));
    }
  }

  Timestamp _timeOf(int raw, Timestamp arrival) {
    if (!_timing.timestampedIn) return arrival;
    final t = _timing.receivedAt(raw, clock, arrival);
    if ((t != null) != _caps.timestampedIn) {
      _caps = _caps.copyWith(timestampedIn: t != null);
      _capsCtrl.add(_caps);
    }
    return t ?? arrival;
  }

  void _handle(List<int> m, Timestamp at) {
    final status = m[0];
    if (status < 0x80 || status >= 0xF0) return;
    final ch = status & 0x0F;
    if (rockjamGuard && !_passesGuard(m, ch, at)) return;
    if (_channels.add(ch)) _channelsView = null;
    _transmitChannel ??= ch;
    switch (status & 0xF0) {
      case 0x90 when m[2] > 0:
        _held.add((ch, m[1]));
        _noteOns[ch]++;
        if (_noteOns[ch] > _noteOns[_transmitChannel!]) _transmitChannel = ch;
        _notes.add(NoteInput(pitch: m[1], at: at, on: true, velocity: m[2], source: sourceId));
      case 0x90:
        _held.remove((ch, m[1]));
        _notes.add(NoteInput(pitch: m[1], at: at, on: false, velocity: 0, source: sourceId));
      case 0x80:
        _held.remove((ch, m[1]));
        _notes.add(NoteInput(pitch: m[1], at: at, on: false, velocity: m[2], source: sourceId));
      case 0xB0 when _pedals.contains(m[1]):
        if (m[1] == MidiBytes.sustain) _sustain = m[2] >= 64;
        _controls.add(ControlInput(controller: m[1], value: m[2], at: at, source: sourceId));
    }
  }

  bool _passesGuard(List<int> m, int ch, Timestamp at) {
    final kind = m[0] & 0xF0;
    if (kind != 0x80 && kind != 0x90) return !_glitched;
    final press = kind == 0x90 && m[2] > 0;
    if (press && (m[2] != 127 || m[1] == 0 || m[1] == 127)) {
      _recovering = null;
      if (!_glitched) {
        _glitched = true;
        _glitchCtrl.add(true);
        for (final (c, p) in _held.toList()) {
          _notes.add(NoteInput(pitch: p, at: at, on: false, velocity: 0, source: sourceId));
          _held.remove((c, p));
        }
      }
      return false;
    }
    if (!_glitched) return true;
    if (press) {
      _recovering = m[1];
    } else if (m[1] == _recovering) {
      _recovering = null;
      _glitched = false;
      _glitchCtrl.add(false);
    }
    return false;
  }

  void _finish() {
    if (!_open) return;
    _open = false;
    _scheduler.clear();
    _guard.clear();
    final echo = _probeEcho;
    if (echo != null && !echo.isCompleted) echo.complete();
    unawaited(_notes.close());
    unawaited(_controls.close());
    unawaited(_capsCtrl.close());
    unawaited(_glitchCtrl.close());
    _done.complete();
  }
}
