import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:score_model/score_model.dart';

import 'engraving.dart';
import 'layout_types.dart';
import 'smufl.dart';
import 'staff_layout.dart';

/// Font family of the bundled Bravura font as registered by Flutter.
const bravuraFontFamily = 'packages/notation_render/Bravura';

@immutable
class StaffPalette {
  const StaffPalette({
    required this.background,
    required this.ink,
    required this.lines,
    required this.muted,
    required this.faint,
    required this.playhead,
    this.font,
  });

  final Color background;
  final Color ink;
  final Color lines;

  /// Notes the app plays for the user.
  final Color muted;

  /// Measure numbers.
  final Color faint;
  final Color playhead;

  /// Font family of lyrics; null for the platform default.
  final String? font;

  static const light = StaffPalette(
    background: Color(0xFFFFFFFF),
    ink: Color(0xFF141414),
    lines: Color(0xFF5F5F5F),
    muted: Color(0xFFB3B3B3),
    faint: Color(0xFF8A8A8A),
    playhead: Color(0xFF2F80ED),
  );

  static const dark = StaffPalette(
    background: Color(0xFF16181B),
    ink: Color(0xFFECECEC),
    lines: Color(0xFF9A9A9A),
    muted: Color(0xFF5D6166),
    faint: Color(0xFF8C9196),
    playhead: Color(0xFF5AA9FF),
  );

  factory StaffPalette.fromTheme(ThemeData theme) {
    final base = theme.brightness == Brightness.dark ? dark : light;
    return base.copyWith(
      background: theme.colorScheme.surface,
      ink: theme.colorScheme.onSurface,
      playhead: theme.colorScheme.primary,
      font: theme.textTheme.bodyMedium?.fontFamily,
    );
  }

  StaffPalette copyWith({
    Color? background,
    Color? ink,
    Color? lines,
    Color? muted,
    Color? faint,
    Color? playhead,
    String? font,
  }) => StaffPalette(
    background: background ?? this.background,
    ink: ink ?? this.ink,
    lines: lines ?? this.lines,
    muted: muted ?? this.muted,
    faint: faint ?? this.faint,
    playhead: playhead ?? this.playhead,
    font: font ?? this.font,
  );

  @override
  bool operator ==(Object other) =>
      other is StaffPalette &&
      other.background == background &&
      other.ink == ink &&
      other.lines == lines &&
      other.muted == muted &&
      other.faint == faint &&
      other.playhead == playhead &&
      other.font == font;

  @override
  int get hashCode => Object.hash(background, ink, lines, muted, faint, playhead, font);
}

/// Laid-out glyph paragraphs keyed by code point, size and colour.
abstract final class _Glyphs {
  static final _cache = <(int, int, int), ui.Paragraph>{};

  static ui.Paragraph of(Glyph g, double fontSize, Color colour) {
    final key = (g.codepoint, (fontSize * 16).round(), colour.toARGB32());
    final hit = _cache[key];
    if (hit != null) return hit;
    if (_cache.length > 4000) _cache.clear();
    final b = ui.ParagraphBuilder(ui.ParagraphStyle(fontFamily: bravuraFontFamily, fontSize: fontSize))
      ..pushStyle(ui.TextStyle(color: colour, fontFamily: bravuraFontFamily, fontSize: fontSize))
      ..addText(g.char);
    final p = b.build()..layout(ui.ParagraphConstraints(width: fontSize * 8));
    return _cache[key] = p;
  }
}

/// Laid-out lyric syllables keyed by text, size, colour and weight.
abstract final class _Words {
  static final _cache = <(String, int, int, bool, String?), ui.Paragraph>{};

  static ui.Paragraph of(String text, double fontSize, Color colour, {required bool bold, String? font}) {
    final key = (text, (fontSize * 16).round(), colour.toARGB32(), bold, font);
    final hit = _cache[key];
    if (hit != null) return hit;
    if (_cache.length > 4000) _cache.clear();
    final style = ui.TextStyle(
      color: colour,
      fontSize: fontSize,
      fontFamily: font,
      fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
    );
    final b = ui.ParagraphBuilder(ui.ParagraphStyle(fontSize: fontSize))
      ..pushStyle(style)
      ..addText(text);
    final p = b.build()..layout(const ui.ParagraphConstraints(width: double.infinity));
    return _cache[key] = p;
  }
}

