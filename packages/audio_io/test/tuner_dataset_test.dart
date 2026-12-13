@Tags(['dataset'])
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/maps.dart';

/// The tuner on real piano recordings (MAPS): does it show the newest key
/// still held? Same env as mic_dataset_test: MAPS_DIR, MAPS_SETS, MAPS_ONLY, and
/// MAPS_LIMIT files per category (default 10, `all` for every file).
///
/// right  the newest held key (any note of a chord struck together)
/// stale  a key already let go while another is held
/// blank  nothing while a key is held
/// other  any other note
/// The first [_reaction] after each strike is not scored.
const _reaction = 0.15;

final _variants = <String, Tuner Function(int)>{
  'old': (sr) => Tuner(sampleRate: sr, followStrikes: false),
  'new': (sr) => Tuner(sampleRate: sr),
};

/// right, stale, blank, other, in 10 ms blocks.
List<int> _score(MapsItem item, String variant) {
  final wav = readWavMono(item.wav);
  final labels = readLabels(item.labels);
  final sr = wav.sampleRate, block = sr ~/ 100;
  final t = _variants[variant]!(sr);
  final c = [0, 0, 0, 0];
  final x = wav.samples;
  for (var i = 0; i + block <= x.length; i += block) {
    final r = t.process(Float32List.sublistView(x, i, i + block))?.pitch;
    final now = (i + block) / sr;
    final held = [for (final l in labels) if (l.onset <= now && now < l.offset) l];
    if (held.isEmpty) continue;
    final newest = held.map((l) => l.onset).reduce(math.max);
    if (now - newest < _reaction) continue;
    final chord = {for (final l in held) if (l.onset >= newest - 0.03) l.pitch};
    if (r == null) {
      c[2]++;
    } else if (chord.contains(r)) {
      c[0]++;
    } else if (!held.any((l) => l.pitch == r) && labels.any((l) => l.pitch == r && l.offset <= now)) {
      c[1]++;
    } else {
      c[3]++;
    }
  }
  t.dispose();
  return c;
}

void main() {
  final env = Platform.environment;
  final root = env['MAPS_DIR'] ?? '${env['HOME']}/datasets/maps';
  final sets = (env['MAPS_SETS'] ?? 'ENSTDkAm,ENSTDkCl').split(',');
  final only = RegExp(env['MAPS_ONLY'] ?? r'^ISOL (NO|ST|RE|CH|TR1|TR2)|^MUS');
  // A few files per category by default; MAPS_LIMIT=all only for a last validation.
  final limit = env['MAPS_LIMIT'] == 'all' ? null : int.tryParse(env['MAPS_LIMIT'] ?? '') ?? 10;

  test('tuner on MAPS', () async {
    var items = listMaps(root, sets).where((i) => only.hasMatch(i.category)).toList();
    if (items.isEmpty) fail('no MAPS recordings under $root for $sets');
    if (limit != null) {
      final by = <String, List<MapsItem>>{};
      for (final i in items) {
        by.putIfAbsent('${i.set} ${i.category}', () => []).add(i);
      }
      items = [
        for (final g in by.values)
          for (var k = 0; k < math.min(limit, g.length); k++) g[k * g.length ~/ math.min(limit, g.length)],
      ];
    }
    final totals = <String, List<int>>{};
    final queue = [for (final i in items) for (final v in _variants.keys) (i, v)];
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final (item, v) = queue.removeLast();
        final c = await Isolate.run(() {
          try {
            return _score(item, v);
          } on Object catch (e) {
            throw StateError('${item.name} $v: $e');
          }
        });
        for (final key in ['${item.set} | ${item.category}', '${item.set} | ALL']) {
          final sum = totals.putIfAbsent('$key | $v', () => [0, 0, 0, 0]);
          for (var k = 0; k < 4; k++) {
            sum[k] += c[k];
          }
        }
      }
    }

    await Future.wait([for (var i = 0; i < Platform.numberOfProcessors; i++) worker()]);
    String pct(int a, int n) => (100 * a / math.max(1, n)).toStringAsFixed(2).padLeft(6);
    stdout.writeln('| set | category | variant | right | stale | blank | other | blocks |');
    for (final k in totals.keys.toList()..sort()) {
      final c = totals[k]!, n = c.reduce((a, b) => a + b);
      final [set, cat, v] = k.split(' | ');
      stdout.writeln('| $set | $cat | $v | ${pct(c[0], n)} | ${pct(c[1], n)} | ${pct(c[2], n)} | ${pct(c[3], n)} | $n |');
    }
  }, timeout: Timeout.none);
}
