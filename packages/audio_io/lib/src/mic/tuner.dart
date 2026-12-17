import 'dart:math' as math;
import 'dart:typed_data';

import 'package:score_model/score_model.dart';

import '../dsp/partials.dart';
import '../dsp/pitch_tracker.dart';
import 'note_detector.dart';

/// A steady pitch heard by the [Tuner]: the nearest note and how far off it is.
class TunerReading {
  const TunerReading({
    required this.hz,
    required this.confidence,
    required this.pitch,
    required this.cents,
    this.targetHz,
    this.fit,
  });

  /// The first partial, what is heard as the pitch.
  final double hz;

  /// 0..1, from the pitch tracker.
  final double confidence;

  /// Nearest sounding MIDI pitch.
  final int pitch;

  /// Signed offset from the target of [pitch], -50..50.
  final double cents;

  /// Where the first partial of [pitch] should be.
  final double? targetHz;

  /// The partials and stiffness measured, once the note has held long enough.
  final PartialFit? fit;

  /// Inharmonicity of the string, when measured.
  double? get b => fit?.b;

  @override
  String toString() =>
      'TunerReading($pitch ${cents >= 0 ? '+' : ''}${cents.toStringAsFixed(1)} cents, ${hz.toStringAsFixed(2)} Hz)';
}

/// Instrument tuner on raw mic blocks. The plain pitch tracker runs on a
/// sliding frame every [hop], gated on level and confidence, and finds the
/// note. Every [liveSeconds] the partials of the last fraction of a second
/// are fitted with the string's stiffness held, which follows a tuning pin
/// as it turns. Every [analysisSeconds] a longer fit over everything held
/// since the attack measures the stiffness itself, for [TunerReading.fit].
///
/// A note still ringing under a new strike makes one periodic mixture the
/// tracker misreads, so with [followStrikes] the polyphonic [NoteDetector]
/// names each strike and the fits aim at the newest one for as long as they
/// find it there.
class Tuner {
  Tuner({
    this.sampleRate = 48000,
    this.range = const PitchRange(21, 108),
    this.stretchCentsPerOctave = 0,
    this.referenceHz = 440,
    this.hop = 1024,
    this.minConfidence = 0.85,
    this.smoothHops = 5,
    this.minHops = 3,
    this.releaseHops = 4,
    this.target,
    this.priorB,
    this.analysisSeconds = 0.25,
    this.attackSeconds = 0.08,
    this.maxWindowSeconds = 1.5,
    this.restartCents = 6,
    this.liveSeconds = 0.04,
    this.smoothSeconds = 0.08,
    this.followStrikes = true,
    this.releaseDropDb = 15,
    this.holdDb = 3,
    PitchAlgorithm algorithm = PitchAlgorithm.yin,
  }) {
    _minHz = 0.9 * _equalHz(range.low);
    _maxHz = math.min(1.1 * _equalHz(range.high), sampleRate / 4.0);
    _tracker = PitchTracker(sampleRate: sampleRate, minHz: _minHz, maxHz: _maxHz, algorithm: algorithm);
    _frame = Float32List(_tracker.frameLength);
    _seg = Float64List(_tracker.frameLength);
    _hopBuf = Float32List(hop);
    var cap = 1;
    while (cap < maxWindowSeconds * sampleRate + 2 * hop) {
      cap <<= 1;
    }
    _ring = Float32List(cap);
    _analyzer = PartialAnalyzer(sampleRate: sampleRate);
    _liveAnalyzer = PartialAnalyzer(sampleRate: sampleRate, maxPartials: 12);
    _strikes = followStrikes ? _newStrikes() : null;
  }

  NoteDetector _newStrikes() =>
      NoteDetector(sampleRate: sampleRate, range: range, stretchCentsPerOctave: stretchCentsPerOctave);

  final int sampleRate;

  /// Sounding range of the instrument; bounds the tracker's search.
  final PitchRange range;
  final double stretchCentsPerOctave;

  /// Frequency of A4.
  final double referenceHz;
  final int hop;
  final double minConfidence;

  /// Hops in the median window.
  final int smoothHops;

  /// Pitched hops needed before a reading shows.
  final int minHops;

  /// Unpitched hops before the reading clears.
  final int releaseHops;

  /// Target first partial of each pitch; equal temperament with the stretch
  /// when null.
  final double Function(int pitch)? target;

  /// Expected inharmonicity of each pitch, to aim the partial search.
  final double Function(int pitch)? priorB;

  /// How often the held note's partials are fitted.
  final double analysisSeconds;

