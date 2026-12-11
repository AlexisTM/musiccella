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
    for (final part in _camel.allMatches(run[0]!)) {
      final word = part[0]!.toLowerCase();
      if (forbiddenWords.contains(word)) {
        yield (run.start + part.start, part[0]!.length, word);
      }
    }
  }
}
