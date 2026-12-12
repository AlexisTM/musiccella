import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:score_model/score_model.dart';

import 'maps.dart';

/// Scores of one recording or of a whole category; counts add up.
class BenchCounts {
  int files = 0;
  int notes = 0;
  int hits = 0;
  int extras = 0;
  int noOnset = 0;
  int notVerified = 0;
  int decoys = 0;
  int decoysAccepted = 0;

  /// Guessed or unpitched outputs while every played note was expected:
  /// each one shows the player a wrong note they did not play.
  int wrongs = 0;

  /// Outputs marked too close to call over the app's own sound.
  int unjudged = 0;

  /// Second pass: near-miss wrong notes the player is told are wrong.
  int decoysCaught = 0;
  double absError = 0;

  /// Detector time and audio length of the scored pass, for the real-time factor.
  double cpuSeconds = 0;
  double audioSeconds = 0;

  /// Delay from each hit's labelled onset to the end of the block it came
  /// out of, in 10 ms bins up to 300 ms.
  List<int> latencyBins = List.filled(31, 0);
  double latencySum = 0;

  void add(BenchCounts o) {
    files += o.files;
    notes += o.notes;
    hits += o.hits;
    extras += o.extras;
    noOnset += o.noOnset;
    notVerified += o.notVerified;
    decoys += o.decoys;
    decoysAccepted += o.decoysAccepted;
    wrongs += o.wrongs;
    unjudged += o.unjudged;
    decoysCaught += o.decoysCaught;
    cpuSeconds += o.cpuSeconds;
    audioSeconds += o.audioSeconds;
    latencySum += o.latencySum;
    for (var i = 0; i < latencyBins.length; i++) {
      latencyBins[i] += o.latencyBins[i];
    }
    absError += o.absError;
  }

  double get recall => notes == 0 ? 0 : hits / notes;
  double get precision => hits + extras == 0 ? 0 : hits / (hits + extras);
  double get f1 => recall + precision == 0 ? 0 : 2 * recall * precision / (recall + precision);
  double get caught => decoys == 0 ? 0 : decoysCaught / decoys;
  double get falseAccept => decoys == 0 ? 0 : decoysAccepted / decoys;
  double get wrongRate => notes == 0 ? 0 : wrongs / notes;
  double get meanLatencyMs => hits == 0 ? 0 : 1000 * latencySum / hits;

  /// Bin edge under which 95% of hits came out.
  double get p95LatencyMs {
    final total = latencyBins.fold(0, (a, b) => a + b);
    if (total == 0) return 0;
    var seen = 0;
    for (var i = 0; i < latencyBins.length; i++) {
      seen += latencyBins[i];
      if (seen >= 0.95 * total) return 10.0 * (i + 1);
    }
    return 310;
  }

  /// Latency under which the share [q] of hits came out, read inside its bin.
  double latencyQuantileMs(double q) {
    final total = latencyBins.fold(0, (a, b) => a + b);
    var seen = 0;
    for (var i = 0; i < latencyBins.length && total > 0; i++) {
      if (seen + latencyBins[i] >= q * total) return 10.0 * (i + (q * total - seen) / latencyBins[i]);
      seen += latencyBins[i];
    }
    return 0;
  }

  /// Share of the notes found within 50 ms of their labelled strike.
  double get recallBy50 => notes == 0 ? 0 : latencyBins.take(5).fold(0, (a, b) => a + b) / notes;

  double get realtime => cpuSeconds == 0 ? 0 : audioSeconds / cpuSeconds;
  double get meanErrorMs => hits == 0 ? 0 : 1000 * absError / hits;

  Map<String, Object> toJson() => {
    'files': files,
    'notes': notes,
    'hits': hits,
    'extras': extras,
    'noOnset': noOnset,
    'notVerified': notVerified,
    'decoys': decoys,
    'decoysAccepted': decoysAccepted,
    'wrongs': wrongs,
    'unjudged': unjudged,
    'decoysCaught': decoysCaught,
    'cpuSeconds': cpuSeconds,
    'latencySum': latencySum,
    'latencyBins': latencyBins,
    'audioSeconds': audioSeconds,
    'absError': absError,
  };

