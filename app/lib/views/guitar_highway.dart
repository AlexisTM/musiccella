import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:score_model/score_model.dart';

import 'falling_notes.dart';
import 'fretboard_view.dart';

/// Beat times in seconds, downbeats marked, for the lines that scroll down the highway.
class HighwayBeats {
  HighwayBeats(Score score) {
    final tempo = score.tempoMap;
    final out = <(double, bool)>[];
    for (final b in score.beats()) {
      out.add((tempo.secondsAt(b.at), b.downbeat));
    }
    beats = out;
  }

  late final List<(double, bool)> beats;

  int firstAfter(double t) {
    var lo = 0, hi = beats.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      beats[mid].$1 < t ? lo = mid + 1 : hi = mid;
    }
    return lo;
  }
}

class GuitarHighwayPainter extends CustomPainter {
  GuitarHighwayPainter({
    required this.model,
    required this.layout,
    required this.position,
    required this.beats,
    required this.threeD,
    required this.background,
    this.noteColours = const {},
    this.appPlays = const {},
    this.hidden = false,
    this.font,
  }) : super(repaint: position);

  final String? font;
  final FallingNotesModel model;
  final FretboardLayout layout;
  final ValueNotifier<double> position;
  final HighwayBeats? beats;
  final bool threeD;
  final Color background;
  final Map<NoteEventId, Color> noteColours;
  final Set<NoteEventId> appPlays;
  final bool hidden;

  double get secondsVisible => threeD ? 3.2 : 2.6;

  // Far edge at a third of the near width.
  static const _depth = 2.2;
  static const _past = 0.06;

  final _paint = Paint();
  final _path = Path();
  final _text = <int, TextPainter>{};
  final _letters = <int, TextPainter>{};
  final _groups = <int, List<_Gem>>{};
  final _gems = <_Gem>[];
  final _open = <_Gem>[];

  late Rect _r;
  late double _vy;

  Offset _p(double x01, double z) {
    final x = _r.left + x01 * _r.width;
    if (!threeD) return Offset(x, _r.bottom - z * _r.height);
    final s = 1 / (1 + _depth * z);
    final cx = _r.center.dx;
    return Offset(cx + (x - cx) * s, _vy + (_r.bottom - _vy) * s);
  }

  void _quad(double x0, double x1, double z0, double z1) {
    final a = _p(x0, z0), b = _p(x1, z0), c = _p(x1, z1), d = _p(x0, z1);
    _path
      ..reset()
      ..moveTo(a.dx, a.dy)
      ..lineTo(b.dx, b.dy)
      ..lineTo(c.dx, c.dy)
      ..lineTo(d.dx, d.dy)
      ..close();
  }

