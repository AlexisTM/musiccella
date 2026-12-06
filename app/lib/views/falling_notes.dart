import 'package:flutter/material.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:score_model/score_model.dart';

/// What the falling view and the keys need about one note.
class FallingNote {
  const FallingNote(this.event, this.startSeconds, this.endSeconds, this.played);
  final NoteEvent event;
  final double startSeconds;
  final double endSeconds;

  /// Belongs to a role the user plays (accompaniment is drawn fainter).
  final bool played;
}

class FallingNotesModel {
  FallingNotesModel(Score score, {required PartId part, required Set<RoleId> played, Set<RoleId>? shown})
    : tempo = score.tempoMap {
    final out = <FallingNote>[];
    for (final p in score.parts) {
      if (p.id != part) continue;
      for (final n in p.notes) {
        if (shown != null && !shown.contains(n.role)) continue;
        out.add(FallingNote(n, tempo.secondsAt(n.start), tempo.secondsAt(n.end), played.contains(n.role)));
      }
    }
    out.sort((a, b) => a.startSeconds.compareTo(b.startSeconds));
    notes = out;
    var longest = 0.0;
    for (final n in out) {
      final d = n.endSeconds - n.startSeconds;
      if (d > longest) longest = d;
    }
    _longest = longest;
  }

  final TempoMap tempo;
  late final List<FallingNote> notes;
  late final double _longest;

  /// Notes overlapping [from]..[to] seconds.
  Iterable<FallingNote> window(double from, double to) sync* {
    var lo = 0, hi = notes.length;
    final earliest = from - _longest;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (notes[mid].startSeconds < earliest) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    for (var i = lo; i < notes.length && notes[i].startSeconds <= to; i++) {
      if (notes[i].endSeconds >= from) yield notes[i];
    }
  }
}

class FallingNotesPainter extends CustomPainter {
  FallingNotesPainter({
    required this.model,
    required this.layout,
    required this.position,
    required this.roleColour,
    this.secondsVisible = 3.0,
    this.noteColours = const {},
    this.appPlays = const {},
    this.hidden = false,
    required this.background,
    required this.guide,
  }) : super(repaint: position);

  final FallingNotesModel model;
  final KeyboardLayout layout;
  final ValueNotifier<double> position;
  final Color Function(RoleId) roleColour;
  final double secondsVisible;
  final Map<NoteEventId, Color> noteColours;
  final Set<NoteEventId> appPlays;
  final bool hidden;
  final Color background;
  final Color guide;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    final guidePaint = Paint()
      ..color = guide
      ..strokeWidth = 1;
    for (final k in layout.keys) {
      if (k.pitch % 12 == 0 || k.pitch % 12 == 5) {
        final x = k.left * size.width;
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), guidePaint);
      }
    }
    if (hidden) return;
    final now = model.tempo.secondsAt(position.value);
    final pxPerSecond = size.height / secondsVisible;
    final radius = Radius.circular(layout.whiteKeyWidth * size.width * 0.18);
    final fill = Paint();
    final arrow = Paint()..style = PaintingStyle.fill;
    for (final n in model.window(now, now + secondsVisible)) {
      final slot = layout.slotOf(n.event)!;
      final bottom = size.height - (n.startSeconds - now) * pxPerSecond;
      final top = size.height - (n.endSeconds - now) * pxPerSecond;
      final w = slot.width * size.width;
      final inset = w * 0.08;
      // A small gap at the top keeps repeated notes on one key apart.
      final gap = ((bottom - top) * 0.12).clamp(0.0, 6.0);
      final rect = Rect.fromLTRB(slot.left * size.width + inset, top + gap, slot.left * size.width + w - inset, bottom);
      var colour = noteColours[n.event.id] ?? roleColour(n.event.role);
      if (!n.played) colour = colour.withValues(alpha: 0.35);
      if (slot.raised) colour = Color.lerp(colour, Colors.black, 0.18)!;
      fill.color = colour;
      canvas.drawRRect(RRect.fromRectAndRadius(rect, radius), fill);
      if (slot.overflow != 0 || appPlays.contains(n.event.id)) {
        arrow.color = colour.computeLuminance() > 0.5 ? Colors.black54 : Colors.white70;
        final cx = rect.center.dx, cy = rect.bottom - 10;
        final dir = slot.overflow == 0 ? 0 : slot.overflow.toDouble();
        final path = dir == 0
            ? (Path()..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: 3)))
            : (Path()
                ..moveTo(cx + dir * 6, cy)
                ..lineTo(cx - dir * 3, cy - 5)
                ..lineTo(cx - dir * 3, cy + 5)
                ..close());
        canvas.drawPath(path, arrow);
      }
    }
  }

  @override
  bool shouldRepaint(FallingNotesPainter old) =>
      old.model != model ||
      old.layout != layout ||
      old.noteColours != noteColours ||
      old.hidden != hidden ||
      old.secondsVisible != secondsVisible ||
      old.background != background;
}

class FallingNotesView extends StatelessWidget {
  const FallingNotesView({
    super.key,
    required this.model,
    required this.layout,
    required this.position,
    required this.roleColour,
    this.noteColours = const {},
    this.appPlays = const {},
    this.hidden = false,
  });

  final FallingNotesModel model;
  final KeyboardLayout layout;
  final ValueNotifier<double> position;
  final Color Function(RoleId) roleColour;
  final Map<NoteEventId, Color> noteColours;
  final Set<NoteEventId> appPlays;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: CustomPaint(
        painter: FallingNotesPainter(
          model: model,
          layout: layout,
          position: position,
          roleColour: roleColour,
          noteColours: noteColours,
          appPlays: appPlays,
          hidden: hidden,
          background: scheme.surfaceContainerLowest,
          guide: scheme.outlineVariant.withValues(alpha: 0.5),
        ),
        size: Size.infinite,
      ),
    );
  }
}
