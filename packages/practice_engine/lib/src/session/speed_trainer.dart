import 'dart:math' as math;

/// Where a [SpeedTrainer] stands: the tempo it set and its streaks there.
class TrainerState {
  const TrainerState(this.scale, {this.clean = 0, this.poor = 0});

  final double scale;

  /// Clean loop passes in a row.
  final int clean;

  /// Poor loop passes in a row.
  final int poor;

  @override
  bool operator ==(Object other) =>
      other is TrainerState && other.scale == scale && other.clean == clean && other.poor == poor;

  @override
  int get hashCode => Object.hash(scale, clean, poor);

  @override
  String toString() => 'TrainerState($scale clean: $clean poor: $poor)';
}

/// Speeds an A-B loop up as passes come out clean, from [start] towards
/// [target], and slows it back down after poor passes.
class SpeedTrainer {
  const SpeedTrainer({
    this.start = 0.6,
    this.target = 1.0,
    this.step = 0.05,
    this.cleanLoopsPerStep = 2,
    this.poorLoopsPerStep = 2,
    this.cleanAccuracy = 0.9,
  });

  final double start;
  final double target;

  /// Tempo change per step, as a share of the written tempo.
  final double step;

  /// Clean passes in a row before the tempo goes up one step.
  final int cleanLoopsPerStep;

  /// Poor passes in a row before the tempo goes down one step.
  final int poorLoopsPerStep;

  /// Accuracy (0..1) a pass needs to count as clean.
  final double cleanAccuracy;

  /// The state after one loop pass played with [accuracy] (0..1).
  TrainerState next(TrainerState s, double accuracy) {
    // Rounded so repeated steps land on 0.7 rather than 0.7000000000000001.
    double snap(double v) => (v * 1e6).round() / 1e6;
    if (accuracy >= cleanAccuracy) {
      final clean = s.clean + 1;
      if (clean < cleanLoopsPerStep) return TrainerState(s.scale, clean: clean);
      return TrainerState(snap(math.max(s.scale, math.min(target, s.scale + step))));
    }
    final poor = s.poor + 1;
    if (poor < poorLoopsPerStep) return TrainerState(s.scale, poor: poor);
    return TrainerState(snap(math.min(s.scale, math.max(start, s.scale - step))));
  }
}
