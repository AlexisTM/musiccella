import 'package:flutter/material.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:practice_engine/practice_engine.dart';

const _letters = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];
const _solfege = ['Do', 'Do#', 'Re', 'Re#', 'Mi', 'Fa', 'Fa#', 'Sol', 'Sol#', 'La', 'La#', 'Si'];

String noteLabel(int pitch, NoteNames names, {bool octave = false}) {
  final base = (names == NoteNames.solfege ? _solfege : _letters)[pitch % 12];
  return octave ? '$base${pitch ~/ 12 - 1}' : base;
}

/// Colours of the keys right now; the view repaints when it changes.
class KeyHighlights {
  const KeyHighlights({this.expected = const {}, this.pressed = const {}, this.flash = const {}});

  /// Pitch to role colour.
  final Map<int, Color> expected;
  final Set<int> pressed;

  /// Pitch to a short-lived feedback colour (wrong key in red).
  final Map<int, Color> flash;
}

class KeyboardPainter extends CustomPainter {
  KeyboardPainter({
    required this.layout,
    required this.highlights,
    required this.noteNames,
    required this.pressedColour,
    required this.dark,
    this.system = NoteNames.letters,
    this.font,
  }) : super(repaint: highlights);

  final KeyboardLayout layout;
  final ValueNotifier<KeyHighlights> highlights;
  final NoteNames noteNames;
  final Color pressedColour;
  final bool dark;

  /// Names used for the C labels shown even with [noteNames] off.
  final NoteNames system;
  final String? font;

  static const blackHeight = 0.62;

  // Highlight changes repaint this same painter, so keys and labels are kept.
  late final _keys = layout.keys.toList();
  late final _whites = _keys.where((k) => !k.black).toList();
  late final _blacks = _keys.where((k) => k.black).toList();
  final _labels = <int, TextPainter>{};
  Size? _labelSize;

  Color? _tint(int pitch) {
    final h = highlights.value;
    return h.flash[pitch] ?? (h.pressed.contains(pitch) ? pressedColour : h.expected[pitch]);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final white = Paint()..color = dark ? const Color(0xFFE8E8EC) : Colors.white;
    final black = Paint()..color = const Color(0xFF16171C);
    final edge = Paint()
      ..color = const Color(0xFF9AA0AA)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final tint = Paint();
    if (size != _labelSize) {
      for (final tp in _labels.values) {
        tp.dispose();
      }
      _labels.clear();
      _labelSize = size;
    }
    for (final k in _whites) {
      final r = Rect.fromLTWH(k.left * size.width, 0, k.width * size.width, size.height);
      canvas.drawRect(r, white);
      final c = _tint(k.pitch);
      if (c != null) canvas.drawRect(r, tint..color = c.withValues(alpha: 0.85));
      canvas.drawRect(r, edge);
      final showName = noteNames != NoteNames.off || k.pitch % 12 == 0;
      if (showName && r.width > 12) {
        final tp = _labels[k.pitch] ??= _label(
          noteLabel(k.pitch, noteNames == NoteNames.off ? system : noteNames, octave: k.pitch % 12 == 0),
          r.width,
          Colors.black54,
        );
        tp.paint(canvas, Offset(r.center.dx - tp.width / 2, size.height - 6 - tp.height));
      }
    }
    for (final k in _blacks) {
      final r = Rect.fromLTWH(k.left * size.width, 0, k.width * size.width, size.height * blackHeight);
      final rr = RRect.fromRectAndCorners(
        r,
        bottomLeft: const Radius.circular(3),
        bottomRight: const Radius.circular(3),
      );
      canvas.drawRRect(rr, black);
      final c = _tint(k.pitch);
      if (c != null) canvas.drawRRect(rr, tint..color = c.withValues(alpha: 0.9));
    }
  }

  TextPainter _label(String text, double maxWidth, Color colour) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(fontFamily: font, fontSize: (maxWidth * 0.36).clamp(8, 16), color: colour),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout(maxWidth: maxWidth);

  @override
  bool shouldRepaint(KeyboardPainter old) =>
      old.layout != layout || old.noteNames != noteNames || old.dark != dark || old.system != system;
}

/// The on-screen keys. With [onKey] set, each finger plays the key under it
/// and slides between keys like a glissando.
class KeyboardView extends StatefulWidget {
  const KeyboardView({
    super.key,
    required this.layout,
    required this.highlights,
    this.noteNames = NoteNames.off,
    this.system = NoteNames.letters,
    this.pressedColour,
    this.onKey,
    this.displayOnlyReason,
  });

  final KeyboardLayout layout;
  final ValueNotifier<KeyHighlights> highlights;
  final NoteNames noteNames;
  final NoteNames system;
  final Color? pressedColour;
  final void Function(int pitch, bool down)? onKey;
  final String? displayOnlyReason;

