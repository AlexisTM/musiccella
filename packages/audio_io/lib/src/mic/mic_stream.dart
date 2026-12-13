import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show internal, visibleForTesting;
import 'package:score_model/score_model.dart';

import '../dsp/multi_pitch.dart';
import '../engine.dart';
import '../native/bindings.dart';
import '../own_sound.dart';
import 'input_gain.dart';
import 'mic_worker.dart';
import 'note_detector.dart';

/// Captured samples with their place on the output timeline.
class MicBlock {
  const MicBlock(this.samples, this.firstIndex, this.firstTimelineFrame);
  final Float32List samples;

  /// Capture index of the first sample since the mic opened.
  final int firstIndex;

  /// Presented-frame timeline position of the first sample, as the platform
  /// stamps it (before the calibrated mic latency is removed).
  final double firstTimelineFrame;
}

/// The microphone as a note source (7.3). Polyphonic instruments go through the
/// harmonic comb [NoteDetector]; monophonic ones through [MonophonicNoteTracker].
///
/// Reading and detection run on an isolate of their own; this side only hears what was found.
class MicStream {
  MicStream.internal(this._engine, this._native, this._onClose) {
    _info = calloc<AiMicInfo>();
    _gain = _GainMirror(this);
    _inbox.listen(_onMessage);
    _own.onChange = _ownSink;
    _engine.clock.onCorrection = _correctionSink;
    Isolate.spawn(
      micWorkerMain,
      MicBoot(
        _inbox.sendPort,
        _native.address,
        _engine.sampleRate,
        _engine.latencyCorrection.inMicroseconds,
        _own.snapshot(),
      ),
      errorsAreFatal: false,
      onError: _inbox.sendPort,
      onExit: _inbox.sendPort,
      debugName: 'mic',
    ).then<void>(
      (_) {},
      onError: (Object e, StackTrace s) {
        _workerGone();
        Zone.current.handleUncaughtError(e, s);
      },
    );
  }

  /// Brings a quiet mic up to the level the detectors expect; everything downstream hears the gained signal.
  /// A mirror of the worker's: [InputGain.db] is as of the last [level] tick.
  InputGain get inputGain => _gain;
  late final _GainMirror _gain;

  /// A fixed input gain in dB, or null to follow the room.
  void setInputGain(double? db) {
    _check();
    _gain.manualDb = db;
  }

  /// Own-sound levels as captured, before [inputGain].
  Map<int, double> _ownRaw = const {};
  double _ownAtDb = 0;

  static const SourceId source = 'mic';

  final AudioEngine _engine;
  final Pointer<AiEngine> _native;
  final void Function() _onClose;

  final _inbox = ReceivePort();
  SendPort? _worker;
  final List<(MicOp, Object?)> _queued = [];
  final _started = Completer<void>();
  final _stopped = Completer<void>();
  Future<void>? _closing;
  late final void Function(Object) _ownSink = _ownChanged;
  late final void Function(Duration) _correctionSink = _correctionChanged;
  bool _ownWrite = false;

  /// Completes once the worker reads the microphone.
  @internal
  Future<void> get started => _started.future;

  /// Takes what the app plays out of the mic signal before detection.
  bool get subtractOwnSound => _subtractOwnSound;
  set subtractOwnSound(bool on) {
    _subtractOwnSound = on;
    _send(MicOp.subtract, on);
  }

  bool _subtractOwnSound = true;
  late final Pointer<AiMicInfo> _info;

  final _notes = StreamController<NoteInput>.broadcast();
  final _level = StreamController<double>.broadcast();
  late final _blocks = StreamController<MicBlock>.broadcast(
    onListen: () => _send(MicOp.blocks, true),
    onCancel: () => _send(MicOp.blocks, false),
  );

  PitchRange _range = const PitchRange(21, 108);
  MicResponse _response = MicResponse.fast;
  MicDetection _detection = MicDetection.standard;
  int _aiDeadlineMs = MicDetection.defaultAiDeadlineMs;
  MultiPitchModel? _mpeModel;

  /// The model the worker holds a copy of.
  MultiPitchModel? _sentModel;
  bool _polyphonic = true;
  double _stretch = 0;
  Duration? _micLatency;
  double _offset = 0;
  bool _closed = false;

  OwnSoundModel get _own => _engine.synth.own;

  Stream<NoteInput> get notes => _notes.stream;

