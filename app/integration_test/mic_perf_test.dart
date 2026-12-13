import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audio_io/audio_io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sonivella/state/mic_detection.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Mic detection cost on a real device. Run with tool/mic_perf.sh:
/// `PERF=bench` measures each part as fast as it goes, `PERF=sustain` runs one
/// detection mode in real time for `MINUTES` through the app's mic pipeline with the engine playing.
const perf = String.fromEnvironment('PERF', defaultValue: 'bench');
const mode = String.fromEnvironment('MODE', defaultValue: 'standard');
const minutes = int.fromEnvironment('MINUTES', defaultValue: 10);

/// The processor setting calibration follows, as stored: `auto`, `battery`, a backend name; empty is the default.
const mpePref = String.fromEnvironment('MPE_PREF');
const rate = 48000;

/// A chord of 1 to 4 piano-like notes every half second, with what is expected when.
class Music {
  Music(double seconds) : samples = Float32List((seconds * rate).round()) {
    final rng = math.Random(11);
    const every = rate ~/ 2;
    for (var at = 0; at + every <= samples.length; at += every) {
      final base = 40 + rng.nextInt(30);
      final chord = {
        for (var i = 0; i < 1 + rng.nextInt(4); i++) base + [0, 4, 7, 12, 16][i],
      };
      chords.add((at, chord));
      for (final p in chord) {
        final f0 = 440 * math.pow(2, (p - 69) / 12);
        for (var k = 1; k <= 8 && k * f0 < 0.45 * rate; k++) {
          final w = 2 * math.pi * k * f0 / rate, decay = math.exp(-(2.0 + k) / rate);
          var amp = 0.08 / k, c = math.cos(w), s = math.sin(w), re = 1.0, im = 0.0;
          for (var i = 0; i < every; i++) {
            samples[at + i] += amp * im * math.min(1, i / 144);
            final nr = re * c - im * s;
            im = re * s + im * c;
            re = nr;
            amp *= decay;
          }
        }
      }
    }
  }

  final Float32List samples;
  final List<(int, Set<int>)> chords = [];
}

/// Median, 95th and 99th percentile and worst of a list of microseconds.
Map<String, double> stats(List<int> us) {
  final s = [...us]..sort();
  double q(double p) => s.isEmpty ? 0 : s[math.min(s.length - 1, (p * s.length).floor())].toDouble();
  return {'n': s.length.toDouble(), 'median_us': q(0.5), 'p95_us': q(0.95), 'p99_us': q(0.99), 'max_us': q(1)};
}

/// utime + stime of this process in clock ticks (100 per second on Android).
int cpuTicks() {
  final f = File('/proc/self/stat').readAsStringSync();
  final fields = f.substring(f.lastIndexOf(')') + 2).split(' ');
  return int.parse(fields[11]) + int.parse(fields[12]);
}

/// utime + stime per thread name, summed over threads of the same name.
Map<String, int> threadTicks() {
  final out = <String, int>{};
  for (final t in Directory('/proc/self/task').listSync().whereType<Directory>()) {
    try {
      final f = File('${t.path}/stat').readAsStringSync();
      final name = f.substring(f.indexOf('(') + 1, f.lastIndexOf(')'));
      final fields = f.substring(f.lastIndexOf(')') + 2).split(' ');
      out[name] = (out[name] ?? 0) + int.parse(fields[11]) + int.parse(fields[12]);
    } on Object {
      // The thread ended meanwhile.
    }
  }
  return out;
}

Map<String, double> temperatures() {
  final out = <String, double>{};
  for (final z in Directory('/sys/class/thermal').listSync().whereType<Directory>()) {
    if (!z.path.contains('thermal_zone')) continue;
    try {
      final type = File('${z.path}/type').readAsStringSync().trim();
      final t = double.parse(File('${z.path}/temp').readAsStringSync().trim());
      // Millidegrees on most kernels, tenths on some.
      out[type] = t > 1000 ? t / 1000 : (t > 150 ? t / 10 : t);
    } on Object {
      // Some zones are not readable by apps.
    }
  }
  return out;
}

