import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:score_model/score_model.dart';

import '../native/bindings.dart';
import 'native_buffer.dart';

final _finalizer = NativeFinalizer(Native.addressOf<NativeFunction<Void Function(Pointer<Void>)>>(aiSalDestroy));

/// Comb evidence at one onset: the rise of every pitch's harmonic comb between
/// two frames, plus per-pitch medians of its partials that the rival tests read.
class RiseAnalysis {
  RiseAnalysis(this.lowPitch, this.rise, this.even, this.odd, this.third, this.other, this.support);

  /// First pitch of the arrays.
  final int lowPitch;

  /// Comb score of the positive spectral difference after minus before.
  final Float32List rise;

  /// Median rise of even partials (2, 4, ...) and of odd partials (1, 3, ...).
  final Float32List even, odd;

  /// Median rise of partials 3, 6, 9, ... and of the others.
  final Float32List third, other;

  /// Median partial over the weighted mean partial: near zero when a comb
  /// score comes from a few coinciding partials rather than a harmonic series.
  final Float32List support;

  int get pitchCount => rise.length;
  bool covers(int pitch) => pitch >= lowPitch && pitch < lowPitch + rise.length;
  double riseOf(int pitch) => covers(pitch) ? rise[pitch - lowPitch] : 0;
  double evenOf(int pitch) => covers(pitch) ? even[pitch - lowPitch] : -1;
  double oddOf(int pitch) => covers(pitch) ? odd[pitch - lowPitch] : -1;
  double thirdOf(int pitch) => covers(pitch) ? third[pitch - lowPitch] : -1;
  double otherOf(int pitch) => covers(pitch) ? other[pitch - lowPitch] : -1;
  double supportOf(int pitch) => covers(pitch) ? support[pitch - lowPitch] : 0;

  double get maxRise {
    var m = 0.0;
    for (final v in rise) {
      if (v > m) m = v;
    }
    return m;
  }
}

/// Multi-resolution spectrum per hop and a harmonic comb score for every pitch
/// (7.3). Native; works on raw sample blocks so tests need no device.
///
/// Analysed pitches run from [lowPitch] (the instrument's lowest minus
/// [rivalReach], so sub-harmonic rivals are scored too) up to the range's top.
class SalienceDetector implements Finalizable {
  SalienceDetector({
    this.sampleRate = 48000,
    PitchRange range = const PitchRange(21, 108),
    this.stretchCentsPerOctave = 0,
    this.inharmonicity = 1,
    this.hop = 512,
    double minHz = 40,
    double maxHz = 5000,
    this.resolutions = 3,
    int harmonics = 20,
    double cycles = 66.7,
    double tail = 0.5,
    double tailMs = 0,
    bool optimalWindow = false,
    int rivalReach = 19,
  }) : range = range,
       lowPitch = (range.low - rivalReach).clamp(0, 127),
       pitchCount = range.high - (range.low - rivalReach).clamp(0, 127) + 1 {
    _handle = aiSalCreate(
      sampleRate,
      hop,
      lowPitch,
      range.high,
      stretchCentsPerOctave,
      inharmonicity,
      minHz,
      maxHz,
      resolutions,
      harmonics,
      cycles,
      tail,
      tailMs,
      optimalWindow ? 1 : 0,
    );
    if (_handle == nullptr) throw StateError('salience detector allocation failed');
    _finalizer.attach(this, _handle, detach: this);
  }

  final int sampleRate;
  final PitchRange range;
  final double stretchCentsPerOctave;

  /// Scale on the built-in piano inharmonicity model; 0 for harmonic sources.
  final double inharmonicity;

  /// Samples between frames.
  final int hop;

  /// FFT sizes analysed, each double the last; the longest is [window].
  final int resolutions;
  final int lowPitch;
  final int pitchCount;

  late final Pointer<Void> _handle;
  final _in = NativeFloats();
  final _ref = NativeFloats();
  final _out = List.generate(6, (_) => NativeFloats());
  final Pointer<Int32> _exclude = calloc<Int32>(128);
  final Pointer<Float> _pair = calloc<Float>(2);
  final Pointer<Int32> _pitches = calloc<Int32>(16);
  final Pointer<Float> _saliences = calloc<Float>(16);
  final Pointer<Float> _tonality = calloc<Float>();
  bool _disposed = false;

  /// Number of frames kept for [scores] and [rise].
  static const history = 64;

  /// Feeds samples; returns how many new frames were completed. With
  /// [reference], what the app played over the same samples, the app's learned
  /// share of every frame is removed first (see [ownRise]).
  int push(Float32List samples, {Float32List? reference}) {
    _check();
    if (samples.isEmpty) return 0;
    if (reference == null) return aiSalPush(_handle, _in.copyIn(samples), samples.length);
    if (reference.length != samples.length) {
      throw ArgumentError('reference length ${reference.length} != ${samples.length}');
    }
    return aiSalPushRef(_handle, _in.copyIn(samples), _ref.copyIn(reference), samples.length);
  }