/// Per lyric list: next syllable on the same staff, and a running max of the
/// tick each syllable's drawing reaches, to skip the ones left of the view.
final class _LyricIndex {
  _LyricIndex(List<PlacedLyric> lyrics)
    : next = Int32List(lyrics.length)..fillRange(0, lyrics.length, -1),
      reach = Float64List(lyrics.length) {
    final last = <int, int>{};
    for (var i = lyrics.length - 1; i >= 0; i--) {
      final l = lyrics[i];
      next[i] = last[l.staff] ?? -1;
      last[l.staff] = i;
      if (l.dx.abs() > maxDx) maxDx = l.dx.abs();
    }
    var m = double.negativeInfinity;
    for (var i = 0; i < lyrics.length; i++) {
      final n = next[i];
      final t = (n < 0 ? lyrics[i].tick : lyrics[n].tick).toDouble();
      if (t > m) m = t;
      reach[i] = m;
    }
  }

  static final _byList = Expando<_LyricIndex>();

  static _LyricIndex of(List<PlacedLyric> lyrics) => _byList[lyrics] ??= _LyricIndex(lyrics);

  final Int32List next;
  final Float64List reach;
  double maxDx = 0;

  int firstReaching(double tick) {
    var lo = 0, hi = reach.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (reach[mid] < tick) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }
}

/// Paints the visible window of a [StaffLayout] under a fixed playhead.
/// Repaints from [position] (fractional performance tick) without rebuilds.
class StaffPainter extends CustomPainter {
  StaffPainter({
    required this.layout,
    required this.position,
    this.playheadFraction = 0.25,
    this.noteColours = const {},
    this.roleColour,
    this.hideNotes = false,
    this.appPlays = const {},
    this.palette = StaffPalette.light,
  }) : super(repaint: position);

  final StaffLayout layout;
  final ValueListenable<double> position;
  final double playheadFraction;

  /// Feedback colours per performance event; they win over everything and
  /// reveal hidden notes.
  final Map<NoteEventId, Color> noteColours;
  final Color Function(RoleId)? roleColour;

  /// Hides note heads and everything attached to them (ear training).
  final bool hideNotes;

  /// Events the app plays, drawn muted.
  final Set<NoteEventId> appPlays;
  final StaffPalette palette;

  final _headStyle = <int, Color?>{};
  final _chordStyle = <int, (Color?, bool)>{};
  final _fill = Paint()..isAntiAlias = true;
  final _stroke = Paint()
    ..isAntiAlias = true
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.butt;

  Color? _headColour(int hi) => _headStyle.putIfAbsent(hi, () {
    final h = layout.engraving.heads[hi];
    final ev = h.event;
    final feedback = ev == null ? null : noteColours[ev];
    if (feedback != null) return feedback;
    if (hideNotes) return null;
    if (ev != null && appPlays.contains(ev)) return palette.muted;
    final rc = roleColour;
    if (rc != null && ev != null) return rc(h.role);
    return palette.ink;
  });

  /// Chord colour (null when hidden) and whether all its notes are muted.
  (Color?, bool) _chordColour(int ci) => _chordStyle.putIfAbsent(ci, () {
    final e = layout.engraving;
    final heads = e.chords[ci];
    var visible = !hideNotes;
    var muted = heads.isNotEmpty;
    RoleId? role;
    var sameRole = true;
    for (final hi in heads) {
      final h = e.heads[hi];
      final ev = h.event;
      if (ev != null && noteColours.containsKey(ev)) visible = true;
      if (ev == null || !appPlays.contains(ev)) muted = false;
      if (ev == null) {
        sameRole = false;
      } else if (role == null) {
        role = h.role;
      } else if (role != h.role) {
        sameRole = false;
      }
    }
    if (!visible) return (null, muted);
    if (muted) return (palette.muted, true);
    final rc = roleColour;
    if (rc != null && sameRole && role != null) return (rc(role), false);
    return (palette.ink, false);
  });

  Color? _colour(Item it) => switch (it.ink) {
    ItemInk.plain => palette.ink,
    ItemInk.faint => palette.faint,
    ItemInk.head => it.ref < 0 ? palette.ink : _headColour(it.ref),
    ItemInk.chord => it.ref < 0 ? palette.ink : _chordColour(it.ref).$1,
    ItemInk.chordMuted =>
      it.ref < 0
          ? palette.ink
          : switch (_chordColour(it.ref)) {
              (null, _) => null,
              (_, true) => palette.muted,
              _ => palette.ink,
            },
  };

