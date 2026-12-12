import 'dart:math' as math;
import 'dart:typed_data';

/// Lifts a quiet microphone to the levels the detectors were tuned on: studio
/// recordings, where a phone's unprocessed input sits 20 to 30 dB lower.
///
/// The gain follows the room's noise floor slowly enough that no detector reads
/// it as a strike, and comes down at once when a loud note would clip.
class InputGain {
  InputGain({
    required this.sampleRate,
    this.targetFloorDb = -66,
    this.maxDb = 30,
    this.slewDbPerSecond = 1,
    this.floorRiseDbPerSecond = 2.5,
    this.ceiling = 0.9,
    this.peakReleaseDbPerSecond = 3,
    this.settle = const Duration(milliseconds: 300),
  }) : _frame = math.max(1, sampleRate ~/ 50);

  final int sampleRate;

  /// Where the gain puts the quietest the room gets.
  final double targetFloorDb;
  final double maxDb;
  final double slewDbPerSecond;

  /// How fast the floor estimate climbs when every frame is louder than it.
  final double floorRiseDbPerSecond;

  /// Peak the gained signal is kept under.
  final double ceiling;
  final double peakReleaseDbPerSecond;

  /// Audio at the start, before anyone plays, where the gain jumps straight to its target.
  final Duration settle;

  /// Stops following the room, for a measurement that needs one fixed gain.
  bool hold = false;

  /// The player's own gain in dB, in place of following the room; null follows it.
  double? get manualDb => _manualDb;
  set manualDb(double? db) {
    _manualDb = db?.clamp(0.0, maxDb);
    if (_manualDb case final m?) _db = m;
  }

  double? _manualDb;

  final int _frame;
  double _acc = 0;
  int _count = 0;
  double _peak = 0;
  double? _floorDb;
  double _peakDb = -120;
  double _db = 0;
  int _seen = 0;

  double get db => _db;
  double get linear => math.pow(10, _db / 20).toDouble();

  /// Measures [samples] as captured, then scales them in place.
  void process(Float32List samples) {
    final g = linear;
    for (var i = 0; i < samples.length; i++) {
      final x = samples[i];
      _acc += x * x;
      final a = x.abs();
      if (a > _peak) _peak = a;
      if (++_count == _frame) _endFrame();
      samples[i] = x * g;
    }
  }

  void _endFrame() {
    final frameDb = 10 * math.log(_acc / _count + 1e-12) / math.ln10;
    final peakDb = 20 * math.log(_peak + 1e-12) / math.ln10;
    _acc = 0;
    _count = 0;
    _peak = 0;
    _seen += _frame;
    final perFrame = _frame / sampleRate;
    final floor = _floorDb;
    _floorDb = floor == null || frameDb < floor ? frameDb : floor + floorRiseDbPerSecond * perFrame;
    _peakDb = math.max(peakDb, _peakDb - peakReleaseDbPerSecond * perFrame);
    if (hold || _manualDb != null) return;
    final ceilingDb = 20 * math.log(ceiling) / math.ln10;
    final want = math.min(targetFloorDb - _floorDb!, ceilingDb - _peakDb).clamp(0.0, maxDb);
    final settling = _seen <= settle.inMicroseconds * sampleRate / 1e6;
    if (settling || want < _db) {
      // Down at once: a clipped strike is worse than a slow climb back.
      _db = want;
    } else {
      _db = math.min(want, _db + slewDbPerSecond * perFrame);
    }
  }
}