  /// Input level 0..1 (dBFS from -60 to 0), about twenty times a second.
  Stream<double> get level => _level.stream;

  /// Raw captured audio, for calibration.
  Stream<MicBlock> get blocks => _blocks.stream;

  bool get isClosed => _closed;

  InputCapabilities get capabilities => _polyphonic
      ? InputCapabilities.mic
      : const InputCapabilities(
          pitch: PitchAccuracy.estimated,
          octaveReliable: true,
          releaseDetected: true,
          velocity: VelocityAccuracy.rough,
          unpitchedOnsets: false,
          makesOwnSound: true,
        );

  void setExpected(Set<int> pitches) => _send(MicOp.expected, Set<int>.of(pitches));

  void setInstrument(PitchRange range, {required bool polyphonic, double stretchCentsPerOctave = 0}) {
    _check();
    _range = range;
    _polyphonic = polyphonic;
    _stretch = stretchCentsPerOctave;
    final model = _mpeModel;
    final keep = !polyphonic || identical(model, _sentModel);
    _send(
      MicOp.instrument,
      MicInstrument(
        range,
        polyphonic: polyphonic,
        stretch: stretchCentsPerOctave,
        tuning: NoteDetectorTuning.forResponse(_response, detection: detection, aiDeadlineMs: _aiDeadlineMs),
        analysis: _response.analysis,
        keepModel: keep,
        model: keep ? null : model,
        backend: model?.backend,
        budget: model?.budget,
      ),
    );
    if (!keep) _sentModel = model;
  }

  MicResponse get response => _response;

  /// How soon the polyphonic detector answers a strike; see [MicResponse].
  void setResponse(MicResponse response) {
    _check();
    if (response == _response) return;
    _response = response;
    if (_polyphonic) setInstrument(_range, polyphonic: true, stretchCentsPerOctave: _stretch);
  }

  /// The detection in effect: AI only once it has a model.
  MicDetection get detection => _mpeModel == null ? MicDetection.standard : _detection;

  int get aiDeadlineMs => _aiDeadlineMs;

  /// Who judges chords; [MicDetection.ai] needs [model], one shared by every stream.
  void setDetection(MicDetection detection, {int? aiDeadlineMs, MultiPitchModel? model}) {
    _check();
    final ms = MicDetection.snapAiDeadline(aiDeadlineMs ?? _aiDeadlineMs);
    if (detection == _detection && ms == _aiDeadlineMs && identical(model, _mpeModel)) return;
    _detection = detection;
    _aiDeadlineMs = ms;
    _mpeModel = model;
    if (_polyphonic) setInstrument(_range, polyphonic: true, stretchCentsPerOctave: _stretch);
  }

  /// Raw mic input latency from [LoopbackCalibrator] for this device.
  void setMicLatency(Duration d) {
    _micLatency = d;
    _send(MicOp.micLatency, d.inMicroseconds);
  }

  Duration? get micLatency => _micLatency;

  /// Own sound level at the mic per pitch band, from [LoopbackCalibrator].
  void setOwnLevels(Map<int, double> levelByBand) {
    _ownRaw = Map.unmodifiable(levelByBand);
    _send(MicOp.ownLevels, _ownRaw);
    _mirrorOwnLevels();
  }

  /// The worker gains its own copy; this keeps the engine's model saying the same.
  void _mirrorOwnLevels() {
    _ownAtDb = _gain.db;
    final g = _gain.linear;
    _ownWrite = true;
    _own.levelByBand = Map.unmodifiable({for (final e in _ownRaw.entries) e.key: e.value * g});
    _ownWrite = false;
  }

  void _correctionChanged(Duration d) => _send(MicOp.correction, d.inMicroseconds);

  void _ownChanged(Object change) {
    if (!_ownWrite) _send(MicOp.ownChange, change);
  }

  /// Input latency the platform reports now; the stamps already include it.
  Duration get platformInputLatency {
    _check();
    aiEngineMicInfo(_native, _info);
    return Duration(microseconds: _info.ref.inputLatencyNs ~/ 1000);
  }

  int get droppedSamples {
    _check();
    aiEngineMicInfo(_native, _info);
    return _info.ref.dropped;
  }

