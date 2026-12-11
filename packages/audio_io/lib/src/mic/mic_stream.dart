import 'dart:async';
import 'dart:ffi';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:score_model/score_model.dart';

import '../engine.dart';
import '../native/bindings.dart';
import 'mono_tracker.dart';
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
class MicStream {
  MicStream.internal(this._engine, this._native, this._onClose) {
    _buf = calloc<Float>(_chunk);
    _refBuf = calloc<Float>(_chunk);
    _firstIndex = calloc<Int64>();
    _firstFrame = calloc<Double>();
    _info = calloc<AiMicInfo>();
    _detector = NoteDetector(
      sampleRate: _engine.sampleRate,
      range: _range,
      own: _engine.synth.own,
      toTimeline: _masterFrame,
    );
    _timer = Timer.periodic(const Duration(milliseconds: 10), (_) => _poll());
  }

  static const SourceId source = 'mic';
  static const _chunk = 1 << 16;

  final AudioEngine _engine;
  final Pointer<AiEngine> _native;
  final void Function() _onClose;
  late final Pointer<Float> _buf;
  late final Pointer<Float> _refBuf;
  bool _refSeen = false;

  /// Takes what the app plays out of the mic signal before detection.
  bool subtractOwnSound = true;
  late final Pointer<Int64> _firstIndex;
  late final Pointer<Double> _firstFrame;
  late final Pointer<AiMicInfo> _info;
  late final Timer _timer;

  final _notes = StreamController<NoteInput>.broadcast();
  final _level = StreamController<double>.broadcast();
  final _blocks = StreamController<MicBlock>.broadcast();

  PitchRange _range = const PitchRange(21, 108);
  MicResponse _response = MicResponse.fast;
  bool _polyphonic = true;
  double _stretch = 0;
  NoteDetector? _detector;
  MonophonicNoteTracker? _mono;
  Set<int> _expected = const {};
  Duration? _micLatency;
  double _offset = 0;
  int _detectorBase = 0;
  bool _haveBase = false;
  double _levelAcc = 0;
  int _levelCount = 0;
  bool _closed = false;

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

  void setExpected(Set<int> pitches) {
    _expected = Set.unmodifiable(pitches);
    _detector?.setExpected(_expected);
  }

  void setInstrument(PitchRange range, {required bool polyphonic, double stretchCentsPerOctave = 0}) {
    _check();
    _range = range;
    _polyphonic = polyphonic;
    _stretch = stretchCentsPerOctave;
    _detector?.dispose();
    _mono?.dispose();
    _detector = null;
    _mono = null;
    _haveBase = false;
    _refSeen = false;
    if (polyphonic) {
      _detector = NoteDetector(
        sampleRate: _engine.sampleRate,
        range: range,
        stretchCentsPerOctave: stretchCentsPerOctave,
        own: _engine.synth.own,
        toTimeline: _masterFrame,
        tuning: _response.tuning,
        analysis: _response.analysis,
      )..setExpected(_expected);
    } else {
      _mono = MonophonicNoteTracker(sampleRate: _engine.sampleRate, range: range, stretchCentsPerOctave: _stretch);
    }
  }

  MicResponse get response => _response;

  /// How soon the polyphonic detector answers a strike; see [MicResponse].
  void setResponse(MicResponse response) {
    _check();
    if (response == _response) return;
    _response = response;
    if (_polyphonic) setInstrument(_range, polyphonic: true, stretchCentsPerOctave: _stretch);
  }

  /// Raw mic input latency from [LoopbackCalibrator] for this device.
  void setMicLatency(Duration d) => _micLatency = d;

  Duration? get micLatency => _micLatency;

  /// Own sound level at the mic per pitch band, from [LoopbackCalibrator].
  void setOwnLevels(Map<int, double> levelByBand) => _engine.synth.own.levelByBand = Map.unmodifiable(levelByBand);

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

  /// Master frame of a detector sample index.
  int _masterFrame(int sample) => (sample + _detectorBase + _offset - _shiftFrames).round();

  /// Master clock time of capture index [index].
  Timestamp timestampOf(int index) => _engine.clock.frameToTimestamp(index + _offset - _shiftFrames);

  void _poll() {
    if (_closed) return;
    for (var guard = 0; guard < 8; guard++) {
      final n = aiEngineMicRead(_native, _buf, _chunk, _firstIndex, _firstFrame);
      if (n <= 0) break;
      final samples = Float32List.fromList(_buf.asTypedList(n));
      final first = _firstIndex.value;
      _offset = _firstFrame.value - first;
      if (!_haveBase) {
        _detectorBase = first;
        _haveBase = true;
      }
      if (_blocks.hasListener) _blocks.add(MicBlock(samples, first, _firstFrame.value));
      _meter(samples);
      final found = _polyphonic
          ? _detector!.process(samples, reference: _reference(first, n))
          : _mono!.process(samples);
      for (final d in found) {
        _notes.add(
          NoteInput(
            pitch: d.pitch,
            at: timestampOf(d.sample + _detectorBase),
            on: d.on,
            velocity: d.velocity,
            source: source,
            certainty: d.certainty,
          ),
        );
      }
      if (n < _chunk) break;
    }
  }

  /// What the app played over capture indices [first, first + n), on the
  /// master timeline the mic samples are mapped to; null until it has played.
  Float32List? _reference(int first, int n) {
    final from = (first + _offset - _shiftFrames).round();
    if (!subtractOwnSound) return null;
    final valid = aiEngineOutputRead(_native, from, _refBuf, n);
    if (valid == 0 && !_refSeen) return null;
    _refSeen = true;
    return Float32List.fromList(_refBuf.asTypedList(n));
  }

  void _meter(Float32List samples) {
    for (final s in samples) {
      _levelAcc += s * s;
    }
    _levelCount += samples.length;
    if (_levelCount < _engine.sampleRate ~/ 20) return;
    final db = 10 * math.log(_levelAcc / _levelCount + 1e-12) / math.ln10;
    _levelAcc = 0;
    _levelCount = 0;
    if (_level.hasListener) _level.add(((db + 60) / 60).clamp(0.0, 1.0));
  }

  void _check() {
    if (_closed) throw StateError('MicStream used after close');
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _timer.cancel();
    _onClose();
    _detector?.dispose();
    _mono?.dispose();
    calloc.free(_buf);
    calloc.free(_refBuf);
    calloc.free(_firstIndex);
    calloc.free(_firstFrame);
    calloc.free(_info);
    await _notes.close();
    await _level.close();
    await _blocks.close();
  }
}