  /// Canvas x of layout x 0, so that [position] sits under the playhead.
  double originX(double width) => width * playheadFraction - layout.xOfTick(position.value);

  @override
  void paint(Canvas canvas, Size size) {
    final e = layout.engraving;
    final sp = layout.staffSpace;
    final map = layout.tickMap;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    _fill.color = palette.background;
    _fill.shader = null;
    canvas.drawRect(Offset.zero & size, _fill);
    final top = size.height > layout.height ? (size.height - layout.height) / 2 : 0.0;
    canvas.translate(0, top);

    final playX = size.width * playheadFraction;
    final originX = this.originX(size.width);
    final endX = originX + map.tickToX(e.endTick) + e.endDx * sp;

    _staffLines(canvas, 0, endX.clamp(0.0, size.width));
    _tabLines(canvas, 0, endX.clamp(0.0, size.width));

    if (map.pixelsPerTick > 0) {
      final margin = (e.maxDx + 2) * sp;
      final tLo = map.xToTick(-originX - margin);
      final tHi = map.xToTick(size.width - originX + margin);
      for (var i = e.firstEndingAfter(tLo); i < e.items.length; i++) {
        final it = e.items[i];
        if (it.t0 > tHi) break;
        if (it.t1 < tLo && it.t0 < tLo) continue;
        _item(canvas, it, originX, map, sp);
      }
    }

    if (map.pixelsPerTick > 0 && e.lyrics.isNotEmpty) _lyrics(canvas, size, originX, map, sp);
    if (map.pixelsPerTick > 0 && e.tab != null) _frets(canvas, size, originX, map, sp);

    final headerIndex = layout.headerIndexAt(position.value);
    final hw = e.headers[headerIndex].width * sp;
    _fill.color = palette.background;
    canvas.drawRect(Rect.fromLTWH(0, -top, hw, size.height), _fill);
    _fill.shader = LinearGradient(colors: [palette.background, palette.background.withAlpha(0)])
        .createShader(Rect.fromLTWH(hw, 0, sp * 1.5, 1));
    canvas.drawRect(Rect.fromLTWH(hw, -top, sp * 1.5, size.height), _fill);
    _fill.shader = null;
    _staffLines(canvas, 0, hw);
    _tabLines(canvas, 0, hw);
    for (final it in e.headerItems[headerIndex]) {
      _item(canvas, it, 0, null, sp);
    }
    if (e.tab != null) _tabClef(canvas, e.tab!, sp);

    _stroke
      ..color = palette.playhead
      ..strokeWidth = (sp * 0.2).clamp(1.5, 4.0);
    canvas.drawLine(Offset(playX, -top), Offset(playX, size.height - top), _stroke);
    canvas.restore();
  }

  /// Syllables under their notes: sung ones in the playhead colour, hyphens and
  /// held lines up to the next syllable on the same staff.
  void _lyrics(Canvas canvas, Size size, double originX, TickMap map, double sp) {
    final lyrics = layout.engraving.lyrics;
    final now = position.value;
    final fontSize = (sp * 1.45).clamp(10.0, 26.0);
    final index = _LyricIndex.of(lyrics);
    final tLo = map.xToTick(-sp * 8 - originX - index.maxDx * sp);
    for (var i = index.firstReaching(tLo); i < lyrics.length; i++) {
      final l = lyrics[i];
      final x = originX + map.tickToX(l.tick) + l.dx * sp;
      if (x > size.width + sp * 8) break;
      final n = index.next[i];
      final next = n < 0 ? null : lyrics[n];
      final nextX = next == null ? null : originX + map.tickToX(next.tick) + next.dx * sp;
      if ((nextX ?? x) < -sp * 8) continue;
      final sungNow = l.tick <= now;
      final colour = sungNow ? palette.playhead : palette.ink;
      final text = _Words.of(l.text, fontSize, colour, bold: sungNow, font: palette.font);
      final left = x - text.maxIntrinsicWidth / 2;
      final y = l.y * sp;
      canvas.drawParagraph(text, Offset(left, y - text.alphabeticBaseline));
      final right = left + text.maxIntrinsicWidth;
      if (nextX == null) continue;
      final nextText = _Words.of(next!.text, fontSize, colour, bold: false, font: palette.font);
      final nextLeft = nextX - nextText.maxIntrinsicWidth / 2;
      if (l.hyphenAfter && nextLeft - right > fontSize * 0.5) {
        final hyphen = _Words.of('-', fontSize, colour, bold: false, font: palette.font);
        canvas.drawParagraph(
          hyphen,
          Offset((right + nextLeft - hyphen.maxIntrinsicWidth) / 2, y - hyphen.alphabeticBaseline),
        );
      } else if (l.extend && nextLeft - right > fontSize * 0.6) {
        _stroke
          ..color = colour
          ..strokeWidth = (sp * 0.12).clamp(1.0, 2.0);
        canvas.drawLine(Offset(right + 2, y), Offset(nextLeft - fontSize * 0.4, y), _stroke);
      }
    }
  }

