const _roles = {'rh': 'Right hand', 'lh': 'Left hand'};
const _intervals = {
  'second': 'Steps (seconds)',
  'third': 'Skips (thirds)',
  'fourth': 'Fourths',
  'fifth': 'Fifths',
  'sixth': 'Sixths',
  'seventh': 'Sevenths',
  'octave': 'Octaves',
};
const _rhythms = {
  'wholes': 'Whole notes',
  'halves': 'Half notes',
  'quarters': 'Quarter notes',
  'eighths': 'Eighth notes',
  'sixteenths': 'Sixteenth notes',
  'dotted': 'Dotted notes',
  'triplets': 'Triplets',
  'rests': 'Rests',
};

/// How a skill key such as `rhythm:quarters` reads in the app.
String skillName(String key) {
  final i = key.indexOf(':');
  if (i < 0) return _sentence(key);
  final kind = key.substring(0, i), value = key.substring(i + 1);
  return switch (kind) {
    'note' => value == 'C4' ? 'Middle C' : 'Note ${value.replaceAll('#', '♯')}',
    'role' => _roles[value] ?? _sentence(value),
    'interval' => _intervals[value] ?? _sentence(value),
    'rhythm' => _rhythms[value] ?? _sentence(value),
    'chord' => _chord(value),
    _ => _sentence(value),
  };
}

String _chord(String v) {
  if (v.endsWith('m') && v.length > 1) return '${v.substring(0, v.length - 1)} minor chord';
  if (v.endsWith('7')) return '${v.substring(0, v.length - 1)} seventh chord';
  return '$v major chord';
}

String _sentence(String s) {
  final words = s.replaceAll(RegExp('[-_]'), ' ').trim();
  return words.isEmpty ? s : words[0].toUpperCase() + words.substring(1);
}

String modeName(String mode) => switch (mode) {
  'wait' => 'Wait for me',
  'tempo' => 'In tempo',
  'listen' => 'Listen',
  _ => _sentence(mode),
};

/// Short name of a part of the music, for tight toolbars.
String roleName(String role) => switch (role) {
  'rh' => 'Right hand',
  'lh' => 'Left hand',
  'upper' => 'Upper part',
  'lower' => 'Lower part',
  _ => _sentence(role),
};

String stepKindName(String kind) => switch (kind) {
  'intro' => 'Listen first',
  'discover' => 'Find the notes',
  'drill' => 'Practice',
  'song' => 'Song',
  'rhythm' => 'Rhythm',
  'ear' => 'Play by ear',
  _ => _sentence(kind),
};