  /// Start of a note left out of the fit: hammer noise and the pitch glide of a hard strike.
  final double attackSeconds;

  /// Longest stretch of a note fitted at once.
  final double maxWindowSeconds;

  /// The live pitch moving this far from the long fit (a tuning pin turning)
  /// restarts the long fit, so it measures the string as it is now.
  final double restartCents;

  /// How often the displayed pitch updates.
  final double liveSeconds;

  /// Time constant smoothing the displayed pitch.
  final double smoothSeconds;

  /// Struck instruments: the newest strike names the note. Off for soft
  /// attacks and slurs, which give the detector no strike to see.
  final bool followStrikes;

  /// The struck note's low partials falling this far within [_releaseWindow]
  /// is its key let go: a damper is much faster than a string's own decay.
  /// Needed when its partials are shared with a note still ringing (an octave).
  final double releaseDropDb;
  static const _releaseWindow = 0.15;

  /// Level over the noise floor that keeps a reading alive once it shows. A
  /// plucked string fades far below the level a new note needs to start.
  final double holdDb;

  late final double _minHz, _maxHz;
  late final PitchTracker _tracker;
  late final Float32List _frame;
  late final Float64List _seg;
  int _segLen = 0;
  final Map<int, Float64List> _hann = {};
  late final Float32List _hopBuf;
  int _hopFill = 0;
  double _floorDb = -90;

  /// The room's own level, for holding a note: learnt between notes, not from a note fading into it.
  double _roomDb = -60;
  final List<double> _recentDb = [];
  final List<double> _midis = [];
  final List<double> _confidences = [];
  int _missed = 0;
  TunerReading? _reading;
  late final Float32List _ring;
  int _written = 0;
  late final PartialAnalyzer _analyzer;

  /// With the stiffness known, a dozen partials pin the pitch, and fewer
  /// partials let the audio be decimated further.
  late final PartialAnalyzer _liveAnalyzer;
  Float64List _window = Float64List(0);
  Float64List _liveWindow = Float64List(0);
  double _prevDb = -120;
  int? _heldPitch;
  int _noteStart = 0;
  int _lastFit = -1 << 40;
  PartialFit? _fit;

  /// Start of the long fit's window: the attack, or the last pin move.
  int _fitStart = 0;

  /// Stiffness last measured on this note, kept across pin moves.
  double? _b;
  int _lastLive = -1 << 40;
  double? _liveLog;
  NoteDetector? _strikes;

  /// The last strike's pitch, while the fits still find it.
  int? _struck;
  int _struckMisses = 0;

  /// Struck with nothing ringing: no mixture to misread, so a confident tracker outranks the strike.
  bool _struckAlone = false;

  /// Where the tracker heard the note it handed to the fits; null after a strike.
  double? _struckHz;

  /// The tracker has read the struck note too.
  bool _struckAgreed = false;

  /// The tracker's note on the last hop.
  int? _tracked;

  /// Notes struck since the last quiet: they may still ring.
  final Set<int> _rung = {};

  /// The last hop was loud enough to start a note.
  bool _nameable = false;

  final List<(int, Map<int, double>)> _struckLevels = [];

  double get _octaveScale => (1200 + stretchCentsPerOctave) / 1200;

  double _equalHz(num pitch) => referenceHz * math.pow(2, (pitch - 69) / 12 * _octaveScale);

  /// Target first partial of [pitch].
  double targetHz(int pitch) => target?.call(pitch) ?? _equalHz(pitch);

  /// Latest smoothed reading, null when nothing steady is heard.
  TunerReading? get reading => _reading;

  /// Feeds captured samples and returns the reading after them.
  TunerReading? process(Float32List samples) {
    for (final n in _strikes?.process(samples) ?? const <DetectedNote>[]) {
      final p = n.pitch;
      if (p != null && n.on) _rung.add(p);
      if (n.on && p != null && range.contains(p) && p != _heldPitch && _nameable) {
        _struckAlone = _reading == null;
        _struck = _heldPitch = p;
        _struckHz = null;
        _struckAgreed = false;
        _struckMisses = 0;
        _struckLevels.clear();
        _midis.clear();
        _confidences.clear();
        _onset(n.sample);
      }
    }
    final mask = _ring.length - 1;
    var i = 0;
    while (i < samples.length) {
      final n = math.min(hop - _hopFill, samples.length - i);
      // Fill the ring per hop so a large block can't overwrite a window not yet fitted.
      for (var k = i; k < i + n; k++) {
        _ring[(_written + k) & mask] = samples[k];
      }
      _hopBuf.setRange(_hopFill, _hopFill + n, samples, i);
      _hopFill += n;
      i += n;
      if (_hopFill == hop) {
        _hopFill = 0;
        _frame.setRange(0, _frame.length - hop, _frame, hop);
        _frame.setRange(_frame.length - hop, _frame.length, _hopBuf);
        _step(_written + i);
      }
    }
    _written += samples.length;
    return _reading;
  }

