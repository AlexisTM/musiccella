import 'dart:math' as math;
import 'dart:typed_data';

import 'package:score_model/score_model.dart';

import '../dsp/onset.dart';
import '../dsp/salience.dart';
import '../own_sound.dart';

/// A note (or unpitched strike) found in the mic signal.
class DetectedNote {
  const DetectedNote({
    required this.sample,
    required this.pitch,
    required this.certainty,
    required this.velocity,
    this.on = true,
  });

  /// Sample index from the first sample the detector was fed.
  final int sample;

  /// Null for an unpitched onset.
  final int? pitch;
  final InputCertainty certainty;
  final int velocity;
  final bool on;

  @override
  String toString() => 'DetectedNote(${pitch ?? 'onset'} ${on ? 'on' : 'off'} @$sample ${certainty.name} v$velocity)';
}

/// Thresholds of the polyphonic detector, tuned on synthesized piano tones.
class NoteDetectorTuning {
  const NoteDetectorTuning({
    this.relativeRise = 0.3,
    this.octaveRivalRatio = 1.6,
    this.twelfthRivalRatio = 2.2,
    this.rivalRatioRelaxed = 1.25,
    this.oddRatio = 0.25,
    this.neighbour = 0.9,
    this.tonality = 0.4,
    this.ownMargin = 0.3,
    this.ownSignificant = 0.15,
    this.ownWindow = const Duration(milliseconds: 40),
    this.afterWindowFraction = 0.6,
    this.absoluteFloor = 1e-4,
  });

  /// A pitch's comb rise must reach this fraction of the strongest rise.
  final double relativeRise;

  /// The octave-below rival wins unless shared partials beat in-between ones by this.
  final double octaveRivalRatio;

  /// Same for the twelfth below, whose shared partials are a third of its own.
  final double twelfthRivalRatio;

  /// Either ratio when the rival is itself expected or played by the app.
  final double rivalRatioRelaxed;

  /// Odd partials of a pitch must reach this fraction of its even ones, or the
  /// sound is the octave above.
  final double oddRatio;

  /// A pitch must reach this fraction of an unexpected semitone neighbour.
  final double neighbour;

  /// Below this tonality of the spectral rise an onset is unpitched (a clap, a knock).
  final double tonality;

  /// A note counts over the app's own sound when it beats the prediction by this fraction.
  final double ownMargin;

  /// Predicted own rise above this fraction of the observed one makes the app's sound matter.
  final double ownSignificant;

  /// App note-ons within this distance of an onset count as starting with it.
  final Duration ownWindow;

  /// Verification frame: the longest window has this fraction of itself after the onset.
  final double afterWindowFraction;

  final double absoluteFloor;
}

/// Polyphonic mic detector of 7.3: onset, then harmonic comb verification of
/// the expected pitches against sub-harmonic rivals and the app's own sound.
/// Releases are not detected.
class NoteDetector {
  NoteDetector({
    this.sampleRate = 48000,
    PitchRange range = const PitchRange(21, 108),
    double stretchCentsPerOctave = 0,
    this.tuning = const NoteDetectorTuning(),
    OwnSoundModel? own,
    int Function(int sample)? toTimeline,
  }) : _instrument = range,
       _stretch = stretchCentsPerOctave,
       own = own ?? OwnSoundModel(),
       toTimeline = toTimeline ?? _identity {
    _build();
  }

  static int _identity(int s) => s;

  final int sampleRate;
  final NoteDetectorTuning tuning;

  /// What the app plays, on the timeline [toTimeline] maps samples to.
  final OwnSoundModel own;

  /// Maps a detector sample index to the frame timeline of [own].
  int Function(int sample) toTimeline;

  PitchRange _instrument;
  double _stretch;
  Set<int> _expected = const {};
  late SalienceDetector _salience;
  late OnsetDetector _onsets;
  final List<Onset> _pending = [];
  final Map<int, Float32List> _templates = {};
  int _fed = 0;

  PitchRange get range => _instrument;
  Set<int> get expected => _expected;

  void setExpected(Set<int> pitches) => _expected = Set.unmodifiable(pitches);

  /// Rebuilds the analysis for another instrument; pending onsets are dropped.
  void setInstrument(PitchRange range, {double stretchCentsPerOctave = 0}) {
    _salience.dispose();
    _onsets.dispose();
    _instrument = range;
    _stretch = stretchCentsPerOctave;
    _build();
  }

  void _build() {
    _salience = SalienceDetector(sampleRate: sampleRate, range: _instrument, stretchCentsPerOctave: _stretch);
    _onsets = OnsetDetector(sampleRate: sampleRate);
    _pending.clear();
    _templates.clear();
    _onsetBase = _fed;
    _salienceBase = _fed;
  }

  int _onsetBase = 0;
  int _salienceBase = 0;

  /// Feeds samples; returns the notes whose verification completed.
  List<DetectedNote> process(Float32List samples) {
    final out = <DetectedNote>[];
    final hop = _salience.hop;
    for (var i = 0; i < samples.length; i += hop) {
      final end = math.min(samples.length, i + hop);
      final chunk = Float32List.sublistView(samples, i, end);
      for (final o in _onsets.push(chunk)) {
        _pending.add(Onset(o.sample + _onsetBase, o.strength, o.levelDb));
      }
      _salience.push(chunk);
      _fed += chunk.length;
      _drain(out);
    }
    return out;
  }