  static BenchCounts fromJson(Map<String, dynamic> j) => BenchCounts()
    ..files = j['files'] as int
    ..notes = j['notes'] as int
    ..hits = j['hits'] as int
    ..extras = j['extras'] as int
    ..noOnset = j['noOnset'] as int
    ..notVerified = j['notVerified'] as int
    ..decoys = j['decoys'] as int
    ..decoysAccepted = j['decoysAccepted'] as int
    ..wrongs = (j['wrongs'] as int?) ?? 0
    ..unjudged = (j['unjudged'] as int?) ?? 0
    ..decoysCaught = (j['decoysCaught'] as int?) ?? 0
    ..cpuSeconds = ((j['cpuSeconds'] as num?) ?? 0).toDouble()
    ..latencySum = ((j['latencySum'] as num?) ?? 0).toDouble()
    ..latencyBins = j['latencyBins'] == null ? List.filled(31, 0) : [for (final v in j['latencyBins'] as List) v as int]
    ..audioSeconds = ((j['audioSeconds'] as num?) ?? 0).toDouble()
    ..absError = (j['absError'] as num).toDouble();
}

/// Detector tuning from MIC_RESPONSE (fast, medium, slow) and MIC_TUNE over it, e.g. `strongOnsetDb=8,weakFreshness=1`.
final NoteDetectorTuning benchTuning = () {
  final v = <String, double>{};
  for (final kv in (Platform.environment['MIC_TUNE'] ?? '').split(',')) {
    final p = kv.split('=');
    if (p.length == 2) v[p[0].trim()] = double.parse(p[1]);
  }
  final response = MicResponse.values.asNameMap()[Platform.environment['MIC_RESPONSE'] ?? ''];
  final d = response?.tuning ?? const NoteDetectorTuning();
  Duration ms(String k, Duration x) => v[k] == null ? x : Duration(microseconds: (v[k]! * 1000).round());
  return NoteDetectorTuning(
    relativeRise: v['relativeRise'] ?? d.relativeRise,
    octaveRivalRatio: v['octaveRivalRatio'] ?? d.octaveRivalRatio,
    twelfthRivalRatio: v['twelfthRivalRatio'] ?? d.twelfthRivalRatio,
    rivalRatioRelaxed: v['rivalRatioRelaxed'] ?? d.rivalRatioRelaxed,
    oddRatio: v['oddRatio'] ?? d.oddRatio,
    neighbour: v['neighbour'] ?? d.neighbour,
    tonality: v['tonality'] ?? d.tonality,
    ownMargin: v['ownMargin'] ?? d.ownMargin,
    ownSignificant: v['ownSignificant'] ?? d.ownSignificant,
    afterWindowFraction: v['afterWindowFraction'] ?? d.afterWindowFraction,
    absoluteFloor: v['absoluteFloor'] ?? d.absoluteFloor,
    expectedLead: ms('expectedLeadMs', d.expectedLead),
    strongOnsetDb: v['strongOnsetDb'] ?? d.strongOnsetDb,
    weakOnsetDb: v['weakOnsetDb'] ?? d.weakOnsetDb,
    weakFreshness: v['weakFreshness'] ?? d.weakFreshness,
    strongFreshness: v['strongFreshness'] ?? d.strongFreshness,
    minRepeat: ms('minRepeatMs', d.minRepeat),
    maxLatency: ms('maxLatencyMs', d.maxLatency),
    partialEvidence: v['partialEvidence'] ?? d.partialEvidence,
    mpe: v['mpe'] == null ? d.mpe : v['mpe'] != 0,
    mpeDeadline: ms('mpeDeadlineMs', d.mpeDeadline),
    mpeMargin: v['mpeMargin'] ?? d.mpeMargin,
    mpeRise: v['mpeRise'] ?? d.mpeRise,
    mpeConfirm: v['mpeConfirm'] ?? d.mpeConfirm,
    mpeVeto: v['mpeVeto'] ?? d.mpeVeto,
    mpePolyphony: v['mpePolyphony']?.round() ?? d.mpePolyphony,
    complexRise: v['complexRise'] == null ? d.complexRise : v['complexRise'] != 0,
    onsetWindow: v['onsetWindow'] == null ? d.onsetWindow : v['onsetWindow'] != 0,
    reassign: v['reassign'] == null ? d.reassign : v['reassign'] != 0,
  );
}();

final MultiPitchModel? benchMpe = benchTuning.mpe ? MultiPitchModel.fromDirectory('assets/mpe') : null;