  TextPainter _number(int fret, double size) {
    final key = fret * 1000 + size.round();
    return _text[key] ??= TextPainter(
      text: TextSpan(
        text: '$fret',
        style: TextStyle(
          fontFamily: font,
          fontSize: size.roundToDouble(),
          fontWeight: FontWeight.w800,
          color: Colors.white,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
  }

  TextPainter _letter(int s, double size) {
    final key = s * 1000 + size.round();
    return _letters[key] ??= TextPainter(
      text: TextSpan(
        text: layout.tuning.label(s),
        style: TextStyle(
          fontFamily: font,
          fontSize: size.roundToDouble(),
          fontWeight: FontWeight.w800,
          color: Colors.white,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, _paint..color = background);
    _r = Rect.fromLTRB(neckInset, 6, size.width - neckInset, size.height - 8);
    if (_r.width <= 0 || _r.height <= 0) return;
    final s1 = 1 / (1 + _depth);
    _vy = (_r.top - _r.bottom * s1) / (1 - s1);

    _board(canvas);
    final now = model.tempo.secondsAt(position.value);
    _beatLines(canvas, now);
    if (!hidden) {
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(0, _p(0, 1).dy, size.width, size.height));
      _notes(canvas, now);
      canvas.restore();
    }
    _hitLine(canvas);
  }

  void _board(Canvas canvas) {
    _quad(0, 1, 0, 1);
    final near = _p(0, 0).dy, far = _p(0, 1).dy;
    _paint.shader = LinearGradient(
      begin: Alignment.bottomCenter,
      end: Alignment.topCenter,
      colors: const [NeckLook.woodNear, NeckLook.woodFar],
    ).createShader(Rect.fromLTRB(_r.left, far, _r.right, near));
    canvas.drawPath(_path, _paint);
    _paint.shader = null;

    final open = layout.cells.first;
    _quad(open.left, open.right, 0, 1);
    canvas.drawPath(_path, _paint..color = Colors.white.withValues(alpha: 0.05));
    for (final c in layout.cells.skip(1)) {
      if (FretboardLayout.inlays.contains(c.fret) || FretboardLayout.doubleInlays.contains(c.fret)) {
        _quad(c.left, c.right, 0, 1);
        canvas.drawPath(_path, _paint..color = NeckLook.inlay.withValues(alpha: 0.05));
      }
    }
    _paint.strokeWidth = 1.5;
    for (final c in layout.cells) {
      final a = _p(c.right, 0), b = _p(c.right, 1);
      _paint.color = c.fret == 0 ? NeckLook.bone.withValues(alpha: 0.8) : NeckLook.fretWire.withValues(alpha: 0.35);
      _paint.strokeWidth = c.fret == 0 ? 3 : 1.5;
      canvas.drawLine(a, b, _paint);
    }
    if (threeD) {
      // Mist at the far end so notes fade in rather than pop.
      final far = _p(0, 1).dy, mid = _p(0, 0.55).dy;
      _paint.shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [background, background.withValues(alpha: 0)],
      ).createShader(Rect.fromLTRB(_r.left, far - 1, _r.right, mid));
      canvas.drawRect(Rect.fromLTRB(0, 0, _r.right + neckInset, mid), _paint);
      _paint.shader = null;
    }
  }

  void _beatLines(Canvas canvas, double now) {
    final beats = this.beats;
    if (beats == null) return;
    final vis = secondsVisible;
    for (var i = beats.firstAfter(now); i < beats.beats.length; i++) {
      final (t, down) = beats.beats[i];
      final z = (t - now) / vis;
      if (z > 1) break;
      final a = _p(0, z), b = _p(1, z);
      _paint
        ..color = Colors.white.withValues(alpha: down ? 0.22 : 0.08)
        ..strokeWidth = down ? 2 : 1;
      canvas.drawLine(a, b, _paint);
    }
  }

  void _notes(Canvas canvas, double now) {
    final vis = secondsVisible;
    _gems.clear();
    _open.clear();
    _groups.clear();
    for (final n in model.window(now - vis * _past, now + vis)) {
      final p = placeOf(n.event, layout.tuning);
      if (p == null) continue;
      final g = _Gem(n, p.stringNumber, p.fret);
      if (p.fret == 0) {
        _open.add(g);
      } else {
        _gems.add(g);
        // Notes in one column at one moment share a gem, split by string.
        final key = layout.cells.indexOf(layout.cell(p.fret)) * 100000 + (n.startSeconds * 40).round();
        (_groups[key] ??= []).add(g);
      }
    }
    for (final group in _groups.values) {
      group.sort((a, b) => b.string.compareTo(a.string));
      for (var i = 0; i < group.length; i++) {
        group[i]
          ..slot = i
          ..slots = group.length;
      }
    }
    for (var i = 0; i < _open.length; i++) {
      var k = 0;
      for (var j = 0; j < i; j++) {
        if ((_open[j].note.startSeconds - _open[i].note.startSeconds).abs() < 0.03) k++;
      }
      _open[i].slot = k;
    }

    // Far to near, so a closer note covers a farther one.
    _gems.sort((a, b) => b.note.startSeconds.compareTo(a.note.startSeconds));
    _open.sort((a, b) => b.note.startSeconds.compareTo(a.note.startSeconds));

    final gemDz = threeD ? 0.055 : (28 / _r.height).clamp(0.04, 0.12);
    for (final g in _gems) {
      _tail(canvas, g, now, vis, gemDz);
    }
    for (final g in _open) {
      _openTail(canvas, g, now, vis);
    }
    for (final g in _open) {
      _openBar(canvas, g, now, vis, gemDz);
    }
    for (final g in _gems) {
      _gem(canvas, g, now, vis, gemDz);
    }
  }

  Color _colourOf(_Gem g) {
    final judged = noteColours[g.note.event.id];
    var c = stringColour(g.string);
    if (judged != null) c = Color.lerp(c, judged, 0.7)!;
    if (!g.note.played) c = Color.lerp(c, Colors.grey, 0.5)!.withValues(alpha: 0.4);
    return c;
  }

  double _fade(double z) => z >= 0 ? 1 : (1 + z / _past).clamp(0.0, 1.0);

  void _tail(Canvas canvas, _Gem g, double now, double vis, double gemDz) {
    final z0 = math.max(0.0, (g.note.startSeconds - now) / vis + gemDz * 0.5);
    final z1 = math.min(1.0, (g.note.endSeconds - now) / vis);
    if (z1 <= z0) return;
    final c = layout.cell(g.fret);
    final slotW = c.width / g.slots;
    final cx = c.left + slotW * (g.slot + 0.5);
    final w = math.min(slotW * 0.34, c.width * 0.18);
    final sounding = g.note.startSeconds <= now && g.note.endSeconds > now;
    _quad(cx - w / 2, cx + w / 2, z0, z1);
    _paint.color = _colourOf(g).withValues(alpha: sounding ? 0.95 : 0.55);
    canvas.drawPath(_path, _paint);
    if (sounding) {
      _quad(cx - w, cx + w, z0, z1);
      canvas.drawPath(_path, _paint..color = _colourOf(g).withValues(alpha: 0.18));
    }
  }

  void _openTail(Canvas canvas, _Gem g, double now, double vis) {
    final z0 = math.max(0.0, (g.note.startSeconds - now) / vis);
    final z1 = math.min(1.0, (g.note.endSeconds - now) / vis);
    if (z1 <= z0) return;
    final c = layout.cells.first;
    final slotW = c.width / 6;
    final cx = c.left + slotW * (6 - g.string + 0.5);
    _quad(cx - slotW * 0.3, cx + slotW * 0.3, z0, z1);
    final sounding = g.note.startSeconds <= now && g.note.endSeconds > now;
    canvas.drawPath(_path, _paint..color = _colourOf(g).withValues(alpha: sounding ? 0.95 : 0.55));
  }

  void _openBar(Canvas canvas, _Gem g, double now, double vis, double gemDz) {
    final z = (g.note.startSeconds - now) / vis + g.slot * gemDz * 0.5;
    final a = _fade(z);
    if (a <= 0 || z > 1) return;
    final colour = _colourOf(g);
    final thick = gemDz * 0.42;
    _quad(0.004, 0.996, z, z + thick);
    canvas.drawPath(_path, _paint..color = colour.withValues(alpha: colour.a * a));
    _quad(0.004, 0.996, z + thick * 0.55, z + thick);
    canvas.drawPath(_path, _paint..color = Colors.white.withValues(alpha: 0.22 * a));
    final o = layout.cells.first;
    final lp = _p(o.centre, z + thick / 2);
    final h = (_p(0, z).dy - _p(0, z + thick).dy).abs();
    if (h >= 9) {
      final t = _letter(g.string, math.min(h * 0.85, 15));
      t.paint(canvas, lp - Offset(t.width / 2, t.height / 2));
    }
  }

  void _gem(Canvas canvas, _Gem g, double now, double vis, double gemDz) {
    final z = (g.note.startSeconds - now) / vis;
    final a = _fade(z);
    if (a <= 0 || z > 1) return;
    final c = layout.cell(g.fret);
    final inset = c.width * 0.07;
    final segW = (c.width - 2 * inset) / g.slots;
    final x0 = c.left + inset + segW * g.slot, x1 = x0 + segW;
    final nearL = _p(x0, z), nearR = _p(x1, z);
    final rect = Rect.fromLTRB(nearL.dx, _p(x0, z + gemDz).dy, nearR.dx, nearL.dy);
    final first = g.slot == 0, last = g.slot == g.slots - 1;
    final rad = Radius.circular(math.min(rect.height, rect.width) * 0.3);
    final rr = RRect.fromRectAndCorners(
      rect,
      topLeft: first ? rad : Radius.zero,
      bottomLeft: first ? rad : Radius.zero,
      topRight: last ? rad : Radius.zero,
      bottomRight: last ? rad : Radius.zero,
    );
    final colour = _colourOf(g);
    _paint.color = Colors.black.withValues(alpha: 0.35 * a);
    canvas.drawRRect(rr.shift(const Offset(0, 2)), _paint);
    _paint.color = colour.withValues(alpha: colour.a * a);
    canvas.drawRRect(rr, _paint);
    _paint.color = Colors.white.withValues(alpha: 0.25 * a);
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTRB(rect.left + 2, rect.top + 2, rect.right - 2, rect.top + rect.height * 0.42),
        topLeft: first ? rad : Radius.zero,
        topRight: last ? rad : Radius.zero,
      ),
      _paint,
    );
    if (appPlays.contains(g.note.event.id)) {
      _paint.color = Colors.white.withValues(alpha: 0.85 * a);
      canvas.drawCircle(Offset(rect.right - 5, rect.top + 5), 2.5, _paint);
    }
    // One number for the whole chord gem, on its middle segment.
    if (g.slot == g.slots ~/ 2) {
      final full = _p(c.right - inset, z).dx - _p(c.left + inset, z).dx;
      final size = math.min(rect.height * 0.66, full * 0.42);
      if (size >= 8) {
        final t = _number(g.fret, size);
        final cx = (_p(c.left + inset, z).dx + _p(c.right - inset, z).dx) / 2;
        t.paint(canvas, Offset(cx - t.width / 2, rect.center.dy - t.height / 2));
      }
    }
  }

  void _hitLine(Canvas canvas) {
    final a = _p(0, 0), b = _p(1, 0);
    final glow = Rect.fromLTRB(a.dx, a.dy - 26, b.dx, a.dy);
    _paint.shader = LinearGradient(
      begin: Alignment.bottomCenter,
      end: Alignment.topCenter,
      colors: [const Color(0xFF3D7DF5).withValues(alpha: 0.38), const Color(0xFF3D7DF5).withValues(alpha: 0)],
    ).createShader(glow);
    canvas.drawRect(glow, _paint);
    _paint.shader = null;
    _paint
      ..color = const Color(0xFF8FB4FF)
      ..strokeWidth = 3;
    canvas.drawLine(a, b, _paint);
  }

  @override
  bool shouldRepaint(GuitarHighwayPainter old) =>
      old.model != model ||
      old.layout != layout ||
      old.threeD != threeD ||
      old.noteColours != noteColours ||
      old.appPlays != appPlays ||
      old.hidden != hidden ||
      old.background != background ||
      old.beats != beats;
}

class _Gem {
  _Gem(this.note, this.string, this.fret);
  final FallingNote note;
  final int string;
  final int fret;
  int slot = 0;
  int slots = 1;
}

/// Notes coming down the neck toward the fret to press, in perspective or flat,
/// with a tail as long as each note is held. Columns match the [FretboardView] below.
class GuitarHighwayView extends StatelessWidget {
  const GuitarHighwayView({
    super.key,
    required this.model,
    required this.layout,
    required this.position,
    this.beats,
    this.threeD = true,
    this.noteColours = const {},
    this.appPlays = const {},
    this.hidden = false,
  });

