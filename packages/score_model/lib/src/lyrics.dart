import 'notation.dart';
import 'score.dart';
import 'time.dart';

/// One syllable at its performance time.
class LyricEvent {
  const LyricEvent(this.start, this.end, this.text, this.syllabic);
  final Tick start;

  /// Where the next syllable starts, or the end of the last note.
  final Tick end;
  final String text;
  final Syllabic syllabic;

  /// Begins a new word.
  bool get wordStart => syllabic == Syllabic.single || syllabic == Syllabic.begin;

  @override
  String toString() => 'LyricEvent($start, $text)';
}

/// The syllable [chord] sings on [pass]: that verse, or verse 1 when the chord
/// has no other. Null when nothing is sung.
Lyric? lyricForPass(Chord chord, int pass) {
  final lyric =
      chord.lyrics.where((l) => l.verse == pass).firstOrNull ??
      (chord.lyrics.any((l) => l.verse > 1) ? null : chord.lyrics.firstOrNull);
  return lyric == null || lyric.text.isEmpty ? null : lyric;
}

/// The syllables of [part] in playing order. A repeated passage takes the verse
/// of its pass, and verse 1 when it has no other.
List<LyricEvent> lyricEvents(Score score, PartId part) {
  final notes = [...score.part(part).notes]..sort((a, b) => a.start - b.start);
  final seen = <(Chord, int)>{};
  final chains = <(int, int), List<(Tick, Tick, Lyric)>>{};
  for (final n in notes) {
    final head = n.head;
    if (head == null || n.ornament) continue;
    final chord = score.index.chordOf(head);
    if (chord == null || chord.lyrics.isEmpty || !seen.add((chord, n.pass))) continue;
    final lyric = lyricForPass(chord, n.pass);
    if (lyric == null) continue;
    (chains[(n.staff, n.voice)] ??= []).add((n.start, n.start + n.duration, lyric));
  }
  final keys = chains.keys.toList()..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
  final out = <LyricEvent>[];
  final taken = <Tick>{};
  // Voices are chained separately; on a shared tick the top voice sings.
  for (final key in keys) {
    final found = chains[key]!;
    for (var i = 0; i < found.length; i++) {
      if (!taken.add(found[i].$1)) continue;
      out.add(
        LyricEvent(
          found[i].$1,
          i + 1 < found.length ? found[i + 1].$1 : found[i].$2,
          found[i].$3.text,
          found[i].$3.syllabic,
        ),
      );
    }
  }
  return out..sort((a, b) => a.start - b.start);
}