/// Analysis settings from MIC_SAL over the standard ones, e.g.
/// `tail=0.1,tailMs=20,cycles=40,hop=256,harm=30,maxHz=8000,res=2,win=1`.
final SalienceSettings benchAnalysis = () {
  final tokens = (Platform.environment['MIC_SAL'] ?? 'standard').split(',');
  final d =
      MicResponse.values.asNameMap()[Platform.environment['MIC_RESPONSE'] ?? '']?.analysis ?? SalienceSettings.standard;
  final v = <String, double>{};
  for (final kv in tokens) {
    final p = kv.split('=');
    if (p.length == 2) v[p[0].trim()] = double.parse(p[1]);
  }
  return SalienceSettings(
    hop: v['hop']?.round() ?? d.hop,
    resolutions: v['res']?.round() ?? d.resolutions,
    harmonics: v['harm']?.round() ?? d.harmonics,
    maxHz: v['maxHz'] ?? d.maxHz,
    cycles: v['cycles'] ?? d.cycles,
    tail: v['tail'] ?? d.tail,
    tailMs: v['tailMs'] ?? d.tailMs,
    optimalWindow: v['win'] == null ? d.optimalWindow : v['win'] != 0,
  );
}();

/// A detection matches a labelled note of its pitch within this distance.
const matchWindow = 0.05;

/// The app expects a note from just before its onset until its offset (tempo mode).
const expectLead = 0.03;

bool _accepted(DetectedNote d) => d.pitch != null && d.certainty == InputCertainty.certain;

/// Runs the detector over [samples] as the app feeds it: 10 ms blocks, the
/// expected set refreshed before each block from [expectedAt].
({List<(double, int, double)> accepted, int wrongs, int unjudged, List<double> wrongAt}) _detect(
  Float32List samples,
  int rate,
  Set<int> Function(double t) expectedAt, {
  Float32List? reference,
  void Function(String)? log,
}) {
  final d = NoteDetector(sampleRate: rate, tuning: benchTuning, analysis: benchAnalysis, mpeModel: benchMpe);
  final out = <(double, int, double)>[];
  var wrongs = 0, unjudged = 0;
  final wrongAt = <double>[];
  final block = rate ~/ 100;
  try {
    for (var i = 0; i < samples.length; i += block) {
      final end = math.min(samples.length, i + block);
      d.setExpected(expectedAt(end / rate));
      final ref = reference == null ? null : Float32List.sublistView(reference, i, end);
      for (final n in d.process(Float32List.sublistView(samples, i, end), reference: ref)) {
        if (_accepted(n)) {
          out.add((n.sample / rate, n.pitch!, end / rate));
        } else if (n.certainty == InputCertainty.ambiguous) {
          unjudged++;
        } else {
          wrongs++;
          wrongAt.add(n.sample / rate);
          log?.call('wrong      ${n.pitch ?? 'onset'} @${(n.sample / rate).toStringAsFixed(3)} ${n.certainty.name}');
        }
      }
    }
  } finally {
    d.dispose();
  }
  return (accepted: out, wrongs: wrongs, unjudged: unjudged, wrongAt: wrongAt);
}

List<double> _onsets(Float32List samples, int rate) {
  final o = OnsetDetector(sampleRate: rate);
  try {
    return [for (final x in o.push(samples)) x.sample / rate];
  } finally {
    o.dispose();
  }
}

/// Constant label offset that best lines labels up with detected onsets
/// (MAPS warns some Disklavier files are shifted).
double _alignment(List<LabelNote> labels, List<double> onsets) {
  if (onsets.isEmpty || labels.isEmpty) return 0;
  int score(double shift) {
    var n = 0;
    for (final l in labels) {
      if (_nearest(onsets, l.onset + shift).abs() <= 0.025) n++;
    }
    return n;
  }

  var best = 0.0, bestScore = score(0);
  for (var ms = -300; ms <= 300; ms += 5) {
    final s = score(ms / 1000);
    if (s > bestScore) {
      best = ms / 1000;
      bestScore = s;
    }
  }
  final diffs = [
    for (final l in labels)
      if (_nearest(onsets, l.onset + best).abs() <= 0.025) _nearest(onsets, l.onset + best) + best,
  ]..sort();
  return diffs.isEmpty ? 0 : diffs[diffs.length ~/ 2];
}