  /// One hop ending at sample [end].
  void _step(int end) {
    var energy = 0.0;
    for (var k = _frame.length - hop; k < _frame.length; k++) {
      energy += _frame[k] * _frame[k];
    }
    final db = 10 * math.log(energy / hop + 1e-12) / math.ln10;
    if (db > _prevDb + 6) _onset(end - hop);
    _prevDb = db;
    _floorDb = db < _floorDb ? db : _floorDb + 0.02;
    _roomDb = db < _roomDb ? db : _roomDb + (_reading == null ? 0.1 : 0);
    _recentDb.add(db);
    if (_recentDb.length > 6) _recentDb.removeAt(0);
    // A note already showing is followed down into the noise; confidence ends it.
    final open = math.max(-55.0, _floorDb + 9);
    // A string fades; a level that falls off a cliff has been stopped.
    final stopped = db < _recentDb.reduce(math.max) - 20;
    final loud = db > open || (_reading != null && !stopped && db > _roomDb + holdDb);
    var e = loud ? _tracker.estimate(_trackFrame()) : null;
    // A tone just outside the search band pins the tracker to the band edge.
    if (e != null && (e.confidence < minConfidence || e.hz < 1.02 * _minHz || e.hz > 0.98 * _maxHz)) e = null;
    _tracked = e == null ? null : _midiOf(e.hz).round();
    // A note is held down into the noise, but none is named there.
    _nameable = db > open;
    // Quiet: whatever was struck before has died away.
    if (!_nameable && _reading == null) _rung.clear();
    if (!_nameable) e = null;
    if (_struckAlone && e != null && _struck != null) {
      // Once the tracker has agreed, one hop on another note is a slip; a few in a row is another note.
      if (_tracked == _struck) {
        _struckAgreed = true;
        _midis.clear();
        _confidences.clear();
      } else {
        _midis.add(_midiOf(e.hz));
        _confidences.add(e.confidence);
        if (!_struckAgreed || _midis.length >= minHops) {
          _struck = _heldPitch = _struckHz = null;
          _midis.removeLast();
          _confidences.removeLast();
        }
      }
    }
    final struck = _struck;
    final double heard;
    if (struck != null && loud) {
      _missed = 0;
      heard = _struckHz ?? targetHz(struck);
    } else {
      if (e == null) {
        if (++_missed >= releaseHops) _clear();
        return;
      }
      _missed = 0;
      _midis.add(_midiOf(e.hz));
      _confidences.add(e.confidence);
      if (_midis.length > smoothHops) {
        _midis.removeAt(0);
        _confidences.removeAt(0);
      }
      if (_midis.length < minHops) return;
      final m = (List.of(_midis)..sort())[_midis.length ~/ 2];
      if (m.round() != _heldPitch) {
        _heldPitch = m.round();
        _onset(end - minHops * hop);
      }
      heard = referenceHz * math.pow(2, (m - 69) / 12 * _octaveScale).toDouble();
      // A lone note is held by the fits from here, as after a strike: the tracker
      // loses a real string long before it stops. Among other notes the fits can't tell whose partials they find.
      if (_rung.every((p) => p == _heldPitch)) {
        _struck = _heldPitch;
        _struckHz = heard;
        _struckAlone = _struckAgreed = true;
        _struckMisses = 0;
        _struckLevels.clear();
        _midis.clear();
      }
    }
    if (end - _lastFit >= analysisSeconds * sampleRate) {
      final f = _analyse(end, heard);
      if (f != null) {
        _fit = f;
        _b = f.b;
      }
    }
    if (end - _lastLive >= liveSeconds * sampleRate) {
      _lastLive = end;
      final rough = _liveLog == null ? (_fit?.fundamentalHz ?? heard) : math.pow(2, _liveLog!).toDouble();
      final live = _analyse(end, rough, live: true);
      if (struck != null && _lostStrike(end, struck, live)) {
        _struck = _heldPitch = _struckHz = null;
        _midis.clear();
        _confidences.clear();
        _fit = null;
        _liveLog = null;
        return;
      }
      if (live != null) {
        final l = math.log(live.fundamentalHz) / math.ln2;
        final a = 1 - math.exp(-liveSeconds / smoothSeconds);
        _liveLog = _liveLog == null ? l : _liveLog! + a * (l - _liveLog!);
        final f = _fit;
        if (f != null && (l - math.log(f.fundamentalHz) / math.ln2).abs() * 1200 > restartCents) {
          _fit = null;
          _fitStart = end;
          _lastFit = -1 << 40;
        }
      }
    }
    // Until the first live fit, the tracker's period (sharp on stiff strings) is refined on the fundamental alone.
    final hz = _liveLog != null
        ? math.pow(2, _liveLog!).toDouble()
        : (_fit?.fundamentalHz ?? _fundamental(heard) ?? heard);
    final pitch = _struck ?? _nearest(hz);
    final aim = targetHz(pitch);
    _reading = TunerReading(
      hz: hz,
      confidence: _confidences.isEmpty
          ? e?.confidence ?? 1
          : _confidences.reduce((a, b) => a + b) / _confidences.length,
      pitch: pitch,
      cents: (1200 * math.log(hz / aim) / math.ln2).clamp(-50.0, 50.0),
      targetHz: aim,
      fit: _fit,
    );
  }

