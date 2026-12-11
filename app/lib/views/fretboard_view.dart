import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:score_model/score_model.dart';

import 'falling_notes.dart';
import 'keyboard.dart' show KeyHighlights;

/// Colours of strings 1 (high e) to 6 (low E), shared by every guitar view.
const guitarStringColours = [
  Color(0xFFE5484D),
  Color(0xFFF0B429),
  Color(0xFF3D7DF5),
  Color(0xFFF08A24),
  Color(0xFF2BAE66),
  Color(0xFF1FA39A),
];

Color stringColour(int stringNumber) => guitarStringColours[(stringNumber - 1) % guitarStringColours.length];

/// Side room both the highway and the neck leave, so their fret columns line up.
const neckInset = 16.0;

typedef FretPlace = ({int stringNumber, int fret});

/// Where [n] is played: its own position when it fits [tuning], else the lowest fret that reaches it.
FretPlace? placeOf(NoteEvent n, GuitarTuning tuning, {int maxFret = GuitarTuning.frets}) {
  final s = n.stringNumber, f = n.fret;
  if (s != null && f != null && s >= 1 && s <= tuning.strings && tuning.pitchAt(s, f) == n.pitch) {
    return (stringNumber: s, fret: f);
  }
  return placeOfPitch(n.pitch, tuning, maxFret: maxFret);
}

FretPlace? placeOfPitch(int pitch, GuitarTuning tuning, {int maxFret = GuitarTuning.frets}) {
  FretPlace? best;
  for (var s = 1; s <= tuning.strings; s++) {
    final f = pitch - tuning.openPitch(s);
    if (f < 0 || f > maxFret) continue;
    if (best == null || f < best.fret) best = (stringNumber: s, fret: f);
  }
  return best;
}

/// Shared wood, fret and string look of the neck, so both views feel like one instrument.
abstract final class NeckLook {
  static const woodNear = Color(0xFF3B2517);
  static const woodFar = Color(0xFF22140C);
  static const bone = Color(0xFFEDE3CF);
  static const fretWire = Color(0xFFB9B4AC);
  static const inlay = Color(0xFFE9DCC6);
  static const plain = Color(0xFFDCE0E6);
  static const wound = Color(0xFFD2A46C);
  static const gauges = [1.2, 1.6, 2.0, 2.5, 3.0, 3.5];
}

class FretboardPainter extends CustomPainter {
  FretboardPainter({
    required this.layout,
    required this.pressed,
    this.model,
    this.position,
    this.highlights,
    this.hidden = false,
    this.secondsAhead = 1.4,
    required this.labelColour,
    this.font,
  }) : super(repaint: Listenable.merge([?position, ?highlights, pressed]));

  final FretboardLayout layout;
  final FallingNotesModel? model;
  final ValueNotifier<double>? position;
  final ValueNotifier<KeyHighlights>? highlights;

  /// Positions under a finger right now.
  final ValueNotifier<Set<FretPlace>> pressed;
  final bool hidden;
  final double secondsAhead;
  final Color labelColour;
  final String? font;

  static const _topPad = 8.0, _bottomPad = 18.0;

  final _text = <String, TextPainter>{};
  final _paint = Paint();
  final _stroke = Paint()..style = PaintingStyle.stroke;
  final _now = <FretPlace, Color>{};
  final _next = <FretPlace, Color>{};

  TextPainter _label(String s, double size, Color colour, {FontWeight weight = FontWeight.w700}) {
    final key = '$s|${size.round()}|${colour.toARGB32()}|${weight.value}';
    return _text[key] ??= TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontFamily: font,
          fontSize: size.roundToDouble(),
          color: colour,
          fontWeight: weight,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
  }

  static Rect neckRect(Size size) =>
      Rect.fromLTRB(neckInset, _topPad, size.width - neckInset, size.height - _bottomPad);