/// Signed distance from [t] to the nearest value of sorted [xs].
double _nearest(List<double> xs, double t) {
  var lo = 0, hi = xs.length - 1;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (xs[mid] < t) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  var best = xs[lo] - t;
  if (lo > 0 && (t - xs[lo - 1]).abs() < best.abs()) best = xs[lo - 1] - t;
  return best;
}

Set<int> Function(double) _sounding(List<LabelNote> notes, int Function(int i)? pitchOf) {
  return (t) => {
    for (var i = 0; i < notes.length; i++)
      if (notes[i].onset - expectLead <= t && t < notes[i].offset) pitchOf == null ? notes[i].pitch : pitchOf(i),
  };
}

/// Scores one MAPS recording, labels aligned to its onsets first.
({BenchCounts counts, double shift}) benchItem(MapsItem item) {
  final wav = readWavMono(item.wav);
  final raw = readLabels(item.labels);
  final shift = _alignment(raw, _onsets(wav.samples, wav.sampleRate));
  final labels = [for (final l in raw) LabelNote(l.onset + shift, l.offset + shift, l.pitch)];
  final verbose = Platform.environment['MIC_BENCH_LOG'] == '1';
  return (
    counts: benchAudio(
      wav.samples,
      wav.sampleRate,
      labels,
      log: verbose ? (m) => stdout.writeln('${item.name} $m') : null,
    ),
    shift: shift,
  );
}

/// Scores the detector on [samples] against [labels]: right notes expected
/// (recall, extras) and, in a second pass, near-miss wrong notes expected
/// (false accepts).
///
/// [reference] is what the app played, as the detector gets it in the app.
BenchCounts benchAudio(
  Float32List samples,
  int rate,
  List<LabelNote> labels, {
  Float32List? reference,
  void Function(String)? log,
}) {
  final onsets = _onsets(samples, rate);
  final c = BenchCounts()
    ..files = 1
    ..notes = labels.length;

  final clock = Stopwatch()..start();
  final pass = _detect(samples, rate, _sounding(labels, null), reference: reference, log: log);
  c.cpuSeconds = clock.elapsedMicroseconds / 1e6;
  c.audioSeconds = samples.length / rate;
  final found = pass.accepted;
  c.wrongs = pass.wrongs;
  c.unjudged = pass.unjudged;
  final used = List.filled(found.length, false);
  for (final l in labels) {
    var best = -1;
    for (var j = 0; j < found.length; j++) {
      if (used[j] || found[j].$2 != l.pitch) continue;
      final e = (found[j].$1 - l.onset).abs();
      if (e <= matchWindow && (best < 0 || e < (found[best].$1 - l.onset).abs())) best = j;
    }
    if (best >= 0) {
      used[best] = true;
      c.hits++;
      c.absError += (found[best].$1 - l.onset).abs();
      final delay = math.max(0.0, found[best].$3 - l.onset);
      c.latencySum += delay;
      c.latencyBins[math.min(30, (delay * 100).floor())]++;
    } else if (onsets.isEmpty || _nearest(onsets, l.onset).abs() > matchWindow) {
      c.noOnset++;
      log?.call('no onset   ${l.pitch} @${l.onset.toStringAsFixed(3)}');
    } else {
      c.notVerified++;
      log?.call('not verified ${l.pitch} @${l.onset.toStringAsFixed(3)}');
    }
  }
  c.extras = used.where((u) => !u).length;
  for (var j = 0; j < found.length; j++) {
    if (!used[j]) log?.call('extra      ${found[j].$2} @${found[j].$1.toStringAsFixed(3)}');
  }

  const steps = [1, -1, 12, -12];
  final decoy = <int, int>{};
  for (var i = 0; i < labels.length; i++) {
    final l = labels[i];
    final p = l.pitch + steps[i % steps.length];
    final clash = labels.any((o) => o.pitch == p && o.onset - 0.3 < l.offset && l.onset - 0.3 < o.offset);
    if (p >= 21 && p <= 108 && !clash) decoy[i] = p;
  }
  final wrong = _detect(samples, rate, (t) {
    return {
      for (final e in decoy.entries)
        if (labels[e.key].onset - expectLead <= t && t < labels[e.key].offset) e.value,
    };
  }, reference: reference);
  for (final e in decoy.entries) {
    c.decoys++;
    final at = labels[e.key].onset;
    if (wrong.wrongAt.any((w) => (w - at).abs() <= matchWindow)) c.decoysCaught++;
    if (wrong.accepted.any((w) => w.$2 == e.value && (w.$1 - at).abs() <= matchWindow)) {
      c.decoysAccepted++;
      log?.call(
        'accepted   ${e.value} for ${labels[e.key].pitch} (${e.value - labels[e.key].pitch > 0 ? '+' : ''}${e.value - labels[e.key].pitch})',
      );
    }
  }
  return c;
}

