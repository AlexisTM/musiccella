const forbiddenWords = {'piano', 'pianos', 'hand', 'hands', 'keyboard', 'keyboards'};

const guardedPackages = ['score_model', 'score_io', 'practice_engine'];

final _letters = RegExp('[A-Za-z]+');
final _camel = RegExp('[A-Z]?[a-z]+|[A-Z]+s(?![a-z])|[A-Z]+(?![a-z])');

/// Whether a file path belongs to one of the instrument-neutral packages.
bool isGuarded(String path) {
  final p = path.replaceAll(r'\', '/');
  return guardedPackages.any((name) => p.contains('/packages/$name/'));
}

/// Forbidden words in [text] as (offset, length, word), split on camelCase
/// and snake_case so `handle` passes and `rightHand` does not.
Iterable<(int, int, String)> findForbidden(String text) sync* {
  for (final run in _letters.allMatches(text)) {
    // A string escape letter ('\npiano') is not part of the word.
    var slashes = 0;
    while (run.start - slashes > 0 && text[run.start - slashes - 1] == r'\') {
      slashes++;
    }
    final skip = slashes.isOdd ? 1 : 0;
    final letters = run[0]!.substring(skip);
    final base = run.start + skip;
    Match? prev;
    for (final part in _camel.allMatches(letters)) {
      final token = part[0]!;
      final candidates = [(part.start, token)];
      // MIDIkeyboard and PIANOsolo split as MID + Ikeyboard and PIAN + Osolo.
      if (prev != null &&
          _isUpper(letters[part.start - 1]) &&
          token.length > 1 &&
          _isUpper(token[0]) &&
          !_isUpper(token[1]) &&
          !forbiddenWords.contains(token.toLowerCase()) &&
          !forbiddenWords.contains(prev[0]!.toLowerCase())) {
        candidates.add((prev.start, letters.substring(prev.start, part.start + 1)));
        candidates.add((part.start + 1, token.substring(1)));
      }
      for (final (offset, candidate) in candidates) {
        final word = candidate.toLowerCase();
        if (forbiddenWords.contains(word)) {
          yield (base + offset, candidate.length, word);
        }
      }
      prev = part;
    }
  }
}

bool _isUpper(String c) => c != c.toLowerCase();