  @override
  void paint(Canvas canvas, Size size) {
    final r = neckRect(size);
    if (r.width <= 0 || r.height <= 0) return;
    double x(double v) => r.left + v * r.width;
    double yOf(int s) => r.top + layout.stringY(s) * r.height;
    final gap = r.height / layout.strings;
    final nut = layout.cells.first;

    _paint.shader = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [NeckLook.woodNear, NeckLook.woodFar],
    ).createShader(r);
    canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(6)), _paint);
    _paint.shader = null;

    // Headstock side of the nut is a touch lighter, so open strings read as a separate place.
    _paint.color = Colors.white.withValues(alpha: 0.05);
    canvas.drawRect(Rect.fromLTRB(r.left, r.top, x(nut.right), r.bottom), _paint);

    for (final c in layout.cells.skip(1)) {
      final cx = x(c.centre);
      if (FretboardLayout.doubleInlays.contains(c.fret)) {
        _paint.color = NeckLook.inlay.withValues(alpha: 0.75);
        canvas.drawCircle(Offset(cx, r.top + r.height * 0.3), math.min(5, c.width * r.width * 0.12), _paint);
        canvas.drawCircle(Offset(cx, r.top + r.height * 0.7), math.min(5, c.width * r.width * 0.12), _paint);
      } else if (FretboardLayout.inlays.contains(c.fret)) {
        _paint.color = NeckLook.inlay.withValues(alpha: 0.75);
        canvas.drawCircle(Offset(cx, r.center.dy), math.min(5.5, c.width * r.width * 0.13), _paint);
      }
      // Fret wire with a highlight edge.
      _paint.color = Colors.black.withValues(alpha: 0.35);
      canvas.drawRect(Rect.fromLTWH(x(c.right) - 1, r.top, 3.5, r.height), _paint);
      _paint.color = NeckLook.fretWire;
      canvas.drawRect(Rect.fromLTWH(x(c.right) - 1.5, r.top, 2.5, r.height), _paint);
      if (c.fret == layout.firstFret ||
          FretboardLayout.inlays.contains(c.fret) ||
          FretboardLayout.doubleInlays.contains(c.fret)) {
        final t = _label('${c.fret}', 11, labelColour, weight: FontWeight.w600);
        t.paint(canvas, Offset(cx - t.width / 2, r.bottom + 4));
      }
    }
    _paint.color = NeckLook.bone;
    canvas.drawRect(Rect.fromLTWH(x(nut.right) - 3, r.top, 6, r.height), _paint);
    if (layout.firstFret > 1) {
      final t = _label('…', 12, labelColour);
      t.paint(canvas, Offset(x(nut.right) + 4, r.bottom + 2));
    }

    _collect();

    for (var s = 1; s <= layout.strings; s++) {
      final y = yOf(s);
      final g = NeckLook.gauges[(s - 1).clamp(0, NeckLook.gauges.length - 1)];
      final openLit = _now[(stringNumber: s, fret: 0)];
      _paint.color = Colors.black.withValues(alpha: 0.4);
      canvas.drawRect(Rect.fromLTRB(r.left, y - g / 2 + 1.5, r.right, y + g / 2 + 1.5), _paint);
      _paint.color = openLit ?? (s >= 4 ? NeckLook.wound : NeckLook.plain);
      final lit = openLit != null ? 1.6 : 1.0;
      canvas.drawRect(Rect.fromLTRB(r.left, y - g * lit / 2, r.right, y + g * lit / 2), _paint);
      final t = _label(layout.tuning.label(s), math.min(13, gap * 0.62), stringColour(s));
      final box = Rect.fromCenter(center: Offset(r.left + 12, y), width: t.width + 8, height: t.height + 5);
      _paint.color = Colors.black.withValues(alpha: 0.55);
      canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(5)), _paint);
      t.paint(canvas, box.center - Offset(t.width / 2, t.height / 2));
    }

    final radius = math.min(gap * 0.44, 15.0);
    for (final MapEntry(key: p, value: colour) in _next.entries) {
      if (_now.containsKey(p)) continue;
      final c = _centre(p, r, yOf);
      _stroke
        ..color = colour
        ..strokeWidth = 2.5;
      canvas.drawCircle(c, radius - 1, _stroke);
    }
    for (final MapEntry(key: p, value: colour) in _now.entries) {
      final c = _centre(p, r, yOf);
      _paint.color = Colors.black.withValues(alpha: 0.35);
      canvas.drawCircle(c.translate(0, 1.5), radius + 1, _paint);
      _paint.color = colour;
      canvas.drawCircle(c, radius + 1, _paint);
      final t = _label('${p.fret}', radius * 1.15, Colors.white);
      t.paint(canvas, c - Offset(t.width / 2, t.height / 2));
    }
    for (final p in pressed.value) {
      final c = _centre(p, r, yOf);
      _paint.color = Colors.white.withValues(alpha: 0.9);
      canvas.drawCircle(c, radius * 0.9, _paint);
      _stroke
        ..color = stringColour(p.stringNumber)
        ..strokeWidth = 3;
      canvas.drawCircle(c, radius * 0.9, _stroke);
    }
  }

  Offset _centre(FretPlace p, Rect r, double Function(int) yOf) {
    final c = layout.cell(p.fret);
    final x = p.fret == 0 ? c.left + c.width * 0.62 : c.centre;
    return Offset(r.left + x * r.width, yOf(p.stringNumber));
  }

  void _collect() {
    _now.clear();
    _next.clear();
    if (hidden) return;
    final h = highlights?.value;
    final model = this.model, position = this.position;
    if (model != null && position != null) {
      final now = model.tempo.secondsAt(position.value);
      double? nextStart;
      for (final n in model.window(now - 0.05, now + secondsAhead)) {
        if (!n.played) continue;
        final p = placeOf(n.event, layout.tuning);
        if (p == null) continue;
        final sounding = n.startSeconds <= now + 0.06 && n.endSeconds > now;
        final waitedFor = h != null && h.expected.containsKey(n.event.pitch) && n.startSeconds <= now + 0.3;
        if (sounding || waitedFor) {
          _now[p] = stringColour(p.stringNumber);
        } else if (n.startSeconds > now) {
          nextStart ??= n.startSeconds;
          if (n.startSeconds - nextStart < 0.05) _next[p] = stringColour(p.stringNumber);
        }
      }
    } else if (h != null) {
      for (final pitch in h.expected.keys) {
        final p = placeOfPitch(pitch, layout.tuning);
        if (p != null) _now[p] = stringColour(p.stringNumber);
      }
    }
    if (h != null) {
      for (final MapEntry(key: pitch, value: colour) in h.flash.entries) {
        final p = placeOfPitch(pitch, layout.tuning);
        if (p != null) _now[p] = colour;
      }
    }
  }

  @override
  bool shouldRepaint(FretboardPainter old) =>
      old.layout != layout || old.model != model || old.hidden != hidden || old.labelColour != labelColour;
}

