@Tags(['dataset'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';

import 'support/maps.dart';
import 'support/mic_bench.dart';

/// Mic note detection on real piano recordings (MAPS, Disklavier sets).
/// Setup, metrics, tuning workflow and results: docs/mic_dataset.md.
///
/// MAPS_DIR       dataset root holding ENSTDkAm/ and ENSTDkCl/ (default ~/datasets/maps)
/// MAPS_SETS      comma separated sets (default ENSTDkAm,ENSTDkCl)
/// MAPS_ONLY      regex on the category, e.g. 'RAND|ISOL RE'
/// MAPS_LIMIT     files per category, evenly picked (default all)
/// MIC_BENCH_OUT  report path (default build/mic_bench/latest.json)
/// MIC_BENCH_BASE an earlier report to print deltas against
/// MIC_SAL        analysis settings: standard (default), precise, or hop=256,res=4,harm=40,maxHz=10000
/// MAPS_APP       1 to mix the app's own accompaniment and metronome in through a
///                phone speaker, passing what it played as the reference
void main() {
  final env = Platform.environment;
  final root = env['MAPS_DIR'] ?? '${env['HOME']}/datasets/maps';
  final sets = (env['MAPS_SETS'] ?? 'ENSTDkAm,ENSTDkCl').split(',');
  final only = env['MAPS_ONLY'] == null ? null : RegExp(env['MAPS_ONLY']!);
  final limit = int.tryParse(env['MAPS_LIMIT'] ?? '');
  final withApp = env['MAPS_APP'] == '1';

  test('MAPS benchmark', () async {
    var items = listMaps(root, sets).where((i) => only == null || only.hasMatch(i.category)).toList();
    if (items.isEmpty) fail('no MAPS recordings under $root for $sets');
    if (limit != null) items = _pick(items, limit);

    final results = <String, BenchCounts>{};
    final shifts = <double>[];
    final queue = [...items];
    var done = 0;
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final item = queue.removeLast();
        final r = await Isolate.run(() async {
          final b = withApp ? await benchItemWithApp(item) : benchItem(item);
          return (b.counts.toJson(), b.shift);
        });
        results
            .putIfAbsent('${item.set}${withApp ? '+app' : ''} | ${item.category}', BenchCounts.new)
            .add(BenchCounts.fromJson(r.$1));
        shifts.add(r.$2);
        if (++done % 50 == 0) stdout.writeln('  $done/${items.length}');
      }
    }

    await Future.wait([for (var i = 0; i < Platform.numberOfProcessors; i++) worker()]);

    final out = File(env['MIC_BENCH_OUT'] ?? 'build/mic_bench/latest.json')..parent.createSync(recursive: true);
    final json = {for (final e in results.entries) e.key: e.value.toJson()};
    out.writeAsStringSync(const JsonEncoder.withIndent(' ').convert(json));
    final basePath = env['MIC_BENCH_BASE'];
    final base = basePath == null
        ? null
        : (jsonDecode(File(basePath).readAsStringSync()) as Map<String, dynamic>).map(
            (k, v) => MapEntry(k, BenchCounts.fromJson(v as Map<String, dynamic>)),
          );
    stdout.writeln(_table(results, base));
    shifts.sort();
    stdout.writeln(
      'label shift median ${(1000 * shifts[shifts.length ~/ 2]).toStringAsFixed(1)} ms, report ${out.path}',
    );
  }, timeout: Timeout.none);
}

List<MapsItem> _pick(List<MapsItem> items, int n) {
  final by = <String, List<MapsItem>>{};
  for (final i in items) {
    by.putIfAbsent('${i.set}|${i.category}', () => []).add(i);
  }
  return [
    for (final l in by.values)
      if (l.length <= n) ...l else for (var k = 0; k < n; k++) l[k * l.length ~/ n],
  ];
}

String _table(Map<String, BenchCounts> results, Map<String, BenchCounts>? base) {
  String pct(double v) => (100 * v).toStringAsFixed(1).padLeft(6);
  String delta(double now, double? was) {
    if (was == null) return '';
    final d = 100 * (now - was);
    return ' (${d >= 0 ? '+' : ''}${d.toStringAsFixed(1)})';
  }

  final b = StringBuffer()
    ..writeln(
      '${'set | category'.padRight(30)} files  notes  recall   r@50ms    prec      F1  noOnset noVerify  wrongs falseAcc  caught  err ms  lat ms  med ms  p90 ms  p95 ms    xRT',
    );
  final keys = results.keys.toList()..sort();
  final totals = <String, BenchCounts>{};
  for (final k in keys) {
    totals.putIfAbsent('${k.split(' | ').first} | ALL', BenchCounts.new).add(results[k]!);
  }
  for (final k in [...keys, ...totals.keys]) {
    final c = results[k] ?? totals[k]!;
    BenchCounts? was = base?[k];
    if (base != null && k.endsWith('| ALL')) {
      was = BenchCounts();
      for (final e in base.entries) {
        if (e.key.startsWith(k.split(' | ').first)) was.add(e.value);
      }
    }
    b.writeln(
      '${k.padRight(30)} ${'${c.files}'.padLeft(5)} ${'${c.notes}'.padLeft(6)}'
      ' ${pct(c.recall)}${delta(c.recall, was?.recall)} ${pct(c.recallBy50)}${delta(c.recallBy50, was?.recallBy50)}'
      ' ${pct(c.precision)}${delta(c.precision, was?.precision)}'
      ' ${pct(c.f1)}${delta(c.f1, was?.f1)}'
      ' ${pct(c.notes == 0 ? 0 : c.noOnset / c.notes)} ${pct(c.notes == 0 ? 0 : c.notVerified / c.notes)}'
      ' ${pct(c.wrongRate)}${delta(c.wrongRate, was?.wrongRate)}'
      ' ${pct(c.falseAccept)}${delta(c.falseAccept, was?.falseAccept)} ${pct(c.caught)} ${c.meanErrorMs.toStringAsFixed(1).padLeft(7)} ${c.meanLatencyMs.toStringAsFixed(0).padLeft(7)} ${c.latencyQuantileMs(0.5).toStringAsFixed(0).padLeft(7)} ${c.latencyQuantileMs(0.9).toStringAsFixed(0).padLeft(7)} ${c.p95LatencyMs.toStringAsFixed(0).padLeft(7)} ${c.realtime.toStringAsFixed(0).padLeft(6)}',
    );
  }
  return b.toString();
}
