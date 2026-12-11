import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/guitar.dart';
import '../views/app_logo.dart';

/// First launch: which instrument the app teaches. Changed later from the cog on the home screen.
class InstrumentChoiceScreen extends ConsumerWidget {
  const InstrumentChoiceScreen({super.key});

  static const _choices = [
    _Choice('piano', 'Piano', 'Keyboard or digital piano, over MIDI or the microphone', Color(0xFF3D7DF5)),
    _Choice('guitar', 'Guitar', 'Acoustic or electric, with a fretboard and tab', Color(0xFFF08A24)),
    _Choice('recorder', 'Recorder', 'One note at a time, through the microphone', Color(0xFF2BAE66)),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const AppLogo(size: 32),
                  const SizedBox(width: 12),
                  Text('Musiccella', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                ],
              ),
              const SizedBox(height: 20),
              Text('What do you play?', style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                'You can change this any time with the cog on the home screen.',
                style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final wide = box.maxWidth >= 600;
                    final cards = [
                      for (final (i, c) in _choices.indexed)
                        Expanded(
                          child: _ChoiceCard(
                            choice: c,
                            wide: wide,
                            autofocus: i == 0,
                            onTap: () => ref.read(instrumentIdProvider.notifier).set(c.id),
                          ),
                        ),
                    ];
                    final gap = wide ? const SizedBox(width: 16) : const SizedBox(height: 12);
                    final spaced = [
                      for (final (i, c) in cards.indexed) ...[if (i > 0) gap, c],
                    ];
                    return wide
                        ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: spaced)
                        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: spaced);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Choice {
  const _Choice(this.id, this.name, this.detail, this.colour);
  final String id;
  final String name;
  final String detail;
  final Color colour;
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({required this.choice, required this.wide, required this.onTap, this.autofocus = false});
  final _Choice choice;
  final bool wide;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final c = choice.colour;
    final art = ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              c.withValues(alpha: dark ? 0.32 : 0.18),
              c.withValues(alpha: dark ? 0.12 : 0.06),
            ],
          ),
        ),
        child: CustomPaint(painter: _InstrumentArt(choice.id, c), child: const SizedBox.expand()),
      ),
    );
    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(choice.name, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(
          choice.detail,
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
    return Card(
      key: ValueKey('choose-${choice.id}'),
      elevation: 0,
      margin: EdgeInsets.zero,
      color: theme.colorScheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: c.withValues(alpha: 0.35)),
      ),
      child: InkWell(
        autofocus: autofocus,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: wide
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: art),
                    const SizedBox(height: 14),
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: text),
                    const SizedBox(height: 6),
                  ],
                )
              : Row(
                  children: [
                    Expanded(flex: 4, child: art),
                    const SizedBox(width: 16),
                    Expanded(flex: 5, child: text),
                    Icon(Icons.chevron_right, color: c),
                  ],
                ),
        ),
      ),
    );
  }
}