/// The guitar neck under the highway: where to press now and next, and touch to hear a note.
class FretboardView extends StatefulWidget {
  const FretboardView({
    super.key,
    required this.layout,
    this.model,
    this.position,
    this.highlights,
    this.hidden = false,
    this.onNote,
    this.letRing = false,
  });

  final FretboardLayout layout;
  final FallingNotesModel? model;
  final ValueNotifier<double>? position;
  final ValueNotifier<KeyHighlights>? highlights;
  final bool hidden;
  final void Function(int pitch, bool down)? onNote;

  /// A released string keeps ringing until it is played again, as on a real guitar.
  final bool letRing;

  @override
  State<FretboardView> createState() => _FretboardViewState();
}

class _FretboardViewState extends State<FretboardView> {
  final _pressed = ValueNotifier<Set<FretPlace>>(const {});
  final _fingers = <int, FretPlace>{};
  // String to the pitch it is sounding, so a new note on a string stops the old one.
  final _ringing = <int, int>{};
  final _owner = <int, int>{};

  @override
  void dispose() {
    for (final pitch in _ringing.values) {
      widget.onNote?.call(pitch, false);
    }
    _pressed.dispose();
    super.dispose();
  }

  FretPlace? _at(Offset local, Size size) {
    final r = FretboardPainter.neckRect(size);
    final hit = widget.layout.hit((local.dx - r.left) / r.width, ((local.dy - r.top) / r.height).clamp(0.0, 0.999));
    return hit == null ? null : (stringNumber: hit.stringNumber, fret: hit.fret);
  }

  void _down(int pointer, Offset local, Size size) {
    final p = _at(local, size);
    if (p == null) return;
    _fingers[pointer] = p;
    final pitch = widget.layout.tuning.pitchAt(p.stringNumber, p.fret);
    final old = _ringing.remove(p.stringNumber);
    if (old != null) widget.onNote?.call(old, false);
    _ringing[p.stringNumber] = pitch;
    _owner[p.stringNumber] = pointer;
    widget.onNote?.call(pitch, true);
    _pressed.value = {..._fingers.values};
  }

  void _up(int pointer) {
    final p = _fingers.remove(pointer);
    if (p == null) return;
    _pressed.value = {..._fingers.values};
    if (widget.letRing) return;
    // Another finger may have taken this string since; its note keeps sounding.
    if (_owner[p.stringNumber] != pointer) return;
    _owner.remove(p.stringNumber);
    final pitch = _ringing.remove(p.stringNumber);
    if (pitch != null) widget.onNote?.call(pitch, false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final paint = RepaintBoundary(
      child: CustomPaint(
        painter: FretboardPainter(
          layout: widget.layout,
          model: widget.model,
          position: widget.position,
          highlights: widget.highlights,
          pressed: _pressed,
          hidden: widget.hidden,
          labelColour: scheme.onSurfaceVariant,
          font: Theme.of(context).textTheme.bodyMedium?.fontFamily,
        ),
        size: Size.infinite,
      ),
    );
    if (widget.onNote == null) return paint;
    return LayoutBuilder(
      builder: (context, box) => Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) => _down(e.pointer, e.localPosition, box.biggest),
        onPointerUp: (e) => _up(e.pointer),
        onPointerCancel: (e) => _up(e.pointer),
        child: paint,
      ),
    );
  }
}
