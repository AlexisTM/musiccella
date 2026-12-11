import 'package:flutter/material.dart';

import '../theme.dart';

/// Deviation within which a note counts as in tune.
const inTuneCents = 5.0;

/// Deviation beyond which the meter turns red.
const farOffCents = 25.0;

/// Judged on whole cents, as displayed.
bool isInTune(double cents) => cents.round().abs() <= inTuneCents;

/// Green in tune, amber close, red far off.
Color tuneColour(double cents) => isInTune(cents)
    ? FeedbackColours.good
    : cents.abs() <= farOffCents
    ? FeedbackColours.early
    : FeedbackColours.wrong;

/// A row of bars from -50 to +50 cents with a needle that glides to each new
/// reading, so a turning pin shows as smooth movement. The bars from the
/// centre to the needle light up; the green zone in the middle is where to
/// aim. No reading: all dim, no needle.
class TunerMeter extends StatelessWidget {
  const TunerMeter({super.key, required this.cents, this.bars = defaultBars}) : assert(bars >= 3 && bars % 2 == 1);

  /// Signed deviation in cents, null when nothing is heard.
  final double? cents;
  final int bars;

  static const defaultBars = 21;

  static Key barKey(int i) => ValueKey('tunerBar$i');

  static const needleKey = ValueKey('tunerNeedle');

  /// Long enough to blend readings that arrive every 40 ms into one movement.
  static const glide = Duration(milliseconds: 90);

  @override
  Widget build(BuildContext context) {
    final heard = cents?.clamp(-50.0, 50.0);
    // Remount after silence so the first reading lands directly instead of gliding up from 0.
    return TweenAnimationBuilder<double>(
      key: ValueKey(heard == null),
      tween: Tween(end: heard ?? 0),
      duration: glide,
      curve: Curves.easeOut,
      builder: (context, v, _) => _draw(context, heard == null ? null : v),
    );
  }

  Widget _draw(BuildContext context, double? c) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final mid = bars ~/ 2;
    final step = 50 / mid;
    final lit = c == null ? null : tuneColour(c);

    bool on(double v) {
      if (c == null) return false;
      if (isInTune(c)) return v.abs() <= inTuneCents;
      return c > 0 ? v >= 0 && v <= c + step / 2 : v <= 0 && v >= c - step / 2;
    }

    final label = theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant);
    return Semantics(
      label: c == null
          ? 'No note heard'
          : isInTune(c)
          ? 'In tune'
          : '${c.round().abs()} cents ${c > 0 ? 'sharp' : 'flat'}',
      excludeSemantics: true,
      child: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                Row(
                  children: [
                    for (var i = 0; i < bars; i++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: FractionallySizedBox(
                            heightFactor: i == mid ? 1 : 0.45 + 0.4 * (1 - (i - mid).abs() / mid),
                            child: DecoratedBox(
                              key: barKey(i),
                              decoration: BoxDecoration(
                                color: on((i - mid) * step)
                                    ? lit
                                    : ((i - mid) * step).abs() <= inTuneCents
                                    ? FeedbackColours.good.withValues(alpha: i == mid ? 0.45 : 0.25)
                                    : scheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                if (c != null)
                  Align(
                    alignment: Alignment(c / 50 * (bars - 1) / bars, 0),
                    child: Container(
                      key: needleKey,
                      width: 6,
                      decoration: BoxDecoration(
                        color: scheme.onSurface,
                        borderRadius: BorderRadius.circular(3),
                        boxShadow: [BoxShadow(color: lit!.withValues(alpha: 0.8), blurRadius: 6)],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: Text('-50', style: label)),
              Text('0', style: label),
              Expanded(
                child: Text('+50', style: label, textAlign: TextAlign.end),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
