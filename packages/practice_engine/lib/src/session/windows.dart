import 'package:score_model/score_model.dart';

/// Tempo-mode timing windows around an expected onset.
class TimingWindows {
  const TimingWindows(this.perfect, this.outer);

  /// Within this offset the onset is `perfect`.
  final Duration perfect;

  /// Beyond this offset the input cannot pair with the note.
  final Duration outer;

  /// Windows grow with the real length of a quarter (so with slower tempo),
  /// and widen for estimated pitch and for untimestamped events.
  factory TimingWindows.forSource(Duration quarter, InputCapabilities caps) {
    final q = quarter.inMicroseconds / 1000.0;
    var perfect = (q * 0.1).clamp(35.0, 100.0);
    var outer = (q * 0.3).clamp(100.0, 300.0);
    if (caps.pitch == PitchAccuracy.estimated) {
      perfect *= 1.5;
      outer *= 1.5;
    }
    if (!caps.timestamped) {
      perfect += 40;
      outer += 40;
    }
    return TimingWindows(
      Duration(microseconds: (perfect * 1000).round()),
      Duration(microseconds: (outer * 1000).round()),
    );
  }
}