/// The app's output as a phone mic hears it: small-speaker bass cut, 3 ms of
/// flight and a few early room reflections.
Float32List phoneSpeaker(Float32List x, int rate) {
  final out = Float32List(x.length);
  final a = math.exp(-2 * math.pi * 300 / rate);
  var hp1 = 0.0, hp2 = 0.0, prev1 = 0.0, prev2 = 0.0;
  final hp = Float32List(x.length);
  for (var i = 0; i < x.length; i++) {
    hp1 = a * (hp1 + x[i] - prev1);
    prev1 = x[i];
    hp2 = a * (hp2 + hp1 - prev2);
    prev2 = hp1;
    hp[i] = hp2;
  }
  const taps = [(0.003, 0.7), (0.009, 0.25), (0.017, 0.15), (0.029, 0.1)];
  for (final (delay, gain) in taps) {
    final d = (delay * rate).round();
    for (var i = d; i < x.length; i++) {
      out[i] += gain * hp[i - d];
    }
  }
  return out;
}

Float32List? _appLoop;

/// What the app plays in the benchmark's own-sound runs, looped: a low
/// accompaniment and a metronome, rendered once per isolate.
Future<Float32List> appLoop(int rate) async {
  final cached = _appLoop;
  if (cached != null) return cached;
  final e = AudioEngine.offline();
  try {
    await e.synth.loadSoundFontFile('../../app/assets/sounds/piano.sf3');
    const seconds = 12.0;
    const pattern = [
      [36, 43, 48, 43],
      [33, 40, 45, 40],
      [29, 36, 41, 36],
      [31, 38, 43, 38],
    ];
    for (var bar = 0; bar < 4; bar++) {
      for (var i = 0; i < 4; i++) {
        final t = bar * 3.0 + i * 0.75;
        final f = (t * e.sampleRate).round();
        e.synth.frames
          ..scheduleNoteOn(pattern[bar][i], 70, f)
          ..scheduleNoteOff(pattern[bar][i], f + (0.7 * e.sampleRate).round());
      }
    }
    for (var t = 0.0; t < seconds; t += 0.75) {
      e.synth.clickAtFrame((t * e.sampleRate).round(), accent: t % 3.0 == 0);
    }
    final st = e.render((seconds * e.sampleRate).round());
    final mono = Float32List.fromList([for (var i = 0; i < st.length ~/ 2; i++) 0.5 * (st[2 * i] + st[2 * i + 1])]);
    if (e.sampleRate == rate) return _appLoop = mono;
    final out = Float32List((mono.length * rate / e.sampleRate).floor());
    for (var i = 0; i < out.length; i++) {
      final x = i * e.sampleRate / rate;
      final k = x.floor();
      final f = x - k;
      out[i] = k + 1 < mono.length ? (1 - f) * mono[k] + f * mono[k + 1] : mono[k];
    }
    return _appLoop = out;
  } finally {
    await e.dispose();
  }
}

/// [item] with the app playing over it through a phone speaker.
Future<({BenchCounts counts, double shift})> benchItemWithApp(MapsItem item) async {
  final wav = readWavMono(item.wav);
  final raw = readLabels(item.labels);
  final shift = _alignment(raw, _onsets(wav.samples, wav.sampleRate));
  final labels = [for (final l in raw) LabelNote(l.onset + shift, l.offset + shift, l.pitch)];
  final loop = await appLoop(wav.sampleRate);
  final played = Float32List(wav.samples.length);
  for (var i = 0; i < played.length; i++) {
    played[i] = loop[i % loop.length];
  }
  final heard = phoneSpeaker(played, wav.sampleRate);
  final mic = Float32List.fromList([for (var i = 0; i < heard.length; i++) wav.samples[i] + heard[i]]);
  return (counts: benchAudio(mic, wav.sampleRate, labels, reference: played), shift: shift);
}