  @override
  State<KeyboardView> createState() => _KeyboardViewState();
}

class _KeyboardViewState extends State<KeyboardView> {
  final _fingers = <int, int>{};

  int? _pitchAt(Offset local, Size size) =>
      widget.layout.pitchAt(local.dx / size.width, inBlackZone: local.dy < size.height * KeyboardPainter.blackHeight);

  // A key sounds from the first finger on it until the last one leaves.
  void _press(int pointer, int p) {
    final held = _fingers.containsValue(p);
    _fingers[pointer] = p;
    if (!held) widget.onKey!(p, true);
  }

  void _lift(int pointer) {
    final old = _fingers.remove(pointer);
    if (old != null && !_fingers.containsValue(old)) widget.onKey!(old, false);
  }

  void _down(int pointer, Offset local, Size size) {
    final p = _pitchAt(local, size);
    if (p != null) _press(pointer, p);
  }

  void _move(int pointer, Offset local, Size size) {
    final p = _pitchAt(local, size);
    if (p == _fingers[pointer]) return;
    _lift(pointer);
    if (p != null) _press(pointer, p);
  }

  void _up(int pointer) => _lift(pointer);

  ModalRoute<Object?>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  // After the frame since owners setState; a closed route's teardown already silenced them.
  void _releaseAll(void Function(int pitch, bool down) onKey) {
    if (_fingers.isEmpty) return;
    final held = _fingers.values.toSet();
    _fingers.clear();
    final route = _route;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (route != null && !route.isActive) return;
      for (final p in held) {
        onKey(p, false);
      }
    });
  }

  @override
  void didUpdateWidget(KeyboardView old) {
    super.didUpdateWidget(old);
    final onKey = old.onKey;
    if (widget.onKey == null && onKey != null) _releaseAll(onKey);
  }

  @override
  void dispose() {
    final onKey = widget.onKey;
    if (onKey != null) _releaseAll(onKey);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, c) {
        final size = Size(c.maxWidth, c.maxHeight);
        Widget keys = RepaintBoundary(
          child: CustomPaint(
            size: size,
            painter: KeyboardPainter(
              layout: widget.layout,
              highlights: widget.highlights,
              noteNames: widget.noteNames,
              system: widget.system,
              font: theme.textTheme.bodySmall?.fontFamily,
              pressedColour: widget.pressedColour ?? theme.colorScheme.tertiary,
              dark: theme.brightness == Brightness.dark,
            ),
          ),
        );
        if (widget.onKey != null) {
          keys = Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) => _down(e.pointer, e.localPosition, size),
            onPointerMove: (e) => _move(e.pointer, e.localPosition, size),
            onPointerUp: (e) => _up(e.pointer),
            onPointerCancel: (e) => _up(e.pointer),
            child: keys,
          );
        }
        if (widget.displayOnlyReason == null) return keys;
        return Stack(
          children: [
            keys,
            Positioned(
              right: 8,
              top: 4,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  child: Text(widget.displayOnlyReason!, style: theme.textTheme.labelSmall),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Thin black/white pattern with octave labels, standing in for the keys so
/// falling lanes stay readable.
class KeyRuler extends StatelessWidget {
  const KeyRuler({super.key, required this.layout, this.system = NoteNames.letters});
  final KeyboardLayout layout;
  final NoteNames system;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 22,
    child: CustomPaint(painter: _RulerPainter(layout, Theme.of(context), system), size: Size.infinite),
  );
}

class _RulerPainter extends CustomPainter {
  _RulerPainter(this.layout, ThemeData theme, this.system)
    : scheme = theme.colorScheme,
      font = theme.textTheme.bodySmall?.fontFamily;
  final KeyboardLayout layout;
  final ColorScheme scheme;
  final String? font;
  final NoteNames system;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = scheme.surfaceContainerHigh);
    final black = Paint()..color = scheme.onSurface.withValues(alpha: 0.75);
    final line = Paint()..color = scheme.outline;
    for (final k in layout.keys) {
      final x = k.left * size.width;
      if (k.black) {
        canvas.drawRect(Rect.fromLTWH(x, 0, k.width * size.width, size.height * 0.55), black);
      } else {
        canvas.drawLine(Offset(x, size.height * 0.55), Offset(x, size.height), line);
        if (k.pitch % 12 == 0) {
          final tp = TextPainter(
            text: TextSpan(
              text: noteLabel(k.pitch, system, octave: true),
              style: TextStyle(fontFamily: font, fontSize: 9, color: scheme.onSurface),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(canvas, Offset(x + 2, size.height - tp.height));
        }
      }
    }
  }

  @override
  bool shouldRepaint(_RulerPainter old) => old.layout != layout || old.scheme != scheme || old.system != system;
}
