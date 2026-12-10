import 'package:flutter/material.dart';
import 'package:score_model/score_model.dart';

/// The line being sung, for layouts without the staff: each syllable lights up
/// as the music reaches it, the next line waits underneath.
class LyricsStrip extends StatelessWidget {
  LyricsStrip({super.key, required Score score, required PartId part, required this.position})
    : lines = _lines(lyricEvents(score, part));

  final List<List<LyricEvent>> lines;
  final ValueNotifier<double> position;

  bool get isEmpty => lines.isEmpty;

  /// Lines end after punctuation, or after eight words.
  static List<List<LyricEvent>> _lines(List<LyricEvent> events) {
    final out = <List<LyricEvent>>[];
    var line = <LyricEvent>[];
    var words = 0;
    for (final e in events) {
      if (e.wordStart && words >= 8 && line.isNotEmpty) {
        out.add(line);
        line = [];
        words = 0;
      }
      line.add(e);
      if (e.wordStart) words++;
      if (!e.wordStart || e.syllabic == Syllabic.single) {
        if (RegExp(r'[,.;:!?]$').hasMatch(e.text) && (e.syllabic == Syllabic.single || e.syllabic == Syllabic.end)) {
          out.add(line);
          line = [];
          words = 0;
        }
      }
    }
    if (line.isNotEmpty) out.add(line);
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ValueListenableBuilder<double>(
      valueListenable: position,
      builder: (context, now, _) {
        var i = lines.indexWhere((l) => l.last.end > now);
        if (i < 0) i = lines.length - 1;
        TextSpan span(List<LyricEvent> line, {required bool current}) => TextSpan(
          children: [
            for (final (k, e) in line.indexed)
              TextSpan(
                text:
                    '${k > 0 && e.wordStart ? ' ' : ''}${e.text}${e.syllabic == Syllabic.begin || e.syllabic == Syllabic.middle ? '-' : ''}',
                style: TextStyle(
                  color: current && e.start <= now
                      ? scheme.primary
                      : scheme.onSurface.withValues(alpha: current ? 0.9 : 0.5),
                  fontWeight: current && e.start <= now ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
          ],
        );
        return Container(
          key: const Key('lyricsStrip'),
          width: double.infinity,
          color: scheme.surfaceContainerLow,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text.rich(
                span(lines[i], current: true),
                style: theme.textTheme.titleMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (i + 1 < lines.length)
                Text.rich(
                  span(lines[i + 1], current: false),
                  style: theme.textTheme.bodyMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        );
      },
    );
  }
}