Future<MultiPitchModel> loadModel() async {
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  const dir = 'assets/mpe/';
  return MultiPitchModel.fromFiles({
    for (final a in manifest.listAssets().where((a) => a.startsWith(dir)))
      a.substring(dir.length): (await rootBundle.load(a)).buffer.asUint8List(),
  });
}

/// `idle` runs everything but the detector: the engine, the timer, the harness, for a baseline.
NoteDetector? detector(String mode, MultiPitchModel model) {
  if (mode == 'idle') return null;
  final ai = mode != 'standard';
  if (ai) model.backend = MultiPitchBackend.values.byName(mode.substring(3));
  return NoteDetector(
    sampleRate: rate,
    tuning: NoteDetectorTuning.forResponse(
      MicResponse.fast,
      detection: ai ? MicDetection.ai : MicDetection.standard,
      aiDeadlineMs: 100,
    ),
    mpeModel: ai ? model : null,
  );
}

/// Runs [music] through [d] in 10 ms blocks, as MicStream hands them over.
List<int> detect(NoteDetector d, Music music, {int? until}) {
  final times = <int>[];
  final sw = Stopwatch();
  var next = 0;
  const block = rate ~/ 100;
  final end = until ?? music.samples.length;
  for (var at = 0; at + block <= end; at += block) {
    while (next < music.chords.length && music.chords[next].$1 <= at + (0.06 * rate).round()) {
      d.setExpected(music.chords[next++].$2);
    }
    sw
      ..reset()
      ..start();
    d.process(Float32List.sublistView(music.samples, at, at + block));
    times.add(sw.elapsedMicroseconds);
  }
  return times;
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('mic detection performance: $perf', (tester) async {
    final report = <String, Object?>{
      'device': MultiPitchEstimator.device,
      'os': Platform.operatingSystemVersion,
      'cpus': Platform.numberOfProcessors,
    };
    await tester.runAsync(() async {
      final model = await loadModel();
      report['backends'] = [for (final b in model.backends) b.name];
      if (perf == 'bench') {
        final store = File('${Directory.systemTemp.path}/mpe_perf.json');
        if (store.existsSync()) store.deleteSync();
        final stored = mpePref.isEmpty ? null : mpePref;
        final cal = await model.calibrate(store: store, preference: micProcessorPreference(stored));
        report['calibration'] = cal.toJson();
        report['preference'] = mpePref.isEmpty ? 'default' : mpePref;
        report['budget_ms'] = model.budget.inMilliseconds;
        report['picks'] = {
          for (final (name, setting) in [('default', null), ('auto', 'auto'), ('battery', 'battery')])
            name: MultiPitchModel.choose(cal.results, model.backends, micProcessorPreference(setting)).name,
        };

        final music = Music(30);
        final estimators = <String, Object>{};
        for (final b in model.backends) {
          final e = MultiPitchEstimator(model, sampleRate: rate, backend: b);
          final times = <int>[];
          final sw = Stopwatch();
          const hop = rate ~/ 50;
          for (var at = 0; at + hop <= music.samples.length; at += hop) {
            sw
              ..reset()
              ..start();
            e.push(Float32List.sublistView(music.samples, at, at + hop));
            times.add(sw.elapsedMicroseconds);
          }
          estimators[b.name] = {...stats(times.skip(10).toList()), 'ran_on': e.backend.name};
          e.dispose();
        }
        report['estimator_per_20ms_hop'] = estimators;

        final detectors = <String, Object>{};
        for (final m in ['standard', for (final b in model.backends) 'ai-${b.name}']) {
          final d = detector(m, model)!;
          final wall = Stopwatch()..start();
          final times = detect(d, music);
          wall.stop();
          detectors[m] = {
            ...stats(times.skip(20).toList()),
            'realtime_factor': music.samples.length / rate / (wall.elapsedMicroseconds / 1e6),
          };
          d.dispose();
        }
        report['detector_per_10ms_block'] = detectors;
      } else {
        final music = Music(60);
        // Screen on, as KeepAwake holds it while the player shows; the run unplugs the charger in software.
        await WakelockPlus.enable();
        if (mode != 'idle') {
          // tool/mic_perf.sh grants it over adb once the app is installed.
          while (!await Permission.microphone.isGranted) {
            await Future<void>.delayed(const Duration(milliseconds: 200));
          }
        }
        // tool/mic_perf.sh lights the screen now: the wake lock only keeps a lit one on.
        debugPrint('MIC_PERF_START');
        final engine = await AudioEngine.start(sampleRate: rate);
        // The app's own pipeline: the engine plays, the mic hears it, MicStream takes the own sound out and detects.
        MicStream? mic;
        final polls = <int>[];
        var polled = 0;
        if (mode != 'idle') {
          mic = await engine.openMic();
          final ai = mode != 'standard';
          if (ai) model.backend = MultiPitchBackend.values.byName(mode.substring(3));
          mic
            ..setDetection(ai ? MicDetection.ai : MicDetection.standard, aiDeadlineMs: 100, model: ai ? model : null)
            ..onPoll = (us, n) {
              if (n == 0) return;
              polls.add(us);
              polled += n;
            };
        }
        final gaps = <int>[];
        var lastTick = 0;
        final temps = <Map<String, double>>[temperatures()];
        var at = 0, chord = 0;
        const block = rate ~/ 100;
        final ticks0 = cpuTicks();
        final threads0 = threadTicks();
        final wall = Stopwatch()..start();
        final xruns0 = engine.xruns;
        final done = Completer<void>();
        final tempTimer = Timer.periodic(const Duration(seconds: 30), (_) => temps.add(temperatures()));
        final timer = Timer.periodic(const Duration(milliseconds: 10), (_) {
          final now = wall.elapsedMicroseconds;
          if (lastTick > 0) gaps.add(now - lastTick);
          lastTick = now;
          if (at + block > music.samples.length) {
            at = 0;
            chord = 0;
          }
          while (chord < music.chords.length && music.chords[chord].$1 <= at + (0.06 * rate).round()) {
            final (start, notes) = music.chords[chord++];
            mic?.setExpected(notes);
            if (start >= at) {
              for (final p in notes) {
                engine.synth.noteOnAtFrame(p, 80, 0);
              }
            }
          }
          at += block;
          if (wall.elapsed >= const Duration(minutes: minutes)) done.complete();
        });
        await done.future;
        timer.cancel();
        tempTimer.cancel();
        wall.stop();
        final ticks = cpuTicks() - ticks0;
        final threads = threadTicks();
        final seconds = wall.elapsedMicroseconds / 1e6;
        report['sustain'] = {
          'mode': mode,
          'minutes': minutes,
          'ran_on': model.backend.name,
          // One poll of the mic worker handles what the mic delivered since the last, about one 10 ms block.
          'per_poll': stats(polls),
          'samples_per_poll': polls.isEmpty ? 0 : polled / polls.length,
          // A 10 ms timer on the UI isolate, which no longer polls the mic: a longer gap is a frame held up.
          'tick_gap': stats(gaps),
          'tick_gaps_over_20ms': gaps.where((g) => g > 20000).length,
          'cpu_percent_of_one_core': 100 * ticks / 100 / seconds,
          // Threads still alive at the end; a thread that came and went is in the total only.
          'cpu_percent_by_thread': {
            for (final e in threads.entries)
              if (e.value - (threads0[e.key] ?? 0) > 0) e.key: (e.value - (threads0[e.key] ?? 0)) / seconds,
          },
          'xruns': xruns0 == null ? null : engine.xruns! - xruns0,
          'audio_backend': engine.backend,
          'temperatures_every_30s': temps,
        };
        await engine.dispose();
        (report['sustain']! as Map<String, Object?>)['wakelock_held'] = await WakelockPlus.enabled;
        await WakelockPlus.disable();
        // tool/mic_perf.sh reads the app's power estimate now, before flutter drive uninstalls it.
        debugPrint('MIC_PERF_DONE');
        await Future<void>.delayed(const Duration(seconds: 20));
      }
    });
    binding.reportData = report;
  }, timeout: const Timeout(Duration(minutes: 60)));
}