  /// The struck note has stopped, or never was, once a few live fits in a
  /// row miss its low partials or land over a quarter tone away.
  bool _lostStrike(int end, int struck, PartialFit? live) {
    final aim = targetHz(struck);
    final settled = end - _noteStart - attackSeconds * sampleRate >= _liveWindowFor(aim);
    if (!settled) return false;
    // A fit always extrapolates a fundamental; stray upper partials are not the note.
    final found =
        live != null &&
        live.partials.where((p) => p.n <= 3).length >= 2 &&
        (math.log(live.fundamentalHz / aim) / math.ln2).abs() * 1200 <= 50;
    _struckMisses = found ? 0 : _struckMisses + 1;
    if (_struckMisses >= 3) return true;
    if (live == null || releaseDropDb == double.infinity) return false;
    final now = {
      for (final p in live.partials)
        if (p.n <= 6) p.n: p.power,
    };
    final from = end - _releaseWindow * sampleRate;
    _struckLevels
      ..removeWhere((l) => l.$1 < from)
      ..add((end, now));
    double db(double from, double to) => 10 * math.log((from + 1e-30) / (to + 1e-30)) / math.ln10;
    final total = now.values.fold(0.0, (a, b) => a + b);
    for (final (_, then) in _struckLevels) {
      if (db(then.values.fold(0.0, (a, b) => a + b), total) < releaseDropDb) continue;
      // A fit that only missed a strong partial has the others where they were.
      var before = 0.0, after = 0.0;
      for (final MapEntry(key: n, value: power) in now.entries) {
        final was = then[n];
        if (was == null) continue;
        before += was;
        after += power;
      }
      if (before == 0 || db(before, after) >= releaseDropDb / 2) return true;
    }
    return false;
  }

  double _midiOf(double hz) => 69 + 12 * (math.log(hz / referenceHz) / math.ln2) / _octaveScale;

  /// The whole frame finds any note in range; while one is held, four of its
  /// periods are enough to follow it and to notice a move to the octave below.
  Float32List _trackFrame() {
    final r = _reading;
    // A lone strike may be a harmonic of the real note; only the whole frame holds its period.
    if (r == null || (_struckAlone && _struck != null)) return _frame;
    var n = 1024;
    while (n < 4 * sampleRate / r.hz && n < _frame.length) {
      n <<= 1;
    }
    return n >= _frame.length ? _frame : Float32List.sublistView(_frame, _frame.length - n);
  }

  void _onset(int at) {
    _noteStart = at;
    _fitStart = at + (attackSeconds * sampleRate).round();
    _fit = null;
    _b = null;
    _lastFit = -1 << 40;
    _lastLive = -1 << 40;
    _liveLog = null;
  }

  /// The pitch whose target is closest to [hz].
  int _nearest(double hz) {
    final guess = (69 + 12 * math.log(hz / referenceHz) / math.ln2).round();
    var best = guess;
    var bestCents = double.infinity;
    for (var p = guess - 1; p <= guess + 1; p++) {
      final c = (math.log(hz / targetHz(p)) / math.ln2).abs();
      if (c < bestCents) {
        bestCents = c;
        best = p;
      }
    }
    return best;
  }

