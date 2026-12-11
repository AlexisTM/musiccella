// Checks library scores and prints their tempo and complexity:
//   dart run tool/check_scores.dart [file.abc ...]   (no files: every score in the library indexes)
//   dart run tool/check_scores.dart --write          (also writes bpm and complexity into index.yaml)
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:practice_engine/practice_engine.dart';
import 'package:score_io/score_io.dart';
import 'package:score_model/score_model.dart';
import 'package:yaml/yaml.dart';

const _required = ['T:', 'C:', 'M:', 'L:', 'Q:', 'K:'];

final _stats = <String, ({double bpm, double complexity})>{};

void main(List<String> arguments) {
  final args = [...arguments];
  final write = args.remove('--write');
  final files = args.isNotEmpty ? args : _indexed();
  var bad = 0;
  for (final f in files) {
    final problems = check(f);
    if (problems.isNotEmpty) bad++;
    for (final p in problems) {
      stdout.writeln('  $p');
    }
  }
  stdout.writeln(bad == 0 ? 'OK: ${files.length} scores' : 'FAILED: $bad of ${files.length} scores');
  // Batches are still being written by hand; only the merged index gets numbers.
  if (write && bad == 0) _writeStats(File('assets/library/index.yaml'));
  exit(bad == 0 ? 0 : 1);
}

/// Sets each entry's bpm and complexity lines, right after its file line.
void _writeStats(File index) {
  final out = <String>[];
  ({double bpm, double complexity})? s;
  for (final line in index.readAsLinesSync()) {
    // Entries this run did not check keep their numbers.
    if (s != null && RegExp(r'^\s+(bpm|complexity):').hasMatch(line)) continue;
    out.add(line);
    final m = RegExp(r'^(\s+)file:\s*(\S+)').firstMatch(line);
    if (m != null) s = _stats[m.group(2)!.replaceAll('"', '')];
    if (m != null && s != null) {
      out
        ..add('${m.group(1)}bpm: ${(s.bpm * 10).round() / 10}')
        ..add('${m.group(1)}complexity: ${s.complexity}');
    }
  }
  index.writeAsStringSync('${out.join('\n')}\n');
  stdout.writeln('Wrote ${index.path}');
}

List<File> _indexFiles() {
  final batches = Directory('assets/library/batches');
  return [
    File('assets/library/index.yaml'),
    if (batches.existsSync()) ...batches.listSync().whereType<File>().where((f) => f.path.endsWith('.yaml')),
  ];
}

List<String> _indexed() => [
  for (final i in _indexFiles())
    for (final e in (loadYaml(i.readAsStringSync()) as YamlMap)['pieces'] as YamlList) 'assets/library/${e['file']}',
];

List<String> check(String path) {
  final name = p.posix.joinAll(p.split(p.relative(p.normalize(path), from: 'assets/library')));
  final file = File(path);
  if (!file.existsSync()) return ['$name: missing'];
  final text = path.endsWith('.abc') ? file.readAsStringSync() : '';
  final abc = path.endsWith('.abc');
  final problems = <String>[
    if (abc)
      for (final h in _required)
        if (!RegExp('^$h', multiLine: true).hasMatch(text)) '$name: no $h line',
    if (file.lengthSync() > 80000) '$name: ${file.lengthSync() ~/ 1000} KB, keep scores under 80 KB',
  ];
  final Score score;
  try {
    score = ImportRegistry().read(file.readAsBytesSync(), name.split('/').last);
  } on Object catch (e) {
    return [...problems, '$name: does not parse: $e'];
  }
  if (score.measures.isEmpty || score.measures.first.time == null) {
    return [...problems, '$name: no bars or no time signature on bar 1'];
  }
  final tpq = score.ticksPerQuarter;
  for (final part in score.parts) {
    for (final staff in part.staves) {
      var time = score.measures.first.time!;
      for (final m in staff.measures) {
        time = score.measures[m.index].time ?? time;
        // Hand-written ABC keeps to the meter; other formats declare their own bars, short ones included.
        final want = abc ? time.measureTicks(tpq) : score.measures[m.index].length;
        for (final v in m.voices) {
          // A whole-measure rest fills its bar whatever its written value.
          final whole = v.elements.length == 1 && v.elements.single is Rest && (v.elements.single as Rest).wholeMeasure;
          final got = whole ? want : v.elements.fold<int>(0, (s, e) => s + e.ticks(tpq));
          final edge = m.index == 0 || m.index == staff.measures.length - 1;
          if (got > want || (got < want && !edge)) {
            problems.add(
              '$name: bar ${m.index + 1}, staff ${staff.index + 1}, voice ${v.number}: '
              '${got / tpq} quarters, the bar wants ${want / tpq}',
            );
          }
        }
      }
    }
  }
  var placed = 0;
  for (final p in score.parts) {
    for (final st in p.staves) {
      for (final m in st.measures) {
        for (final v in m.voices) {
          for (final e in v.elements) {
            if (e is Chord) placed += e.lyrics.length;
          }
        }
      }
    }
  }
  if (abc) {
    final written = RegExp(r'^w:(.*)$', multiLine: true)
        .allMatches(text)
        .expand((m) => m[1]!.replaceAll(r'\-', 'x').split(RegExp(r'[\s\-|_*]+')))
        .where((t) => t.trim().isNotEmpty)
        .length;
    if (written > placed) problems.add('$name: ${written - placed} lyric syllables found no note to sit on');
  }
  final notes = [for (final p in score.parts) ...p.notes];
  if (notes.isEmpty) problems.add('$name: no notes');
  for (final n in notes) {
    if (n.pitch < 21 || n.pitch > 108) {
      problems.add('$name: pitch ${n.pitch} is off an 88-key range');
      break;
    }
  }
  final staves = score.parts.fold<int>(0, (s, p) => s + p.staves.length);
  final bpm = score.tempoMap.changes.first.bpm;
  final c = Complexity.of(score);
  _stats[name] = (bpm: bpm, complexity: c.score);
  stdout.writeln(
    '${problems.isEmpty ? 'ok  ' : 'BAD '} $name: ${score.measures.length} bars, ${score.parts.length} parts, $staves staves, '
    '${notes.length} notes${placed > 0 ? ', $placed syllables' : ''}, ${bpm.round()} bpm, '
    'complexity ${c.score} (${c.difficulty.name})',
  );
  return problems;
}
