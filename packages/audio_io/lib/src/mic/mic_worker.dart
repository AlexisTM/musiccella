import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:score_model/score_model.dart';

import '../dsp/multi_pitch.dart';
import '../native/bindings.dart';
import '../own_sound.dart';
import 'input_gain.dart';
import 'mono_tracker.dart';
import 'note_detector.dart';

/// What the mic stream tells its worker, each with one argument.
enum MicOp {
  expected,
  instrument,
  micLatency,
  correction,
  ownLevels,
  ownChange,
  gainManual,
  gainHold,
  subtract,
  blocks,
  timing,
  stop,
}

/// What the worker tells the mic stream, each with one argument.
enum MicEvent { notes, status, block, poll, stopped }

/// A detection on its way to the main isolate: pitch, master frame, on, velocity, certainty.
typedef MicNote = (int?, double, bool, int, InputCertainty);

class MicBoot {
  const MicBoot(this.port, this.engine, this.sampleRate, this.correctionUs, this.own);
  final SendPort port;

  /// Address of the native engine.
  final int engine;
  final int sampleRate;
  final int correctionUs;

  /// [OwnSoundModel.snapshot] of what the app has scheduled so far.
  final Object own;
}

class MicInstrument {
  const MicInstrument(
    this.range, {
    required this.polyphonic,
    required this.stretch,
    required this.tuning,
    required this.analysis,
    required this.keepModel,
    this.model,
    this.backend,
    this.budget,
  });
  final PitchRange range;
  final bool polyphonic;
  final double stretch;
  final NoteDetectorTuning tuning;
  final SalienceSettings analysis;

  /// The worker goes on with the model it was last sent instead of [model].
  final bool keepModel;
  final MultiPitchModel? model;

  /// The model's settings now: the worker's copy does not follow the original.
  final MultiPitchBackend? backend;
  final Duration? budget;
}

/// Entry point of the isolate that reads the microphone and detects notes,
/// so the UI isolate only receives what was found.
void micWorkerMain(MicBoot boot) {
  final inbox = ReceivePort();
  final worker = _MicWorker(boot);
  inbox.listen((message) {
    final (op, arg) = message as (MicOp, Object?);
    if (op != MicOp.stop) {
      worker.handle(op, arg);
      return;
    }
    try {
      worker.stop();
    } finally {
      inbox.close();
      boot.port.send((MicEvent.stopped, null));
    }
  });
  boot.port.send(inbox.sendPort);
}

class _MicWorker {
  _MicWorker(MicBoot boot)
    : _out = boot.port,
      _native = Pointer.fromAddress(boot.engine),
      _sampleRate = boot.sampleRate,
      _correctionUs = boot.correctionUs,
      _gain = InputGain(sampleRate: boot.sampleRate) {
    _own.apply(boot.own);
    _detector = NoteDetector(sampleRate: _sampleRate, range: _range, own: _own, toTimeline: _masterFrame);
    _timer = Timer.periodic(const Duration(milliseconds: 10), (_) => _poll());
  }

  static const _chunk = 1 << 16;

  final SendPort _out;
  final Pointer<AiEngine> _native;
  final int _sampleRate;
  final InputGain _gain;
  final _own = OwnSoundModel();
  final _buf = calloc<Float>(_chunk);
  final _refBuf = calloc<Float>(_chunk);
  final _firstIndex = calloc<Int64>();
  final _firstFrame = calloc<Double>();
  final _info = calloc<AiMicInfo>();
  final _pollWatch = Stopwatch();
  late final Timer _timer;

  PitchRange _range = const PitchRange(21, 108);
  bool _polyphonic = true;
  NoteDetector? _detector;
  MonophonicNoteTracker? _mono;
  MultiPitchModel? _model;
  Set<int> _expected = const {};
  int? _micLatencyUs;
  int _correctionUs;
  double _offset = 0;
  int _detectorBase = 0;
  bool _haveBase = false;
  bool _refSeen = false;
  bool _subtract = true;
  bool _blocks = false;
  bool _timing = false;

  /// Own-sound levels as captured, before the input gain.
  Map<int, double> _ownRaw = const {};
  double _ownAtDb = 0;
  double _levelAcc = 0;
  int _levelCount = 0;

  void handle(MicOp op, Object? arg) {
    switch (op) {
      case MicOp.expected:
        _expected = Set.unmodifiable(arg! as Set<int>);
        _detector?.setExpected(_expected);
      case MicOp.instrument:
        _setInstrument(arg! as MicInstrument);
      case MicOp.micLatency:
        _micLatencyUs = arg as int?;
      case MicOp.correction:
        _correctionUs = arg! as int;
      case MicOp.ownLevels:
        _ownRaw = Map.unmodifiable(arg! as Map<int, double>);
        _applyOwnGain();
      case MicOp.ownChange:
        _own.apply(arg!);
      case MicOp.gainManual:
        _gain.manualDb = arg as double?;
        if (_ownRaw.isNotEmpty) _applyOwnGain();
      case MicOp.gainHold:
        _gain.hold = arg! as bool;
      case MicOp.subtract:
        _subtract = arg! as bool;
      case MicOp.blocks:
        _blocks = arg! as bool;
      case MicOp.timing:
        _timing = arg! as bool;
      case MicOp.stop:
        break;
    }
  }