  /// Fits the partials of everything held since the attack, up to
  /// [maxWindowSeconds]; or, [live], the last fraction of a second with the
  /// stiffness held at what was measured.
  PartialFit? _analyse(int end, double heard, {bool live = false}) {
    final span = live ? _liveWindowFor(heard) : _windowFor(heard);
    final start = live ? _noteStart + (attackSeconds * sampleRate).round() : _fitStart;
    final from = math.max(start, end - span);
    final len = end - from;
    final least = live ? math.max(0.06, 6 / heard) : math.max(0.1, 10 / heard);
    if (len < least * sampleRate || len > _ring.length) return null;
    if (!live) _lastFit = end;
    if (live && _liveWindow.length < len) _liveWindow = Float64List(len);
    if (!live && _window.length < len) _window = Float64List(len);
    final buf = live ? _liveWindow : _window;
    final mask = _ring.length - 1;
    for (var k = 0; k < len; k++) {
      buf[k] = _ring[(from + k) & mask];
    }
    final window = Float64List.sublistView(buf, 0, len);
    final p = (69 + 12 * math.log(heard / referenceHz) / math.ln2).round();
    final prior = priorB?.call(p) ?? 4e-4;
    if (live) return _liveAnalyzer.analyze(window, heard, fixedB: math.max(_b ?? prior, 0));
    return _analyzer.analyze(window, heard, priorB: prior);
  }

  /// A quarter second or so: a dozen periods, short enough to follow a pin.
  int _liveWindowFor(double hz) => (math.min(0.4, math.max(0.12, 12 / hz)) * sampleRate).round();

  /// Samples worth fitting for a note at [hz]: at least half a second, and
  /// 64 periods for the bass so its close partials separate well.
  int _windowFor(double hz) => (math.min(maxWindowSeconds, math.max(0.5, 64 / hz)) * sampleRate).round();

  /// The fundamental's spectral peak near the tracker's [hz]. The period alone
  /// reads sharp on stiff strings, whose upper partials run sharp.
  double? _fundamental(double hz) {
    final n = _frame.length;
    var len = math.min(1024, n);
    while (len < n && len < 16 * sampleRate / hz) {
      len <<= 1;
    }
    final w = _hann.putIfAbsent(len, () => _hannWindow(len));
    for (var i = 0, j = n - len; i < len; i++, j++) {
      _seg[i] = _frame[j] * w[i];
    }
    _segLen = len;
    final bin = sampleRate / len;
    var f = hz;
    var top = _power(f);
    for (var k = 0; k < 8; k++) {
      final up = _power(f + bin), down = _power(f - bin);
      if (up > top && up >= down) {
        f += bin;
        top = up;
      } else if (down > top) {
        f -= bin;
        top = down;
      } else {
        break;
      }
    }
    var step = bin;
    for (var k = 0; k < 4; k++) {
      final a = math.log(_power(f - step) + 1e-30);
      final b = math.log(top + 1e-30);
      final c = math.log(_power(f + step) + 1e-30);
      final den = a - 2 * b + c;
      if (den >= 0) return null;
      f += (0.5 * (a - c) / den).clamp(-1.0, 1.0) * step;
      top = _power(f);
      step /= 2;
    }
    // Negated so a step below 0 Hz (a NaN log) fails too.
    if (!(f > 0 && (math.log(f / hz) / math.ln2).abs() * 1200 <= 30) || top < 0.01 * _power(2 * f)) return null;
    return f;
  }

  static Float64List _hannWindow(int n) =>
      Float64List.fromList([for (var i = 0; i < n; i++) 0.5 - 0.5 * math.cos(2 * math.pi * i / n)]);

  /// Spectral power of the windowed segment at [hz] (Goertzel).
  double _power(double hz) {
    final c = 2 * math.cos(2 * math.pi * hz / sampleRate);
    final x = _seg;
    var s1 = 0.0, s2 = 0.0;
    for (var i = 0; i < _segLen; i++) {
      final s0 = x[i] + c * s1 - s2;
      s2 = s1;
      s1 = s0;
    }
    return s1 * s1 + s2 * s2 - c * s1 * s2;
  }

  void _clear() {
    _midis.clear();
    _confidences.clear();
    _reading = null;
    _heldPitch = null;
    _struck = _struckHz = null;
    _fit = null;
    _b = null;
    _liveLog = null;
  }

  /// Forgets the current note and the sliding frame.
  void reset() {
    _clear();
    _frame.fillRange(0, _frame.length, 0);
    _hopFill = 0;
    _missed = 0;
    _floorDb = -90;
    _roomDb = -60;
    _recentDb.clear();
    _prevDb = -120;
    _strikes?.dispose();
    _strikes = followStrikes ? _newStrikes() : null;
    _rung.clear();
  }

  void dispose() {
    _tracker.dispose();
    _analyzer.dispose();
    _liveAnalyzer.dispose();
    _strikes?.dispose();
  }
}