  void _drain(List<DetectedNote> out) {
    final frames = _salience.frameCount;
    while (_pending.isNotEmpty) {
      final o = _pending.first;
      final local = o.sample - _salienceBase;
      if (local < 0) {
        _pending.removeAt(0);
        continue;
      }
      final before = (local ~/ _salience.hop) - 1;
      final after = _salience.frameEndingAfter(local + (tuning.afterWindowFraction * _salience.window).round());
      if (after >= frames) return;
      _pending.removeAt(0);
      if (before < 0 || !_salience.hasFrame(before) || !_salience.hasFrame(after)) continue;
      out.addAll(_evaluate(o, _salience.rise(after: after, before: before)));
    }
  }

  Float32List _template(int pitch) => _templates.putIfAbsent(pitch, () => _salience.template(pitch));

  List<DetectedNote> _evaluate(Onset onset, RiseAnalysis ra) {
    final t = tuning;
    final lo = _instrument.low, hi = _instrument.high;
    double r(int p) => (p >= lo && p <= hi) ? ra.riseOf(p) : 0;
    var maxRise = 0.0;
    for (var p = lo; p <= hi; p++) {
      maxRise = math.max(maxRise, r(p));
    }
    final velocity = (20 + (onset.levelDb + 60) / 60 * 107).round().clamp(1, 127);
    if (maxRise <= t.absoluteFloor) {
      return [DetectedNote(sample: onset.sample, pitch: null, certainty: InputCertainty.certain, velocity: velocity)];
    }

    final at = toTimeline(onset.sample);
    final window = (t.ownWindow.inMicroseconds * sampleRate / 1e6).round();
    final ownNotes = own.onsetsNear(at, window);
    final ownPitches = {for (final n in ownNotes) n.pitch};
    final pred = Float64List(hi - lo + 1);
    for (final n in ownNotes) {
      if (n.pitch < _salience.lowPitch || n.pitch > hi) continue;
      final tpl = _template(n.pitch);
      final self = tpl[n.pitch - _salience.lowPitch];
      if (self <= 0) continue;
      final calibrated = own.levelFor(n.pitch);
      final level = calibrated != null ? calibrated * n.velocity / 100 : ra.riseOf(n.pitch);
      for (var p = lo; p <= hi; p++) {
        pred[p - lo] += level * tpl[p - _salience.lowPitch] / self;
      }
    }

    bool superOk(int p) {
      final o = ra.oddOf(p), e = ra.evenOf(p);
      if (o < 0 || e < 0) return true;
      return o >= t.oddRatio * e;
    }

    final confirmed = <int>{};

    bool beats(int p, int rival, int divisor) {
      if (rival < lo || confirmed.contains(rival)) return true;
      final m = _salience.rival(rival, divisor, _expected.where((e) => e != p && e != rival));
      if (m.shared < 0 || m.between < 0) return true;
      final k = (_expected.contains(rival) || ownPitches.contains(rival))
          ? t.rivalRatioRelaxed
          : (divisor == 2 ? t.octaveRivalRatio : t.twelfthRivalRatio);
      return m.shared > k * m.between;
    }

    bool verified(int p) {
      final rp = r(p);
      if (rp < t.relativeRise * maxRise || rp < t.absoluteFloor) return false;
      for (final nb in [p - 1, p + 1]) {
        if (nb >= lo && nb <= hi && !_expected.contains(nb) && rp < t.neighbour * r(nb)) return false;
      }
      if (!superOk(p)) return false;
      return beats(p, p - 12, 2) && beats(p, p - 19, 3);
    }

    final found = <DetectedNote>[];
    // Lowest first, so an expected rival already confirmed does not veto the note above it.
    for (final p in _expected.toList()..sort()) {
      if (p < lo || p > hi || !verified(p)) continue;
      confirmed.add(p);
      final pr = pred[p - lo];
      final rp = r(p);
      final certainty = (pr > t.ownSignificant * rp && rp <= (1 + t.ownMargin) * pr)
          ? InputCertainty.ambiguous
          : InputCertainty.certain;
      found.add(DetectedNote(sample: onset.sample, pitch: p, certainty: certainty, velocity: velocity));
    }
    if (found.isNotEmpty) return found;

    final excess = Float64List(hi - lo + 1);
    var best = lo;
    for (var p = lo; p <= hi; p++) {
      excess[p - lo] = r(p) - (1 + t.ownMargin) * pred[p - lo];
      if (excess[p - lo] > excess[best - lo]) best = p;
    }
    final ownHeard = ownNotes.isNotEmpty || own.clickNear(at, window);
    if (ownNotes.isNotEmpty && excess[best - lo] <= 0.5 * t.relativeRise * maxRise) return const [];

    if (_salience.estimate(maxVoices: 1).tonality < t.tonality) {
      if (ownHeard) return const [];
      return [DetectedNote(sample: onset.sample, pitch: null, certainty: InputCertainty.certain, velocity: velocity)];
    }
    var q = best;
    for (var step = 0; step < 4; step++) {
      if (q - 12 >= lo && r(q - 12) >= 0.5 * r(q) && !beats(q, q - 12, 2) && superOk(q - 12)) {
        q -= 12;
        continue;
      }
      if (q - 19 >= lo && r(q - 19) >= 0.5 * r(q) && !beats(q, q - 19, 3)) {
        q -= 19;
        continue;
      }
      if (!superOk(q) && q + 12 <= hi && r(q + 12) >= 0.3 * r(q)) {
        q += 12;
        continue;
      }
      break;
    }
    return [DetectedNote(sample: onset.sample, pitch: q, certainty: InputCertainty.guessed, velocity: velocity)];
  }

  void dispose() {
    _salience.dispose();
    _onsets.dispose();
  }
}
