import 'package:flutter/material.dart';

const _seed = Color(0xFF3D7DF5);

ThemeData buildTheme(Brightness brightness, {bool tv = false}) {
  final scheme = ColorScheme.fromSeed(seedColor: _seed, brightness: brightness);
  final base = ThemeData(colorScheme: scheme, useMaterial3: true);
  if (!tv) return base;
  // Ten-foot UI: bigger targets and a focus ring you can see from the sofa.
  final ring = WidgetStateProperty.resolveWith<BorderSide?>(
    (s) => s.contains(WidgetState.focused) ? BorderSide(color: scheme.primary, width: 4) : null,
  );
  return base.copyWith(
    visualDensity: VisualDensity.comfortable,
    // Sizes only exist after merging the type geometry, so merge first.
    textTheme: Typography.englishLike2021.merge(base.textTheme).apply(fontSizeFactor: 1.25),
    focusColor: scheme.primary.withValues(alpha: 0.28),
    filledButtonTheme: FilledButtonThemeData(style: ButtonStyle(side: ring)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: ButtonStyle(side: ring)),
    textButtonTheme: TextButtonThemeData(style: ButtonStyle(side: ring)),
    cardTheme: base.cardTheme.copyWith(clipBehavior: Clip.antiAlias),
  );
}

/// Feedback colours shared by the staff, falling notes and keys.
abstract final class FeedbackColours {
  static const good = Color(0xFF2BAE66);
  static const early = Color(0xFFE0B020);
  static const wrong = Color(0xFFE5484D);
  static const missed = Color(0xFF8A8F98);
  static const pressed = Color(0xFF7C5CFF);

  /// What the microphone heard.
  static const heard = Color(0xFF12A4B8);
}