  final FallingNotesModel model;
  final FretboardLayout layout;
  final ValueNotifier<double> position;
  final HighwayBeats? beats;
  final bool threeD;
  final Map<NoteEventId, Color> noteColours;
  final Set<NoteEventId> appPlays;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: CustomPaint(
        painter: GuitarHighwayPainter(
          model: model,
          layout: layout,
          position: position,
          beats: beats,
          threeD: threeD,
          background: scheme.surfaceContainerLowest,
          noteColours: noteColours,
          appPlays: appPlays,
          hidden: hidden,
          font: Theme.of(context).textTheme.bodyMedium?.fontFamily,
        ),
        size: Size.infinite,
      ),
    );
  }
}

/// Fret numbers under the highway when the neck is hidden, on the same columns.
class FretRuler extends StatelessWidget {
  const FretRuler({super.key, required this.layout});
  final FretboardLayout layout;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return SizedBox(
      height: 24,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: neckInset),
        child: LayoutBuilder(
          builder: (context, box) => Stack(
            children: [
              for (final c in layout.cells)
                Positioned(
                  left: c.left * box.maxWidth,
                  width: c.width * box.maxWidth,
                  top: 0,
                  bottom: 0,
                  child: Center(child: Text(c.fret == 0 ? 'open' : '${c.fret}', style: style)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