class _InstrumentArt extends CustomPainter {
  _InstrumentArt(this.id, this.colour);
  final String id;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    // The guitar and recorder lie diagonally, so they fit the shorter side.
    final s = id == 'piano' ? math.min(size.width, size.height * 1.4) : math.min(size.width, size.height) * 1.05;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    switch (id) {
      case 'piano':
        _piano(canvas, s);
      case 'guitar':
        _guitar(canvas, s, size);
      default:
        _recorder(canvas, s);
    }
    canvas.restore();
  }

  void _shadow(Canvas canvas, Path p, double blur) =>
      canvas.drawShadow(p, Colors.black.withValues(alpha: 0.5), blur, false);

  void _piano(Canvas canvas, double s) {
    final w = s * 0.8, h = w * 0.42;
    final body = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: w, height: h),
      Radius.circular(h * 0.12),
    );
    _shadow(canvas, Path()..addRRect(body), 6);
    canvas.drawRRect(body, Paint()..color = const Color(0xFF1D2433));
    final keys = Rect.fromLTRB(body.left + w * 0.04, body.top + h * 0.28, body.right - w * 0.04, body.bottom - h * 0.1);
    const whites = 10;
    final kw = keys.width / whites;
    for (var i = 0; i < whites; i++) {
      final r = RRect.fromLTRBAndCorners(
        keys.left + i * kw + 0.8,
        keys.top,
        keys.left + (i + 1) * kw - 0.8,
        keys.bottom,
        bottomLeft: Radius.circular(kw * 0.18),
        bottomRight: Radius.circular(kw * 0.18),
      );
      canvas.drawRRect(r, Paint()..color = const Color(0xFFF7F5F0));
    }
    for (var i = 0; i < whites - 1; i++) {
      if (i % 7 == 2 || i % 7 == 6) continue;
      final x = keys.left + (i + 1) * kw;
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          x - kw * 0.3,
          keys.top,
          x + kw * 0.3,
          keys.top + keys.height * 0.6,
          bottomLeft: Radius.circular(kw * 0.1),
          bottomRight: Radius.circular(kw * 0.1),
        ),
        Paint()..color = const Color(0xFF151515),
      );
    }
    // A lit key, like the app's highlights.
    canvas.drawRRect(
      RRect.fromLTRBAndCorners(
        keys.left + 4 * kw + 0.8,
        keys.top + keys.height * 0.62,
        keys.left + 5 * kw - 0.8,
        keys.bottom,
        bottomLeft: Radius.circular(kw * 0.18),
        bottomRight: Radius.circular(kw * 0.18),
      ),
      Paint()..color = colour,
    );
    final panel = Rect.fromLTWH(body.left + w * 0.06, body.top + h * 0.09, w * 0.18, h * 0.1);
    canvas.drawRRect(RRect.fromRectAndRadius(panel, const Radius.circular(3)), Paint()..color = colour);
  }

  void _guitar(Canvas canvas, double s, Size size) {
    canvas.rotate(-0.55);
    final u = s * 0.125;
    // Body: two lobes and a waist.
    final body = Path()
      ..moveTo(0, -u * 0.9)
      ..cubicTo(u * 1.25, -u * 1.15, u * 1.55, -u * 0.1, u * 0.95, u * 0.35)
      ..cubicTo(u * 1.85, u * 0.7, u * 1.9, u * 2.4, 0, u * 2.45)
      ..cubicTo(-u * 1.9, u * 2.4, -u * 1.85, u * 0.7, -u * 0.95, u * 0.35)
      ..cubicTo(-u * 1.55, -u * 0.1, -u * 1.25, -u * 1.15, 0, -u * 0.9)
      ..close();
    canvas.translate(0, u * 1.35);
    _shadow(canvas, body, 8);
    canvas.drawPath(
      body,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.3, -0.2),
          radius: 0.9,
          colors: [Color(0xFFF2C27B), Color(0xFFC9813A), Color(0xFF7A4416)],
          stops: [0, 0.65, 1],
        ).createShader(Rect.fromLTRB(-u * 1.9, -u * 1.2, u * 1.9, u * 2.5)),
    );
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = u * 0.07
        ..color = const Color(0xFF3B2112),
    );
    canvas.drawCircle(Offset(0, u * 0.55), u * 0.5, Paint()..color = const Color(0xFF2E1B10));
    canvas.drawCircle(
      Offset(0, u * 0.55),
      u * 0.58,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = u * 0.06
        ..color = const Color(0xFF5A3418),
    );
    // Neck, frets and headstock.
    final neck = Rect.fromLTRB(-u * 0.26, -u * 4.4, u * 0.26, u * 0.1);
    canvas.drawRect(neck, Paint()..color = const Color(0xFF4A2A18));
    for (var i = 1; i < 10; i++) {
      final y = neck.bottom - u * 0.25 - i * u * 0.42 * math.pow(0.94, i);
      canvas.drawLine(
        Offset(neck.left, y),
        Offset(neck.right, y),
        Paint()
          ..color = const Color(0xFFD9D4CA)
          ..strokeWidth = 1.2,
      );
    }
    final head = RRect.fromLTRBR(-u * 0.38, -u * 5.2, u * 0.38, -u * 4.35, Radius.circular(u * 0.12));
    canvas.drawRRect(head, Paint()..color = const Color(0xFF2E1B10));
    for (var i = 0; i < 3; i++) {
      for (final side in [-1.0, 1.0]) {
        canvas.drawCircle(
          Offset(side * u * 0.5, -u * 5.05 + i * u * 0.26),
          u * 0.08,
          Paint()..color = const Color(0xFFD9D4CA),
        );
      }
    }
    // Bridge and strings, one lit in the app's colour.
    canvas.drawRRect(
      RRect.fromLTRBR(-u * 0.55, u * 1.55, u * 0.55, u * 1.72, Radius.circular(u * 0.05)),
      Paint()..color = const Color(0xFF2E1B10),
    );
    for (var i = 0; i < 6; i++) {
      final x = -u * 0.2 + i * u * 0.08;
      canvas.drawLine(
        Offset(x, -u * 4.4),
        Offset(x * 1.6, u * 1.6),
        Paint()
          ..color = i == 3 ? colour : const Color(0xFFEDE7DC)
          ..strokeWidth = i == 3 ? 1.8 : 0.9,
      );
    }
  }

  void _recorder(Canvas canvas, double s) {
    canvas.rotate(-0.9);
    final len = s * 0.95, r = s * 0.055;
    final tube = RRect.fromLTRBR(-len / 2, -r, len / 2, r, Radius.circular(r));
    _shadow(canvas, Path()..addRRect(tube), 6);
    canvas.drawRRect(
      tube,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF6E2C0), Color(0xFFD6A866), Color(0xFF9C6A2E)],
        ).createShader(tube.outerRect),
    );
    // Mouthpiece, joints and the bell.
    final mouth = RRect.fromLTRBR(-len / 2 - r * 1.4, -r * 0.7, -len / 2 + r * 0.6, r * 0.7, Radius.circular(r * 0.7));
    canvas.drawRRect(mouth, Paint()..color = const Color(0xFF7A4E22));
    for (final x in [-len * 0.28, len * 0.22]) {
      canvas.drawRect(Rect.fromLTRB(x, -r * 1.12, x + r * 0.5, r * 1.12), Paint()..color = const Color(0xFF8A5A2A));
    }
    canvas.drawRRect(
      RRect.fromLTRBR(len / 2 - r * 0.6, -r * 1.35, len / 2 + r * 0.4, r * 1.35, Radius.circular(r * 0.5)),
      Paint()..color = const Color(0xFF8A5A2A),
    );
    canvas.drawRect(
      Rect.fromLTRB(-len * 0.38, -r * 0.9, -len * 0.34, -r * 0.2),
      Paint()..color = const Color(0xFF3B2112),
    );
    for (var i = 0; i < 7; i++) {
      final x = -len * 0.18 + i * len * 0.07 + (i > 2 ? len * 0.03 : 0);
      canvas.drawCircle(Offset(x, 0), r * 0.36, Paint()..color = i == 4 ? colour : const Color(0xFF3B2112));
    }
  }

  @override
  bool shouldRepaint(_InstrumentArt old) => old.id != id || old.colour != colour;
}