  void _setInstrument(MicInstrument i) {
    _range = i.range;
    _polyphonic = i.polyphonic;
    _detector?.dispose();
    _mono?.dispose();
    _detector = null;
    _mono = null;
    _haveBase = false;
    _refSeen = false;
    if (!i.keepModel) _model = i.model;
    if (!i.polyphonic) {
      _mono = MonophonicNoteTracker(sampleRate: _sampleRate, range: i.range, stretchCentsPerOctave: i.stretch);
      return;
    }
    final model = _model;
    if (model != null) {
      model
        ..backend = i.backend ?? model.backend
        ..budget = i.budget ?? model.budget;
    }
    _detector = NoteDetector(
      sampleRate: _sampleRate,
      range: i.range,
      stretchCentsPerOctave: i.stretch,
      own: _own,
      toTimeline: _masterFrame,
      tuning: i.tuning,
      analysis: i.analysis,
      mpeModel: model,
    )..setExpected(_expected);
  }

  void _applyOwnGain() {
    _ownAtDb = _gain.db;
    final g = _gain.linear;
    _own.levelByBand = Map.unmodifiable({for (final e in _ownRaw.entries) e.key: e.value * g});
  }

  /// Master-clock frames to subtract from platform stamps: the error of the
  /// platform input latency plus the output correction (see 7.6).
  double get _shiftFrames {
    final measured = _micLatencyUs;
    var residual = 0;
    if (measured != null) {
      aiEngineMicInfo(_native, _info);
      residual = measured - _info.ref.inputLatencyNs ~/ 1000;
    }
    return (residual + _correctionUs) * _sampleRate / 1e6;
  }

  /// Master frame of a detector sample index.
  int _masterFrame(int sample) => (sample + _detectorBase + _offset - _shiftFrames).round();

  void _poll() {
    if (!_timing) {
      _pollOnce();
      return;
    }
    _pollWatch
      ..reset()
      ..start();
    final n = _pollOnce();
    _out.send((MicEvent.poll, (_pollWatch.elapsedMicroseconds, n)));
  }

  int _pollOnce() {
    var total = 0;
    for (var guard = 0; guard < 8; guard++) {
      final n = aiEngineMicRead(_native, _buf, _chunk, _firstIndex, _firstFrame);
      if (n <= 0) break;
      total += n;
      // A view of the native buffer: everything below copies what it keeps before the next read.
      final samples = _buf.asTypedList(n);
      _gain.process(samples);
      if (_ownRaw.isNotEmpty && (_gain.db - _ownAtDb).abs() > 0.25) _applyOwnGain();
      final first = _firstIndex.value;
      _offset = _firstFrame.value - first;
      if (!_haveBase) {
        _detectorBase = first;
        _haveBase = true;
      }
      if (_blocks) {
        _out.send((MicEvent.block, (TransferableTypedData.fromList([samples]), first, _firstFrame.value)));
      }
      _meter(samples);
      final found = _polyphonic
          ? _detector?.process(samples, reference: _reference(first, n))
          : _mono?.process(samples);
      if (found != null && found.isNotEmpty) {
        _out.send((
          MicEvent.notes,
          <MicNote>[
            for (final d in found)
              (d.pitch, d.sample + _detectorBase + _offset - _shiftFrames, d.on, d.velocity, d.certainty),
          ],
        ));
      }
      if (n < _chunk) break;
    }
    return total;
  }

  /// What the app played over capture indices [first, first + n), on the
  /// master timeline the mic samples are mapped to; null until it has played.
  Float32List? _reference(int first, int n) {
    final from = (first + _offset - _shiftFrames).round();
    if (!_subtract) return null;
    final valid = aiEngineOutputRead(_native, from, _refBuf, n);
    if (valid == 0 && !_refSeen) return null;
    _refSeen = true;
    return _refBuf.asTypedList(n);
  }

  void _meter(Float32List samples) {
    for (final s in samples) {
      _levelAcc += s * s;
    }
    _levelCount += samples.length;
    if (_levelCount < _sampleRate ~/ 20) return;
    final db = 10 * math.log(_levelAcc / _levelCount + 1e-12) / math.ln10;
    _levelAcc = 0;
    _levelCount = 0;
    _out.send((MicEvent.status, (((db + 60) / 60).clamp(0.0, 1.0).toDouble(), _gain.db, _offset)));
  }

  void stop() {
    _timer.cancel();
    _detector?.dispose();
    _mono?.dispose();
    calloc.free(_buf);
    calloc.free(_refBuf);
    calloc.free(_firstIndex);
    calloc.free(_firstFrame);
    calloc.free(_info);
  }
}