  void _tabLines(Canvas canvas, double x0, double x1) {
    final tab = layout.engraving.tab;
    if (tab == null || x1 <= x0) return;
    final sp = layout.staffSpace;
    _stroke
      ..color = palette.lines
      ..strokeWidth = Smufl.staffLineThickness * sp;
    for (var s = 1; s <= tab.labels.length; s++) {
      final y = tab.lineY(s) * sp;
      canvas.drawLine(Offset(x0, y), Offset(x1, y), _stroke);
    }
  }

  double _fretSize(double sp) => (sp * 1.3).clamp(9.0, 28.0);

  /// A tall TAB in the clef column, the open-string letters just after it.
  void _tabClef(Canvas canvas, TabEngraving tab, double sp) {
    final span = tab.bottom - tab.top;
    final letterSize = (span / 3 * 0.92 * sp).clamp(7.0, 40.0);
    final cx = tab.clefX * sp;
    for (var i = 0; i < 3; i++) {
      final p = _Words.of('TAB'[i], letterSize, palette.ink, bold: true, font: palette.font);
      final cy = (tab.top + span * (i + 0.5) / 3) * sp;
      canvas.drawParagraph(p, Offset(cx - p.maxIntrinsicWidth / 2, cy - p.height / 2));
    }
    final labelSize = (_fretSize(sp) * 0.85).clamp(8.0, 22.0);
    final lx = cx + 1.7 * sp;
    for (var s = 1; s <= tab.labels.length; s++) {
      final p = _Words.of(tab.labels[s - 1], labelSize, palette.faint, bold: false, font: palette.font);
      final cy = tab.lineY(s) * sp;
      final w = p.maxIntrinsicWidth;
      _fill.color = palette.background;
      canvas.drawRect(Rect.fromCenter(center: Offset(lx, cy), width: w + sp * 0.3, height: labelSize * 0.95), _fill);
      canvas.drawParagraph(p, Offset(lx - w / 2, cy - p.height / 2));
    }
  }

  /// Fret numbers on their string lines, each knocking the line out behind it.
  void _frets(Canvas canvas, Size size, double originX, TickMap map, double sp) {
    final tab = layout.engraving.tab!;
    final margin = 4 * sp;
    final tLo = map.xToTick(-originX - margin);
    final tHi = map.xToTick(size.width - originX + margin);
    final full = _fretSize(sp);
    for (var i = tab.firstAtOrAfter(tLo); i < tab.frets.length; i++) {
      final f = tab.frets[i];
      if (f.tick > tHi) break;
      final colour = _headColour(f.head);
      if (colour == null) continue;
      final fontSize = f.grace ? full * 0.72 : full;
      final p = _Words.of(f.text, fontSize, colour, bold: true, font: palette.font);
      final cx = originX + map.tickToX(f.tick) + f.dx * sp;
      final cy = tab.lineY(f.stringNumber) * sp;
      final w = p.maxIntrinsicWidth;
      _fill.color = palette.background;
      canvas.drawRect(Rect.fromCenter(center: Offset(cx, cy), width: w + sp * 0.3, height: fontSize * 0.95), _fill);
      canvas.drawParagraph(p, Offset(cx - w / 2, cy - p.height / 2));
    }
  }

