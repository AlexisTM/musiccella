import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:practice_engine/practice_engine.dart';

import 'keyboard.dart' show noteLabel;

/// A soprano recorder lying mouthpiece left, showing the holes to cover for [pitch]; [next] is ghosted beside it.
class RecorderFingeringView extends StatelessWidget {
  const RecorderFingeringView({
    super.key,
    required this.pitch,
    this.next,
    this.matched = false,
    this.names = NoteNames.letters,
  });

  final int? pitch;
  final int? next;

  /// The note heard is the one asked for.
  final bool matched;
  final NoteNames names;

  static const _wood = Color(0xFFD9A86C);
  static const _woodDark = Color(0xFF9C6A35);
  static const _finger = Color(0xFF3D2A1C);
  static const _accent = Color(0xFF2BAE66);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = pitch == null ? null : RecorderFingering.of(pitch!);
    final upcoming = next == null || next == pitch ? null : RecorderFingering.of(next!);
    final label = pitch == null
        ? '–'
        : noteLabel(pitch!, names == NoteNames.off ? NoteNames.letters : names, octave: true);
    return Container(
      color: scheme.surfaceContainerLow,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Row(
        children: [
          SizedBox(
            width: 84,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('Play', style: theme.textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant)),
                FittedBox(
                  child: Text(
                    label,
                    key: const Key('recorderNote'),
                    style: theme.textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: matched ? _accent : scheme.onSurface,
                    ),
                  ),
                ),
                if (pitch != null && now == null)
                  Text('Out of range', style: theme.textTheme.labelSmall?.copyWith(color: scheme.error)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: CustomPaint(
              key: const Key('recorderFingering'),
              painter: _RecorderPainter(
                now: now,
                next: upcoming,
                matched: matched,
                ink: scheme.onSurfaceVariant,
                ghost: scheme.primary,
                text: theme.textTheme.labelMedium ?? const TextStyle(),
              ),
              size: Size.infinite,
            ),
          ),
        ],
      ),
    );
  }
}

class _RecorderPainter extends CustomPainter {
  _RecorderPainter({
    required this.now,
    required this.next,
    required this.matched,
    required this.ink,
    required this.ghost,
    required this.text,
  });

  final RecorderFingering? now;
  final RecorderFingering? next;
  final bool matched;
  final Color ink;
  final Color ghost;
  final TextStyle text;

  // Hole centres along the body, 0 at the mouthpiece end and 1 at the bell; 6 and 7 sit a little apart.
  static const _holeX = [0.34, 0.42, 0.50, 0.60, 0.68, 0.76, 0.85];

  @override
  void paint(Canvas canvas, Size size) {
    final thumbBox = math.min(size.height * 0.9, 64.0);
    final bodyLeft = thumbBox + 18;
    final bodyW = size.width - bodyLeft;
    if (bodyW < 80) return;
    final h = math.min(size.height * 0.42, bodyW * 0.11);
    final cy = size.height / 2;
    final body = Rect.fromLTWH(bodyLeft, cy - h / 2, bodyW, h);

    _drawBody(canvas, body);
    final r = h * 0.24;
    for (var i = 0; i < _holeX.length; i++) {
      final c = Offset(body.left + body.width * _holeX[i], cy);
      final pair = i >= 5;
      final state = now?.front[i];
      final ahead = next?.front[i];
      if (pair) {
        final small = c.translate(-r * 0.9, 0), big = c.translate(r * 0.55, 0);
        _hole(canvas, small, r * 0.55, _part(state, true), _part(ahead, true));
        _hole(canvas, big, r * 0.8, _part(state, false), _part(ahead, false));
      } else {
        _hole(canvas, c, r, state, ahead);
      }
      _label(canvas, '${i + 1}', Offset(c.dx, body.bottom + h * 0.32), h * 0.3);
    }
    if (now?.bellClosed ?? false) {
      final cap = Paint()..color = RecorderFingeringView._finger;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(body.right - 4, body.top - 2, 8, body.height + 4),
          const Radius.circular(3),
        ),
        cap,
      );
    }

    // The back of the recorder: the thumb hole, half covered for the pinch.
    final back = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(thumbBox / 2, cy), width: thumbBox, height: thumbBox),
      Radius.circular(thumbBox * 0.22),
    );
    canvas.drawRRect(back, Paint()..color = RecorderFingeringView._wood);
    canvas.drawRRect(
      back,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = RecorderFingeringView._woodDark,
    );
    _hole(canvas, back.center, thumbBox * 0.2, now?.thumb, next?.thumb);
    _label(canvas, 'Thumb', Offset(back.center.dx, back.bottom + h * 0.32), h * 0.3);
  }

  /// One of a double hole: the small one is covered for a half, both for a closed.
  static HoleState? _part(HoleState? s, bool small) => switch (s) {
    null => null,
    HoleState.closed => HoleState.closed,
    HoleState.half => small ? HoleState.closed : HoleState.open,
    HoleState.open => HoleState.open,
  };

  void _drawBody(Canvas canvas, Rect body) {
    final rr = RRect.fromRectAndCorners(
      body,
      topLeft: Radius.circular(body.height * 0.5),
      bottomLeft: Radius.circular(body.height * 0.5),
      topRight: Radius.circular(body.height * 0.2),
      bottomRight: Radius.circular(body.height * 0.2),
    );
    canvas.drawRRect(
      rr,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFEDC48F), RecorderFingeringView._wood, RecorderFingeringView._woodDark],
          stops: [0, 0.55, 1],
        ).createShader(body),
    );
    // Window and labium near the mouthpiece, and the joints of a three-piece body.
    final window = Rect.fromLTWH(
      body.left + body.width * 0.12,
      body.top + body.height * 0.22,
      body.height * 0.5,
      body.height * 0.3,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(window, const Radius.circular(2)),
      Paint()..color = const Color(0xFF3A2414),
    );
    final joint = Paint()
      ..color = RecorderFingeringView._woodDark
      ..strokeWidth = 2;
    for (final x in [0.27, 0.80]) {
      final jx = body.left + body.width * x;
      canvas.drawLine(Offset(jx, body.top + 1), Offset(jx, body.bottom - 1), joint);
    }
  }

  void _hole(Canvas canvas, Offset c, double r, HoleState? s, HoleState? ahead) {
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF4A3020));
    canvas.drawCircle(c, r * 0.86, Paint()..color = const Color(0xFFF5E6D0));
    if (s == HoleState.closed) {
      canvas.drawCircle(
        c,
        r * 0.86,
        Paint()..color = matched ? RecorderFingeringView._accent : RecorderFingeringView._finger,
      );
    } else if (s == HoleState.half) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r * 0.86),
        math.pi / 2,
        math.pi,
        true,
        Paint()..color = matched ? RecorderFingeringView._accent : RecorderFingeringView._finger,
      );
    }
    if (ahead != null && ahead != s && ahead != HoleState.open) {
      canvas.drawCircle(
        c,
        r * 1.25,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.5, r * 0.18)
          ..color = ghost.withValues(alpha: 0.75),
      );
    }
  }

  void _label(Canvas canvas, String words, Offset at, double size) {
    final tp = TextPainter(
      text: TextSpan(
        text: words,
        style: text.copyWith(color: ink, fontSize: size.clamp(10, 14), fontWeight: FontWeight.w600),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at - Offset(tp.width / 2, 0));
  }

  @override
  bool shouldRepaint(_RecorderPainter old) =>
      old.now != now ||
      old.next != next ||
      old.matched != matched ||
      old.ink != ink ||
      old.ghost != ghost ||
      old.text != text;
}
