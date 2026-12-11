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
  final bool _input;
  final bool _output;
  final LoopGuard _guard = LoopGuard();
  late final SendScheduler _scheduler;
  MidiPortCapabilities _caps;
  final _notes = StreamController<NoteInput>.broadcast();
  final _controls = StreamController<ControlInput>.broadcast();
  final _capsCtrl = StreamController<MidiPortCapabilities>.broadcast();
  final _done = Completer<void>();
  final _noteOns = List<int>.filled(16, 0);
  final _channels = <int>{};
  int? _transmitChannel;
  var _sustain = false;
  var _localControlOff = false;
  var _open = true;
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
  Set<int> get transmitChannels => Set.unmodifiable(_channels);

  /// How far ahead of their due time sends may already be committed to the
  /// platform, out of reach of [cancelPending].
  Duration get platformLookahead => _scheduler.horizon;

  bool get _usesOsTimestamps => _timing.timestampedOut && !_caps.echoesInput;

  Duration get _platformHorizon => _usesOsTimestamps ? osHorizon : Duration.zero;

  /// Sends [bytes] now, or at [at] on the master clock. [tag] groups pending
  /// sends for [cancelPending].
  void send(List<int> bytes, {Timestamp? at, Object? tag}) {
    if (!_open || !_output || bytes.isEmpty) return;
    if (at == null || at <= clock.now() + _scheduler.horizon) {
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
    _guard.sent(bytes, now);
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
      if (_guard.drop(m, arrival)) continue;
      // An echo the probe missed; note-offs are too easy to play to count.
      if (!_guard.enabled && !LoopGuard.isNoteOff(m) && _guard.take(m, arrival)) {
        _markEcho();
        continue;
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
    _channels.add(ch);
    _transmitChannel ??= ch;
    switch (status & 0xF0) {
      case 0x90 when m[2] > 0:
        _noteOns[ch]++;
        if (_noteOns[ch] > _noteOns[_transmitChannel!]) _transmitChannel = ch;
        _notes.add(NoteInput(pitch: m[1], at: at, on: true, velocity: m[2], source: sourceId));
      case 0x90:
        _notes.add(NoteInput(pitch: m[1], at: at, on: false, velocity: 0, source: sourceId));
      case 0x80:
        _notes.add(NoteInput(pitch: m[1], at: at, on: false, velocity: m[2], source: sourceId));
      case 0xB0 when _pedals.contains(m[1]):
        if (m[1] == MidiBytes.sustain) _sustain = m[2] >= 64;
        _controls.add(ControlInput(controller: m[1], value: m[2], at: at, source: sourceId));
    }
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
    _done.complete();
  }
}
