import 'dart:io';
import 'dart:typed_data';

import 'package:score_model/score_model.dart';

Uint8List fixture(String name) => File('test/fixtures/$name').readAsBytesSync();

String fixtureText(String name) => File('test/fixtures/$name').readAsStringSync();

/// Codec form without ids, metadata, part labels and engraving-only fields;
/// head links become head locations.
Map<String, Object?> normalize(Score s) {
  final loc = <int, String>{};
  for (var p = 0; p < s.parts.length; p++) {
    final staves = s.parts[p].staves;
    for (var st = 0; st < staves.length; st++) {
      for (final m in staves[st].measures) {
        for (var v = 0; v < m.voices.length; v++) {
          final els = m.voices[v].elements;
          for (var e = 0; e < els.length; e++) {
            final el = els[e];
            if (el is Chord) {
              for (var h = 0; h < el.heads.length; h++) {
                loc[el.heads[h].id] = 'p$p s$st m${m.index} v${m.voices[v].number} e$e h$h';
              }
            }
          }
        }
      }
    }
  }
  final j = ScoreCodec.encode(s)..remove('meta');
  for (final m in (j['measures'] as List).cast<Map<String, Object?>>()) {
    m.remove('n');
  }
  for (final p in (j['parts'] as List).cast<Map<String, Object?>>()) {
    for (final k in ['id', 'name', 'abbr', 'program', 'channel']) {
      p.remove(k);
    }
    for (final st in (p['staves'] as List).cast<Map<String, Object?>>()) {
      for (final m in (st['measures'] as List).cast<Map<String, Object?>>()) {
        for (final v in (m['voices'] as List).cast<Map<String, Object?>>()) {
          for (final e in (v['e'] as List).cast<Map<String, Object?>>()) {
            e.remove('stem');
            for (final h in (e['h'] as List? ?? const []).cast<Map<String, Object?>>()) {
              h.remove('id');
            }
          }
        }
      }
    }
    for (final n in (p['notes'] as List).cast<Map<String, Object?>>()) {
      n.remove('id');
      final h = n['h'];
      if (h != null) n['h'] = loc[h as int] ?? 'missing $h';
    }
  }
  return j;
}

/// Sounding content only: what a MIDI file can carry.
Map<String, Object?> soundOf(Score s) => {
  'ppq': s.ticksPerQuarter,
  'tempo': [for (final c in s.tempoMap.changes) (c.at, c.microsPerQuarter)],
  'parts': [
    for (final p in s.parts)
      {
        'notes': [for (final n in p.notes) (n.pitch, n.start, n.duration, n.velocity)],
        'controls': [for (final c in p.controls) (c.at, c.kind, c.value)],
      },
  ],
};
