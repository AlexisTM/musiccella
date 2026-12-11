import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A circle that fills with [value] and shows it as a percentage.
class ProgressRing extends StatelessWidget {
  const ProgressRing({super.key, required this.value, required this.colour, this.size = 72});
  final double value;
  final Color colour;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox.square(
      dimension: size,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.clamp(0, 1)),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => CustomPaint(
          painter: _RingPainter(v, colour, colour.withValues(alpha: 0.18), size * 0.11),
          child: Padding(
            padding: EdgeInsets.all(size * 0.16),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${v >= 1 ? 100 : math.min((v * 100).round(), 99)}%',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: colour),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value, this.colour, this.track, this.width);
  final double value;
  final Color colour;
  final Color track;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(width / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, paint..color = track);
    if (value > 0) canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * value, false, paint..color = colour);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value || old.colour != colour || old.track != track;
}
