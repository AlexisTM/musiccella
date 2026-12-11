import 'dart:math' as math;
import 'dart:typed_data';

import 'package:score_model/score_model.dart';

import '../dsp/onset.dart';
import '../dsp/salience.dart';
import '../own_sound.dart';

/// How soon the mic must answer a strike, traded against what it hears:
/// [fast] answers within [maxLatency] of 100 ms, [slow] waits for the long
/// window wholly past the strike, which bass notes in chords need.
/// Measured in docs/mic_dataset.md.
enum MicResponse {
  fast(Duration(milliseconds: 100), SalienceSettings.recent),
  medium(Duration(milliseconds: 140), SalienceSettings.recent),
  slow(Duration(milliseconds: 200), SalienceSettings.recent);

  const MicResponse(this.maxLatency, this.analysis);
  final Duration maxLatency;
  final SalienceSettings analysis;

  /// Fast judges chords before low notes settle, so a chord that only partly
  /// verifies yet gets no verdict rather than a wrong-note guess.
  NoteDetectorTuning get tuning =>
      NoteDetectorTuning(maxLatency: maxLatency, partialEvidence: this == MicResponse.fast ? 0.3 : 0);
}

/// What the polyphonic detector analyses. Measured in docs/mic_dataset.md.
class SalienceSettings {
  const SalienceSettings({
    this.hop = 512,
    this.resolutions = 3,
    this.harmonics = 20,
    this.maxHz = 5000,
    this.cycles = 66.7,
    this.tail = 0.5,
    this.tailMs = 0,
  });

  /// Samples between analysis frames at 48 kHz; scaled to the actual rate.
  final int hop;

  /// FFT sizes, doubling from 2048 (4096 above 50 kHz), 1 to 3.
  final int resolutions;

  /// Partials per comb.
  final int harmonics;

  /// Highest partial read.
  final double maxHz;

  /// Periods of a partial the window it is read from must hold: fewer reads
  /// bass partials from shorter windows, which a tight latency budget needs.
  final double cycles;

  /// Share of each analysis window spent falling: 0.5 is Hann; less weighs
  /// the newest samples most, so a strike counts fully within the latency budget.
  final double tail;

  /// The fall as a time in ms, the same for every window, instead of [tail]
  /// when above 0; a window shorter than twice this stays Hann.
  final double tailMs;

  static const standard = SalienceSettings();

  /// Windows falling over their newest 10 ms, so a strike counts fully within
  /// any of the [MicResponse] budgets: better precision and chords in all three.
  static const recent = SalienceSettings(tailMs: 10);

  @override
  bool operator ==(Object other) =>
      other is SalienceSettings &&
      other.hop == hop &&
      other.resolutions == resolutions &&
      other.harmonics == harmonics &&
      other.maxHz == maxHz &&
      other.cycles == cycles &&
      other.tail == tail &&
      other.tailMs == tailMs;

  @override
  int get hashCode => Object.hash(hop, resolutions, harmonics, maxHz, cycles, tail, tailMs);
}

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

