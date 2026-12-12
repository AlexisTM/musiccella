import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/maps.dart';

void main() {
  final model = MultiPitchModel.fromDirectory('assets/mpe');

  Set<int> sounding(MultiPitchEstimator e) {
    final wav = readWavMono('test/fixtures/mpe/chord.wav');
    e.push(Float32List.sublistView(wav.samples, 0, (0.7 * wav.sampleRate).round()));
    final m = e.read(Duration.zero)!.margins;
    return {
      for (var p = 0; p < m.length; p++)
        if (m[p] >= 0) p + MultiPitchEstimator.lowPitch,
    };
  }

  test('the CPU step is there everywhere and the default', () {
    expect(model.backends, contains(MultiPitchBackend.cpu));
    expect(model.backend, MultiPitchBackend.cpu);
    final e = MultiPitchEstimator(model, sampleRate: 44100);
    addTearDown(e.dispose);
    expect(e.backend, MultiPitchBackend.cpu);
  });

  test('a backend that cannot run here leaves the CPU step in charge', () {
    final missing = MultiPitchBackend.values.firstWhere((b) => !model.backends.contains(b));
    final e = MultiPitchEstimator(model, sampleRate: 44100, backend: missing);
    addTearDown(e.dispose);
    expect(e.backend, MultiPitchBackend.cpu);
    expect(sounding(e), {48, 55, 64});
  });

  test('calibration picks a backend within parity and keeps it for this device', () async {
    final dir = Directory.systemTemp.createTempSync('mpe_calibration');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = File('${dir.path}/mpe.json');
    final first = await model.calibrate(store: store, appVersion: '1');
    expect(first.results.keys, unorderedEquals(model.backends));
    expect(first.results[MultiPitchBackend.cpu]!.parity, 0);
    expect(first.results[first.chosen]!.parity, lessThan(MultiPitchCalibration.tolerance));
    expect(model.backend, first.chosen);
    stdout.writeln('mpe calibration on ${MultiPitchEstimator.device}: ${first.results}');

    final again = MultiPitchModel.fromDirectory('assets/mpe');
    final kept = await again.calibrate(store: store, appVersion: '1');
    expect(jsonEncode(kept.toJson()), jsonEncode(first.toJson()));
    expect(again.backend, first.chosen);

    final updated = await again.calibrate(store: store, appVersion: '2');
    expect(updated.key, isNot(first.key));
  });

  test('a backend that brought the app down mid-calibration is never tried again', () async {
    final dir = Directory.systemTemp.createTempSync('mpe_calibration');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = File('${dir.path}/mpe.json');
    final m = MultiPitchModel.fromDirectory('assets/mpe');
    final key = m.calibrationKey(appVersion: '1');
    store.writeAsStringSync(
      jsonEncode(
        MultiPitchCalibration(key, MultiPitchBackend.cpu, const {}, pending: MultiPitchBackend.liteRtGpu).toJson(),
      ),
    );
    final c = await m.calibrate(store: store, appVersion: '1');
    expect(c.results[MultiPitchBackend.liteRtGpu]!.error, 'crashed during calibration');
    expect(c.chosen, isNot(MultiPitchBackend.liteRtGpu));
    expect(c.pending, isNull);
    expect(
      MultiPitchCalibration.fromJson(jsonDecode(store.readAsStringSync()) as Map<String, dynamic>).pending,
      isNull,
    );
  });

  test('a saved choice is measured again when a backend it never ran is allowed, and the CPU step stays in', () async {
    final dir = Directory.systemTemp.createTempSync('mpe_calibration');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = File('${dir.path}/mpe.json');
    final m = MultiPitchModel.fromDirectory('assets/mpe');
    store.writeAsStringSync(
      jsonEncode(MultiPitchCalibration(m.calibrationKey(appVersion: '1'), MultiPitchBackend.cpu, const {}).toJson()),
    );
    final c = await m.calibrate(store: store, appVersion: '1', exclude: {MultiPitchBackend.cpu});
    expect(c.results.keys, containsAll(m.backends));
    expect(c.results[MultiPitchBackend.cpu]!.parity, 0);
    expect(c.results[c.chosen]!.parity, lessThan(MultiPitchCalibration.tolerance));
  });

  group('preference', () {
    const cpu = MultiPitchBackend.cpu, gles = MultiPitchBackend.gles, gpu = MultiPitchBackend.liteRtGpu;
    const results = {
      cpu: MultiPitchTiming(parity: 0, medianUs: 3000, p95Us: 3500, cpuUs: 3000),
      gles: MultiPitchTiming(parity: 1e-5, medianUs: 3500, p95Us: 9000, cpuUs: 800),
      gpu: MultiPitchTiming(parity: 1e-5, medianUs: 14000, p95Us: 16000, cpuUs: 500),
    };
    const all = [cpu, gles, gpu];

    test('fastest takes the lowest median, least CPU the lowest CPU time within the budget', () {
      expect(MultiPitchModel.choose(results, all, MultiPitchPreference.fastest), cpu);
      expect(MultiPitchModel.choose(results, all, MultiPitchPreference.leastCpu), gles);
      expect(MultiPitchModel.choose(results, [cpu, gpu], MultiPitchPreference.leastCpu), cpu);
    });

    test('a fixed backend needs only the sanity gate; missing or broken falls back to the fastest', () {
      expect(MultiPitchModel.choose(results, all, const MultiPitchPreference.fixed(gpu)), gpu);
      expect(MultiPitchModel.choose(results, [cpu, gpu], const MultiPitchPreference.fixed(gles)), cpu);
      final near = {...results, gles: const MultiPitchTiming(parity: 0.1, medianUs: 1, p95Us: 1, cpuUs: 1)};
      expect(near[gles]!.approximate, isTrue);
      expect(MultiPitchModel.choose(near, all, const MultiPitchPreference.fixed(gles)), gles);
      final broken = {...results, gles: const MultiPitchTiming(parity: 48, medianUs: 1, p95Us: 1, cpuUs: 1)};
      expect(broken[gles]!.usable, isFalse);
      expect(MultiPitchModel.choose(broken, all, const MultiPitchPreference.fixed(gles)), cpu);
    });

    test('Automatic and Battery saver never take an approximate backend', () {
      final near = {...results, gles: const MultiPitchTiming(parity: 0.1, medianUs: 1, p95Us: 1, cpuUs: 1)};
      expect(MultiPitchModel.choose(near, all, MultiPitchPreference.fastest), cpu);
      expect(MultiPitchModel.choose(near, all, MultiPitchPreference.leastCpu), cpu);
    });

    test('budgets: 10 ms for the fastest, 15 ms otherwise', () {
      expect(MultiPitchPreference.fastest.budget, const Duration(milliseconds: 10));
      expect(MultiPitchPreference.leastCpu.budget, const Duration(milliseconds: 15));
      expect(const MultiPitchPreference.fixed(gles).budget, const Duration(milliseconds: 15));
    });

    test('another preference re-picks from the store without measuring; CPU time is stored', () async {
      final dir = Directory.systemTemp.createTempSync('mpe_calibration');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = File('${dir.path}/mpe.json');
      final m = MultiPitchModel.fromDirectory('assets/mpe');
      final first = await m.calibrate(store: store, appVersion: '1', rows: 12, pace: const Duration(milliseconds: 2));
      expect(first.results[cpu]!.cpuUs, greaterThan(0));
      final stored = jsonDecode(store.readAsStringSync()) as Map<String, dynamic>;
      expect((stored['results'] as Map)['cpu'], contains('cpu_us'));

      final crafted = {
        for (final b in m.backends) b: MultiPitchTiming(parity: 0, medianUs: 7, p95Us: 7, cpuUs: b == cpu ? 9 : 1),
      };
      store.writeAsStringSync(jsonEncode(MultiPitchCalibration(first.key, cpu, crafted).toJson()));
      final picked = await m.calibrate(store: store, appVersion: '1', preference: MultiPitchPreference.leastCpu);
      expect(picked.results[cpu]!.medianUs, 7);
      expect(picked.chosen, m.backends.length > 1 ? isNot(cpu) : cpu);
      expect(m.budget, const Duration(milliseconds: 15));
    });

    test('a store without CPU time is measured again', () async {
      final dir = Directory.systemTemp.createTempSync('mpe_calibration');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = File('${dir.path}/mpe.json');
      final m = MultiPitchModel.fromDirectory('assets/mpe');
      final old = {for (final b in m.backends) b: const MultiPitchTiming(parity: 0, medianUs: 7, p95Us: 7)};
      store.writeAsStringSync(jsonEncode(MultiPitchCalibration(m.calibrationKey(appVersion: '1'), cpu, old).toJson()));
      final c = await m.calibrate(store: store, appVersion: '1', rows: 12, pace: const Duration(milliseconds: 2));
      expect(c.results[cpu]!.cpuUs, isNotNull);
      expect(c.results[cpu]!.medianUs, isNot(7));
    });
  });
}
