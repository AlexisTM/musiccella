import 'package:flutter/material.dart';
import 'package:score_model/score_model.dart';

/// The line being sung, for layouts without the staff: each syllable lights up
/// as the music reaches it, the next line waits underneath.
class LyricsStrip extends StatefulWidget {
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
  State<LyricsStrip> createState() => _LyricsStripState();
}

// Position ticks every frame; the strip only changes when a syllable lights or the line moves on.
class _LyricsStripState extends State<LyricsStrip> {
  var _line = 0;
  var _lit = 0;

  @override
  void initState() {
    super.initState();
    widget.position.addListener(_onPosition);
    _locate();
  }

  @override
  void didUpdateWidget(LyricsStrip old) {
    super.didUpdateWidget(old);
    if (old.position != widget.position) {
      old.position.removeListener(_onPosition);
      widget.position.addListener(_onPosition);
    }
    _line = 0;
    _locate();
  }

  @override
  void dispose() {
    widget.position.removeListener(_onPosition);
    super.dispose();
  }

  bool _locate() {
    final lines = widget.lines;
    final now = widget.position.value;
    var i = _line < lines.length && lines[_line].last.end > now && (_line == 0 || lines[_line - 1].last.end <= now)
        ? _line
        : lines.indexWhere((l) => l.last.end > now);
    if (i < 0) i = lines.length - 1;
    final lit = i < 0 ? 0 : lines[i].where((e) => e.start <= now).length;
    if (i == _line && lit == _lit) return false;
    _line = i;
    _lit = lit;
    return true;
  }

  void _onPosition() {
    if (_locate()) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.lines;
    final i = _line;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    TextSpan span(List<LyricEvent> line, {required bool current}) => TextSpan(
      children: [
        for (final (k, e) in line.indexed)
          TextSpan(
            text:
                '${k > 0 && e.wordStart ? ' ' : ''}${e.text}${e.syllabic == Syllabic.begin || e.syllabic == Syllabic.middle ? '-' : ''}',
            style: TextStyle(
              color: current && k < _lit ? scheme.primary : scheme.onSurface.withValues(alpha: current ? 0.9 : 0.5),
              fontWeight: current && k < _lit ? FontWeight.w700 : FontWeight.w400,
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
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text.rich(span(lines[i], current: true), style: theme.textTheme.titleMedium, maxLines: 1),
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
  }
}
