import 'dart:math' as math;
import 'dart:typed_data';

import 'package:score_model/score_model.dart';

import '../dsp/onset.dart';
import '../dsp/pitch_tracker.dart';
import 'note_detector.dart';

/// Note on/off tracking for monophonic instruments with a plain pitch tracker
/// (YIN or MPM): a pitch held for a few hops starts a note, losing it or moving
/// to another pitch ends it, and a fresh strike on the same pitch re-articulates.
class MonophonicNoteTracker {
  MonophonicNoteTracker({
    this.sampleRate = 48000,
    required this.range,
    this.stretchCentsPerOctave = 0,
    PitchAlgorithm algorithm = PitchAlgorithm.yin,
    this.hop = 512,
    this.holdHops = 3,
    this.minConfidence = 0.8,
  }) {
    final minHz = 0.9 * _hz(range.low);
    final maxHz = math.min(1.1 * _hz(range.high), sampleRate / 4.0);
    _tracker = PitchTracker(sampleRate: sampleRate, minHz: minHz, maxHz: maxHz, algorithm: algorithm);
    _frame = Float32List(_tracker.frameLength);
    _onsets = OnsetDetector(sampleRate: sampleRate);
  }

  final int sampleRate;
  final PitchRange range;
  final double stretchCentsPerOctave;
  final int hop;

  /// Hops a pitch must hold (or be gone) before a note starts (or ends).
  final int holdHops;
  final double minConfidence;

  late final PitchTracker _tracker;
  late final Float32List _frame;
  late final OnsetDetector _onsets;
  final List<int> _recentOnsets = [];
  final Float32List _hopBuf = Float32List(8192);
  int _hopFill = 0;
  int _fed = 0;
  double _floorDb = -90;
  int? _gateOpenedAt;

  int? _current;
  int _currentStart = 0;
  int? _cand;
  int _candCount = 0;
  int _candSince = 0;
  int _lostCount = 0;
  int _lostAt = 0;
  int _lastVelocity = 80;

  double _hz(int pitch) => 440.0 * math.pow(2, (pitch - 69) / 12 * (1200 + stretchCentsPerOctave) / 1200);

  int? get sounding => _current;

  List<DetectedNote> process(Float32List samples) {
    final out = <DetectedNote>[];
    for (final o in _onsets.push(samples)) {
      _recentOnsets.add(o.sample);
    }
    var i = 0;
    while (i < samples.length) {
      final n = math.min(hop - _hopFill, samples.length - i);
      _hopBuf.setRange(_hopFill, _hopFill + n, samples, i);
      _hopFill += n;
      i += n;
      if (_hopFill == hop) {
        _hopFill = 0;
        _frame.setRange(0, _frame.length - hop, _frame, hop);
        _frame.setRange(_frame.length - hop, _frame.length, _hopBuf);
        final hopStart = _fed;
        _fed += hop;
        _step(hopStart, out);
      }
    }
    _recentOnsets.removeWhere((s) => s < _fed - 2 * _frame.length);
    return out;
  }

  void _step(int hopStart, List<DetectedNote> out) {
    var energy = 0.0;
    for (var k = _frame.length - hop; k < _frame.length; k++) {
      energy += _frame[k] * _frame[k];
    }
    final db = 10 * math.log(energy / hop + 1e-12) / math.ln10;
    _floorDb = db < _floorDb ? db : _floorDb + 0.02;
    final gated = db > math.max(-55.0, _floorDb + 12);
    if (gated) {
      _gateOpenedAt ??= hopStart;
    } else {
      _gateOpenedAt = null;
    }

    int? q;
    if (gated) {
      final e = _tracker.estimate(_frame);
      if (e != null && e.confidence >= minConfidence) {
        final m = e.midi(stretchCentsPerOctave: stretchCentsPerOctave);
        final r = m.round();
        if ((m - r).abs() <= 0.45 && range.contains(r)) q = r;
      }
    }
    final velocity = (20 + (db + 60) / 60 * 107).round().clamp(1, 127);

    if (q != null) {
      if (q == _cand) {
        _candCount++;
      } else {
        _cand = q;
        _candCount = 1;
        _candSince = hopStart;
      }
      _lostCount = 0;
    } else {
      _cand = null;
      _candCount = 0;
      if (_current != null) {
        if (_lostCount == 0) _lostAt = hopStart;
        _lostCount++;
        if (_lostCount >= holdHops) {
          out.add(_note(_current!, _lostAt, on: false));
          _current = null;
        }
      }
    }

    final cand = _cand;
    if (cand != null && _candCount >= holdHops && cand != _current) {
      final start = _startOf(_candSince);
      if (_current != null) out.add(_note(_current!, start, on: false));
      _lastVelocity = velocity;
      out.add(_note(cand, start, on: true));
      _current = cand;
      _currentStart = start;
    } else if (q != null && q == _current) {
      final minGap = (0.08 * sampleRate).round();
      for (final o in _recentOnsets) {
        if (o > _currentStart + minGap && o <= hopStart + hop) {
          _lastVelocity = velocity;
          out.add(_note(q, o, on: false));
          out.add(_note(q, o, on: true));
          _currentStart = o;
        }
      }
    }
  }

  int _startOf(int since) {
    final windowStart = since + hop - _frame.length;
    int? best;
    for (final o in _recentOnsets) {
      if (o >= windowStart && o <= since + hop && o > _currentStart) best = o;
    }
    if (best != null) return best;
    final guess = since + hop - _frame.length ~/ 2;
    final opened = _gateOpenedAt;
    return opened != null && opened > guess ? opened : math.max(guess, 0);
  }

  DetectedNote _note(int pitch, int sample, {required bool on}) =>
      DetectedNote(sample: sample, pitch: pitch, certainty: InputCertainty.certain, velocity: _lastVelocity, on: on);

  void dispose() {
    _tracker.dispose();
    _onsets.dispose();
  }
}