  /// Master-clock frames to subtract from platform stamps: the error of the
  /// platform input latency plus the output correction (see 7.6).
  double get _shiftFrames {
    final sr = _engine.sampleRate;
    final corr = _engine.latencyCorrection.inMicroseconds;
    final measured = _micLatency;
    final residual = measured == null ? 0 : measured.inMicroseconds - platformInputLatency.inMicroseconds;
    return (residual + corr) * sr / 1e6;
  }

  /// Master clock time of capture index [index].
  Timestamp timestampOf(int index) => _engine.clock.frameToTimestamp(index + _offset - _shiftFrames);

  /// Called after every poll of the worker with its duration and the samples it handled, for cost measurements.
  @visibleForTesting
  void Function(int micros, int samples)? get onPoll => _onPoll;
  @visibleForTesting
  set onPoll(void Function(int micros, int samples)? hook) {
    _onPoll = hook;
    _send(MicOp.timing, hook != null);
  }

  void Function(int micros, int samples)? _onPoll;

  /// Queued until the worker answers, so nothing overtakes anything.
  void _send(MicOp op, [Object? arg]) {
    final worker = _worker;
    if (worker == null) {
      _queued.add((op, arg));
    } else {
      worker.send((op, arg));
    }
  }

  void _onMessage(Object? message) {
    switch (message) {
      case final SendPort port:
        _worker = port;
        for (final m in _queued) {
          port.send(m);
        }
        _queued.clear();
        if (!_started.isCompleted) _started.complete();
      case (final MicEvent event, final Object? arg):
        _onEvent(event, arg);
      case [final Object? error, final Object? stack]:
        Zone.current.handleUncaughtError(RemoteError('$error', '$stack'), StackTrace.fromString('$stack'));
      case null:
        _workerGone();
    }
  }

  void _workerGone() {
    if (!_started.isCompleted) _started.complete();
    if (!_stopped.isCompleted) _stopped.complete();
  }

  void _onEvent(MicEvent event, Object? arg) {
    if (event == MicEvent.stopped) {
      _workerGone();
      return;
    }
    if (_closed) return;
    switch (event) {
      case MicEvent.notes:
        for (final (pitch, frame, on, velocity, certainty) in arg! as List<MicNote>) {
          _notes.add(
            NoteInput(
              pitch: pitch,
              at: _engine.clock.frameToTimestamp(frame),
              on: on,
              velocity: velocity,
              source: source,
              certainty: certainty,
            ),
          );
        }
      case MicEvent.status:
        final (level, db, offset) = arg! as (double, double, double);
        _offset = offset;
        _gain._seen = db;
        if (_ownRaw.isNotEmpty && (_gain.db - _ownAtDb).abs() > 0.25) _mirrorOwnLevels();
        if (_level.hasListener) _level.add(level);
      case MicEvent.block:
        final (data, first, frame) = arg! as (TransferableTypedData, int, double);
        if (_blocks.hasListener) _blocks.add(MicBlock(data.materialize().asFloat32List(), first, frame));
      case MicEvent.poll:
        final (micros, samples) = arg! as (int, int);
        _onPoll?.call(micros, samples);
      case MicEvent.stopped:
        break;
    }
  }

  void _check() {
    if (_closed) throw StateError('MicStream used after close');
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _closed = true;
    if (identical(_own.onChange, _ownSink)) _own.onChange = null;
    if (identical(_engine.clock.onCorrection, _correctionSink)) _engine.clock.onCorrection = null;
    _send(MicOp.stop);
    // The worker is the ring's reader: it must be done before the engine closes the mic.
    await _stopped.future;
    _onClose();
    _inbox.close();
    calloc.free(_info);
    await _notes.close();
    await _level.close();
    await _blocks.close();
  }
}

/// The worker's [InputGain] as the main isolate sees it.
class _GainMirror extends InputGain {
  _GainMirror(this._mic) : super(sampleRate: _mic._engine.sampleRate);

  final MicStream _mic;
  double _seen = 0;
  bool _hold = false;

  @override
  bool get hold => _hold;
  @override
  set hold(bool on) {
    _hold = on;
    _mic._send(MicOp.gainHold, on);
  }

  @override
  set manualDb(double? db) {
    super.manualDb = db;
    if (manualDb case final m?) _seen = m;
    _mic._send(MicOp.gainManual, manualDb);
    if (_mic._ownRaw.isNotEmpty) _mic._mirrorOwnLevels();
  }

  @override
  double get db => manualDb ?? _seen;
  @override
  double get linear => math.pow(10, db / 20).toDouble();
}