  /// Comb rise of the own-sound share removed between two frames, or null
  /// when no reference was ever pushed.
  Float32List? ownRise({required int after, required int before}) {
    _check();
    final p = _out[0].ensure(pitchCount);
    if (aiSalOwnRise(_handle, after, before, p) == 0) return null;
    return Float32List.fromList(p.asTypedList(pitchCount));
  }

  int get frameCount {
    _check();
    return aiSalFrames(_handle);
  }

  /// Longest analysis window in samples.
  int get window {
    _check();
    return aiSalWindow(_handle);
  }

  /// Window of resolution [r] (0 is the shortest) in samples.
  int windowOf(int r) {
    _check();
    return aiSalResWindow(_handle, r);
  }

  /// Samples from the peak of window [r] to its newest sample: half of a
  /// Hann window, the fall of an asymmetric one.
  int delayOf(int r) {
    _check();
    return aiSalResDelay(_handle, r);
  }

  /// Sample index just past the last sample of [frame]; windows end there.
  int frameEnd(int frame) => (frame + 1) * hop;

  /// First frame whose window ends at or after [sample].
  int frameEndingAfter(int sample) => (sample / hop).ceil() - 1;

  bool hasFrame(int frame) => frame >= 0 && frame < frameCount && frame >= frameCount - history;

  /// Comb score of every analysed pitch at [frame].
  Float32List scores(int frame) {
    _check();
    final p = _out[0].ensure(pitchCount);
    if (aiSalScores(_handle, frame, p) == 0) throw RangeError('frame $frame is not in the history');
    return Float32List.fromList(p.asTypedList(pitchCount));
  }

  /// How [rise] compares frames: [complex] carries the before frame forward
  /// in phase so a note still sounding cancels; [reassign] reads each partial
  /// only from bins whose own frequency is that partial's. Complex history
  /// starts here, so set it before pushing.
  void setRiseMode({bool complex = false, bool reassign = false}) {
    _check();
    aiSalSetMode(_handle, (complex ? 1 : 0) | (reassign ? 2 : 0));
  }

  /// Comb rise from [before] to [after] with the partial medians. With
  /// [since], the sample index of the onset, the after spectra hold only the
  /// samples from it on (the sound before carried on and taken out when the
  /// rise is complex), while they are still buffered.
  RiseAnalysis rise({required int after, required int before, int? since}) {
    _check();
    final ptrs = [for (final b in _out) b.ensure(pitchCount)];
    final ok = since == null
        ? aiSalRise(_handle, after, before, ptrs[0], ptrs[1], ptrs[2], ptrs[3], ptrs[4], ptrs[5])
        : aiSalRiseSince(_handle, after, before, since, ptrs[0], ptrs[1], ptrs[2], ptrs[3], ptrs[4], ptrs[5]);
    if (ok == 0) {
      throw RangeError('frames $before..$after are not in the history');
    }
    Float32List copy(int i) => Float32List.fromList(ptrs[i].asTypedList(pitchCount));
    return RiseAnalysis(lowPitch, copy(0), copy(1), copy(2), copy(3), copy(4), copy(5));
  }

  /// Rival test medians on the spectra of the last [rise] call: partials of
  /// [rival] that are multiples of [divisor] (shared with the pitch the rival
  /// explains) against the others, leaving out partials that pitches in
  /// [exclude] account for.
  ({double shared, double between}) rival(int rival, int divisor, Iterable<int> exclude) {
    _check();
    var n = 0;
    for (final e in exclude) {
      if (n == 128) break;
      _exclude[n++] = e;
    }
    aiSalRival(_handle, rival, divisor, _exclude, n, _pair, _pair + 1);
    return (shared: _pair[0], between: _pair[1]);
  }

  /// Iterative multi-pitch estimate on the spectra of the last [rise] call:
  /// the strongest comb, its partials cancelled with smoothed amplitudes, and
  /// again, up to [maxVoices]. Tonality is near 1 for partials, near 0 for noise.
  ({List<(int pitch, double salience)> pitches, double tonality}) estimate({int? low, int? high, int maxVoices = 6}) {
    _check();
    final n = aiSalEstimate(
      _handle,
      low ?? range.low,
      high ?? range.high,
      maxVoices.clamp(1, 16),
      _pitches,
      _saliences,
      _tonality,
    );
    return (pitches: [for (var i = 0; i < n; i++) (_pitches[i], _saliences[i].toDouble())], tonality: _tonality.value);
  }

  /// Comb scores an idealised tone of [pitch] would produce, for predicting
  /// how one sounding note spreads over the other pitches.
  Float32List template(int pitch) {
    _check();
    final p = _out[0].ensure(pitchCount);
    aiSalTemplate(_handle, pitch, p);
    return Float32List.fromList(p.asTypedList(pitchCount));
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _finalizer.detach(this);
    aiSalDestroy(_handle);
    calloc.free(_exclude);
    calloc.free(_pair);
    calloc.free(_pitches);
    calloc.free(_saliences);
    calloc.free(_tonality);
    _in.free();
    _ref.free();
    for (final b in _out) {
      b.free();
    }
  }

  void _check() {
    if (_disposed) throw StateError('SalienceDetector used after dispose');
  }
}