  void _staffLines(Canvas canvas, double x0, double x1) {
    if (x1 <= x0) return;
    final e = layout.engraving;
    final sp = layout.staffSpace;
    _stroke
      ..color = palette.lines
      ..strokeWidth = Smufl.staffLineThickness * sp;
    for (var s = 0; s < e.staffTops.length; s++) {
      final n = e.staffLines[s];
      final first = n >= 5 ? 0.0 : (4 - (n - 1)) / 2;
      for (var l = 0; l < n; l++) {
        final y = (e.staffTops[s] + first + l) * sp;
        canvas.drawLine(Offset(x0, y), Offset(x1, y), _stroke);
      }
    }
  }

  /// [map] is null for header items, which are placed by dx alone.
  void _item(Canvas canvas, Item it, double originX, TickMap? map, double sp) {
    final colour = _colour(it);
    if (colour == null) return;
    double x(double t, double dx) => originX + (map?.tickToX(t) ?? 0) + dx * sp;
    switch (it.kind) {
      case ItemKind.glyph:
        final g = it.glyph!;
        final p = _Glyphs.of(g, 4 * sp * it.scale, colour);
        canvas.drawParagraph(p, Offset(x(it.t0, it.dx0), it.y0 * sp - p.alphabeticBaseline));
      case ItemKind.line:
        final x0 = x(it.t0, it.dx0), x1 = x(it.t1, it.dx1);
        if (it.flag && x1 <= x0) return;
        _stroke
          ..color = colour
          ..strokeWidth = it.thickness * sp;
        canvas.drawLine(Offset(x0, it.y0 * sp), Offset(x1, it.y1 * sp), _stroke);
      case ItemKind.stem:
        final sx = x(it.t0, it.dx0);
        final y1 = it.beam >= 0 ? _beamY(layout.engraving.beams[it.beam], sx, originX, map, sp) : it.y1 * sp;
        _stroke
          ..color = colour
          ..strokeWidth = it.thickness * sp;
        canvas.drawLine(Offset(sx, it.y0 * sp), Offset(sx, y1), _stroke);
      case ItemKind.beam:
        final line = layout.engraving.beams[it.beam];
        final xa = x(it.t0, it.dx0), xb = x(it.t1, it.dx1);
        final ya = _beamY(line, xa, originX, map, sp) + it.y0 * sp;
        final yb = _beamY(line, xb, originX, map, sp) + it.y0 * sp;
        final th = it.thickness * sp * (it.flag ? 1 : -1);
        _fill.color = colour;
        canvas.drawPath(
          Path()
            ..moveTo(xa, ya)
            ..lineTo(xb, yb)
            ..lineTo(xb, yb + th)
            ..lineTo(xa, ya + th)
            ..close(),
          _fill,
        );
      case ItemKind.tie:
        final x0 = x(it.t0, it.dx0), x1 = x(it.t1, it.dx1);
        final len = x1 - x0;
        if (len <= 0) return;
        final sign = it.flag ? -1.0 : 1.0;
        final h = (len * 0.18).clamp(0.4 * sp, 1.3 * sp) * sign / 0.75;
        final t = Smufl.tieMidpointThickness * sp * sign / 0.75;
        final y0 = it.y0 * sp, y1 = it.y1 * sp;
        final end = Smufl.tieEndpointThickness * sp * sign * 0.5;
        _fill.color = colour;
        canvas.drawPath(
          Path()
            ..moveTo(x0, y0)
            ..cubicTo(x0 + len * 0.25, y0 + h, x1 - len * 0.25, y1 + h, x1, y1)
            ..lineTo(x1, y1 + end)
            ..cubicTo(x1 - len * 0.25, y1 + h + t, x0 + len * 0.25, y0 + h + t, x0, y0 + end)
            ..close(),
          _fill,
        );
    }
  }

  double _beamY(BeamLine b, double atX, double originX, TickMap? map, double sp) {
    final xa = originX + (map?.tickToX(b.t0) ?? 0) + b.dx0 * sp;
    final xb = originX + (map?.tickToX(b.t1) ?? 0) + b.dx1 * sp;
    final ya = b.y0 * sp, yb = b.y1 * sp;
    if ((xb - xa).abs() < 1e-6) return ya;
    return ya + (atX - xa) * (yb - ya) / (xb - xa);
  }

  @override
  bool shouldRepaint(StaffPainter old) =>
      !identical(old.layout, layout) ||
      old.position != position ||
      old.playheadFraction != playheadFraction ||
      !identical(old.noteColours, noteColours) ||
      old.roleColour != roleColour ||
      old.hideNotes != hideNotes ||
      !identical(old.appPlays, appPlays) ||
      old.palette != palette;
}