/// Thresholds of the polyphonic detector, tuned on real piano recordings:
/// measure any change with the benchmark in docs/mic_dataset.md.
class NoteDetectorTuning {
  const NoteDetectorTuning({
    this.relativeRise = 0.3,
    this.octaveRivalRatio = 1.6,
    this.twelfthRivalRatio = 2.2,
    this.rivalRatioRelaxed = 1.25,
    this.oddRatio = 0.25,
    this.neighbour = 1.2,
    this.tonality = 0.4,
    this.ownMargin = 0.3,
    this.ownSignificant = 0.15,
    this.ownWindow = const Duration(milliseconds: 40),
    this.afterWindowFraction = 0.6,
    this.absoluteFloor = 1e-4,
    this.expectedLead = const Duration(milliseconds: 60),
    this.strongOnsetDb = 9,
    this.weakOnsetDb = 4,
    this.weakFreshness = 0.8,
    this.strongFreshness = 0,
    this.minRepeat = const Duration(milliseconds: 80),
    this.maxLatency = const Duration(milliseconds: 100),
    this.inputBlock = const Duration(milliseconds: 10),
    this.partialEvidence = 0,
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

  /// An onset is judged against every pitch expected from this long before
  /// it until its verification, so a short note that stopped being expected
  /// while the detector waited for its frames still counts.
  final Duration expectedLead;

  /// Onsets at least this strong are judged in full: verified notes, guesses
  /// of wrong notes, unpitched strikes.
  final double strongOnsetDb;

  /// Weaker onsets down to this only count when an expected pitch verifies:
  /// a soft note under ringing ones, or a strike masked by the app's own click.
  final double weakOnsetDb;

  /// On a weak onset a pitch's comb rise must reach this fraction of its
  /// level before, so a note still ringing is not struck again by beating.
  final double weakFreshness;

  /// The same on a strong onset, for notes found again while they ring.
  final double strongFreshness;

  /// A pitch found again this soon is the same strike seen by a second onset
  /// inside its attack; no key repeats faster.
  final Duration minRepeat;

  /// Longest delay from a strike to its verdict. Every look is placed so its
  /// frame completes within it, a hop of slack included.
  final Duration maxLatency;

  /// How much audio the caller hands over at a time ([MicStream] polls every 10 ms).
  final Duration inputBlock;

  /// When a chord is expected, none of it verifies but one of its pitches
  /// rose by this fraction of the strongest real rise, the strike gets no
  /// verdict instead of a wrong-note guess; 0 always guesses.
  final double partialEvidence;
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
    this.analysis = SalienceSettings.recent,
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
  final SalienceSettings analysis;

  /// What the app plays, on the timeline [toTimeline] maps samples to.
  final OwnSoundModel own;

  /// Maps a detector sample index to the frame timeline of [own].
  int Function(int sample) toTimeline;

  PitchRange _instrument;
  double _stretch;
  Set<int> _expected = const {};
  late SalienceDetector _salience;
  late int _mainWindow;
  late OnsetDetector _onsets;
  late OnsetDetector _weakOnsets;

  /// Onsets waiting for their frames, by sample.
  final List<_Pending> _pending = [];

  /// Recent strong onset samples; a weak onset near one is the same strike's
  /// key noise or tail and must not take its place.
  final List<int> _strongAt = [];
  final Map<int, Float32List> _templates = {};
  int _fed = 0;

  PitchRange get range => _instrument;
  Set<int> get expected => _expected;

  /// (first sample, pitches) each expected set applied from; oldest first.
  final List<(int, Set<int>)> _expectedLog = [];

  void setExpected(Set<int> pitches) {
    _expected = Set.unmodifiable(pitches);
    if (_expectedLog.isNotEmpty && _expectedLog.last.$1 == _fed) _expectedLog.removeLast();
    _expectedLog.add((_fed, _expected));
  }

  Set<int> _expectedSince(int sample) {
    final from = sample - (tuning.expectedLead.inMicroseconds * sampleRate / 1e6).round();
    final out = <int>{};
    for (var i = 0; i < _expectedLog.length; i++) {
      final until = i + 1 < _expectedLog.length ? _expectedLog[i + 1].$1 : _fed + 1;
      if (until > from) out.addAll(_expectedLog[i].$2);
    }
    return out;
  }

  void _pruneExpected() {
    final keep = _fed - 2 * sampleRate;
    while (_expectedLog.length > 1 && _expectedLog[1].$1 <= keep) {
      _expectedLog.removeAt(0);
    }
  }

  /// Rebuilds the analysis for another instrument; pending onsets are dropped.
  void setInstrument(PitchRange range, {double stretchCentsPerOctave = 0}) {
    _salience.dispose();
    _onsets.dispose();
    _weakOnsets.dispose();
    _instrument = range;
    _stretch = stretchCentsPerOctave;
    _build();
  }

  void _build() {
    _salience = SalienceDetector(
      sampleRate: sampleRate,
      range: _instrument,
      stretchCentsPerOctave: _stretch,
      hop: math.max(64, (analysis.hop * sampleRate / 48000).round()),
      resolutions: analysis.resolutions,
      harmonics: analysis.harmonics,
      maxHz: analysis.maxHz,
      cycles: analysis.cycles,
      tail: analysis.tail,
      tailMs: analysis.tailMs,
    );
    // The verification frame is placed for the 170 ms window; a longer one only serves the late look.
    _mainWindow = _salience.windowOf(math.min(2, _salience.resolutions - 1));
    _onsets = OnsetDetector(sampleRate: sampleRate, thresholdDb: tuning.strongOnsetDb);
    _weakOnsets = OnsetDetector(sampleRate: sampleRate, thresholdDb: tuning.weakOnsetDb);
    _pending.clear();
    _strongAt.clear();
    _lastFound.clear();
    _templates.clear();
    _onsetBase = _fed;
    _salienceBase = _fed;
  }

  int _onsetBase = 0;
  int _salienceBase = 0;

  /// Feeds samples; returns the notes whose verification completed.
  /// [reference] is what the app played over the same samples, as the mic
  /// should hear it in time; the app's own sound is then taken out of the
  /// analysis instead of predicted from [own].
  List<DetectedNote> process(Float32List samples, {Float32List? reference}) {
    if (reference != null && reference.length != samples.length) {
      throw ArgumentError('reference length ${reference.length} != ${samples.length}');
    }
    final out = <DetectedNote>[];
    final hop = _salience.hop;
    for (var i = 0; i < samples.length; i += hop) {
      final end = math.min(samples.length, i + hop);
      final chunk = Float32List.sublistView(samples, i, end);
      final ref = reference == null ? null : Float32List.sublistView(reference, i, end);
      for (final o in _onsets.push(chunk, reference: ref)) {
        _queue(_Pending(Onset(o.sample + _onsetBase, o.strength, o.levelDb), _Kind.strong));
        _strongAt.add(o.sample + _onsetBase);
      }
      for (final o in _weakOnsets.push(chunk, reference: ref)) {
        _queue(_Pending(Onset(o.sample + _onsetBase, o.strength, o.levelDb), _Kind.weak));
      }
      _salience.push(chunk, reference: ref);
      _fed += chunk.length;
      _drain(out);
    }
    _pruneExpected();
    return out;
  }

  /// Sample of the last detection per pitch.
  final Map<int, int> _lastFound = {};

  bool _fresh(DetectedNote n, Duration minRepeat) {
    final p = n.pitch;
    if (p == null) return true;
    final last = _lastFound[p];
    if (last != null && (n.sample - last).abs() < minRepeat.inMicroseconds * sampleRate ~/ 1000000) return false;
    _lastFound[p] = n.sample;
    return true;
  }

  void _queue(_Pending p) {
    var i = _pending.length;
    while (i > 0 && _pending[i - 1].onset.sample > p.onset.sample) {
      i--;
    }
    _pending.insert(i, p);
  }

  /// A weak onset this close before or after a strong one is the same strike:
  /// key noise ahead of the hammer, or its tail. Judged, its frames would take
  /// the strike's notes at the wrong time.
  /// Samples past a strike its verification frame may end, within the budget:
  /// [frames] more frames are still needed after it (the watcher waits two).
  int _reach({int frames = 0}) {
    final budget = (tuning.maxLatency.inMicroseconds * sampleRate / 1e6).round() - (frames + 1) * _salience.hop;
    // The caller's input blocks, and an onset found a few ms after the strike.
    final slack = ((tuning.inputBlock.inMicroseconds / 1e6 + 0.008) * sampleRate).round();
    return math.min((tuning.afterWindowFraction * _mainWindow).round(), budget - slack);
  }

  /// Reach of the late look, when the budget leaves it at least 30 ms more
  /// than the first one; null otherwise.
  int? _lateReach() {
    final budget = (tuning.maxLatency.inMicroseconds * sampleRate / 1e6).round() - _salience.hop;
    final slack = ((tuning.inputBlock.inMicroseconds / 1e6 + 0.008) * sampleRate).round();
    final reach = math.min(_salience.window, budget - slack);
    return reach >= _reach() + (0.03 * sampleRate).round() ? reach : null;
  }

  /// A weak onset this close before a strong one (as far as the budget lets
  /// it be known) or after one is the same strike: key noise ahead of the
  /// hammer, or its tail. Judged, its frames would take the strike's notes at
  /// the wrong time.
  static const _weakAfter = 0.06;

  bool _nearStrong(int sample) {
    final before = math.min((0.12 * sampleRate).round(), _reach() - (0.012 * sampleRate).round());
    final after = (_weakAfter * sampleRate).round();
    _strongAt.removeWhere((s) => s < sample - 4 * after);
    return _strongAt.any((s) => s - sample <= before && sample - s <= after);
  }

  void _drain(List<DetectedNote> out) {
    final frames = _salience.frameCount;
    var i = 0;
    while (i < _pending.length) {
      final p = _pending[i];
      final o = p.onset;
      final local = o.sample - _salienceBase;
      if (local < 0) {
        _pending.removeAt(i);
        continue;
      }
      final before = (local ~/ _salience.hop) - 1;
      final after = _salience.frameEndingAfter(local + (p.kind == _Kind.late ? _lateReach()! : _reach()));
      if (after >= frames) {
        // Later entries of another kind may already be due.
        i++;
        continue;
      }
      _pending.removeAt(i);
      if (before < 0 || !_salience.hasFrame(before) || !_salience.hasFrame(after)) continue;
      if (p.kind == _Kind.weak && _nearStrong(o.sample)) continue;
      final ra = _salience.rise(after: after, before: before);
      final notes = _evaluate(o, ra, _salience.ownRise(after: after, before: before));
      final level = _salience.scores(before);
      bool fresh(DetectedNote n, double k) =>
          n.pitch == null || k <= 0 || ra.riseOf(n.pitch!) >= k * level[n.pitch! - _salience.lowPitch];
      bool sure(DetectedNote n) => n.pitch != null && n.certainty == InputCertainty.certain;
      switch (p.kind) {
        case _Kind.strong:
          final judged = [
            for (final n in notes)
              if (n.certainty != InputCertainty.guessed && n.pitch != null) n,
          ];
          final guesses = [
            for (final n in notes)
              if (n.certainty == InputCertainty.guessed || n.pitch == null) n,
          ];
          out.addAll(judged.where((n) => fresh(n, tuning.strongFreshness) && _fresh(n, tuning.minRepeat)));
          final open = _expectedSince(o.sample).difference({for (final n in judged) n.pitch!});
          if (_lateReach() != null && open.any((e) => e >= _instrument.low && e <= _instrument.high)) {
            // Low notes resolve on the long window wholly past the strike: look again before calling it wrong.
            _queue(_Pending(o, _Kind.late, open: open, guesses: guesses));
          } else {
            out.addAll(guesses);
          }
        case _Kind.late:
          final tonal = _salience.estimate(maxVoices: 1).tonality >= tuning.tonality;
          final late = !tonal
              ? const <DetectedNote>[]
              : notes.where((n) => sure(n) && p.open.contains(n.pitch) && _fresh(n, tuning.minRepeat)).toList();
          out.addAll(late);
          if (late.isEmpty) out.addAll(p.guesses);
        case _Kind.weak:
          out.addAll(notes.where((n) => sure(n) && fresh(n, tuning.weakFreshness) && _fresh(n, _weakRepeat)));
      }
    }
  }

  static const _weakRepeat = Duration(milliseconds: 250);

  Float32List _template(int pitch) => _templates.putIfAbsent(pitch, () => _salience.template(pitch));

  List<DetectedNote> _evaluate(Onset onset, RiseAnalysis ra, Float32List? ownRise) {
    final t = tuning;
    final expected = _expectedSince(onset.sample);
    final lo = _instrument.low, hi = _instrument.high;
    double r(int p) => (p >= lo && p <= hi) ? ra.riseOf(p) : 0;
    var maxRise = 0.0;
    // Strongest rise of a pitch with odd partials of its own: the comb an octave
    // under a loud note collects all its partials and would dwarf the chord.
    var realMax = 0.0;
    for (var p = lo; p <= hi; p++) {
      final v = r(p);
      maxRise = math.max(maxRise, v);
      final o = ra.oddOf(p), e = ra.evenOf(p);
      if (o < 0 || e < 0 || o >= t.oddRatio * e) realMax = math.max(realMax, v);
    }
    final velocity = (20 + (onset.levelDb + 60) / 60 * 107).round().clamp(1, 127);
    if (maxRise <= t.absoluteFloor) {
      if (ownRise != null && ownRise.any((v) => v > t.absoluteFloor)) return const [];
      return [DetectedNote(sample: onset.sample, pitch: null, certainty: InputCertainty.certain, velocity: velocity)];
    }

    final at = toTimeline(onset.sample);
    final window = (t.ownWindow.inMicroseconds * sampleRate / 1e6).round();
    final ownNotes = own.onsetsNear(at, window);
    final ownPitches = {for (final n in ownNotes) n.pitch};
    final pred = Float64List(hi - lo + 1);
    var ownMax = 0.0;
    if (ownRise != null) {
      for (var p = lo; p <= hi; p++) {
        final v = ownRise[p - _salience.lowPitch].toDouble();
        pred[p - lo] = v;
        ownMax = math.max(ownMax, v);
      }
    }
    for (final n in ownRise != null ? const <OwnNote>[] : ownNotes) {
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
      final m = _salience.rival(rival, divisor, expected.where((e) => e != p && e != rival));
      if (m.shared < 0 || m.between < 0) return true;
      final k = (expected.contains(rival) || ownPitches.contains(rival))
          ? t.rivalRatioRelaxed
          : (divisor == 2 ? t.octaveRivalRatio : t.twelfthRivalRatio);
      return m.shared > k * m.between;
    }

    bool verified(int p) {
      final rp = r(p);
      if (rp < t.relativeRise * realMax || rp < t.absoluteFloor) return false;
      for (final nb in [p - 1, p + 1]) {
        if (nb >= lo && nb <= hi && !expected.contains(nb) && rp < t.neighbour * r(nb)) return false;
      }
      if (!superOk(p)) return false;
      return beats(p, p - 12, 2) && beats(p, p - 19, 3);
    }

    final found = <DetectedNote>[];
    // Lowest first, so an expected rival already confirmed does not veto the note above it.
    for (final p in expected.toList()..sort()) {
      if (p < lo || p > hi || !verified(p)) continue;
      confirmed.add(p);
      final pr = pred[p - lo];
      final rp = r(p);
      final certainty = (pr > t.ownSignificant * rp && rp <= (1 + t.ownMargin) * pr)
          ? InputCertainty.ambiguous
          : InputCertainty.certain;
      found.add(DetectedNote(sample: onset.sample, pitch: p, certainty: certainty, velocity: velocity));
    }
    if (ownRise != null) {
      // The app's own sound took this pitch's evidence: too close to call, never wrong.
      for (final p in expected) {
        if (p < lo || p > hi || confirmed.contains(p)) continue;
        final pr = pred[p - lo];
        if (pr > t.relativeRise * ownMax && r(p) + pr >= t.relativeRise * (maxRise + ownMax)) {
          found.add(
            DetectedNote(sample: onset.sample, pitch: p, certainty: InputCertainty.ambiguous, velocity: velocity),
          );
        }
      }
    }
    if (found.isNotEmpty) return found;
    // An expected pitch rose strongly but failed a later check: too early to tell, not a wrong note.
    if (t.partialEvidence > 0 && expected.any((p) => p >= lo && p <= hi && r(p) >= t.partialEvidence * realMax)) {
      return const [];
    }

    final excess = Float64List(hi - lo + 1);
    var best = lo;
    for (var p = lo; p <= hi; p++) {
      // With a reference the own share is already out of r, so only the margin remains.
      excess[p - lo] = r(p) - (ownRise != null ? t.ownMargin : 1 + t.ownMargin) * pred[p - lo];
      if (excess[p - lo] > excess[best - lo]) best = p;
    }
    final appStruck = ownNotes.isNotEmpty || ownMax > t.relativeRise * maxRise;
    final ownHeard = appStruck || own.clickNear(at, window);
    // A guess on the app's own strike could call the player wrong for the app's note.
    if (appStruck) return const [];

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
    // Hearing the expected note itself is no grounds to call the player wrong.
    if (expected.contains(q)) return const [];
    return [DetectedNote(sample: onset.sample, pitch: q, certainty: InputCertainty.guessed, velocity: velocity)];
  }

  void dispose() {
    _salience.dispose();
    _onsets.dispose();
    _weakOnsets.dispose();
  }
}

enum _Kind { strong, weak, late }

/// An onset waiting for its frames. A late look re-judges a strong onset's
/// [open] expected pitches and emits its [guesses] only if none verifies.
class _Pending {
  _Pending(this.onset, this.kind, {this.open = const {}, this.guesses = const []});
  final Onset onset;
  final _Kind kind;
  final Set<int> open;
  final List<DetectedNote> guesses;
}
