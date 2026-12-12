import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../native/bindings.dart';
import 'native_buffer.dart';

final _finalizer = NativeFinalizer(Native.addressOf<NativeFunction<Void Function(Pointer<Void>)>>(aiMpeDestroy));

/// Where the network runs. [cpu] is plain C (NEON on arm64, AVX2 on x64)
/// and the fallback of every other one.
enum MultiPitchBackend {
  cpu,

  /// NEON fp16 arithmetic, on arm64 cores that have it.
  cpuFp16,

  /// Core ML on iOS and macOS: Neural Engine, GPU or CPU as Core ML decides.
  coreMl,

  /// LiteRT GPU delegate on Android.
  liteRtGpu,

  /// LiteRT with Qualcomm's QNN delegate on the Hexagon NPU, where the app ships it.
  liteRtQnn,

  /// OpenGL ES 3.1 compute on Android and Linux: the front-end and the
  /// network both, their state kept on the GPU between hops.
  gles;

  /// The network form this backend reads besides the weights, by asset file name.
  String? get form => switch (this) {
    cpu || cpuFp16 || gles => null,
    coreMl => 'jit_mpe_s.mlpack',
    liteRtGpu || liteRtQnn => 'jit_mpe_s.tflite',
  };
}

/// How [MultiPitchModel.calibrate] chooses a backend.
class MultiPitchPreference {
  const MultiPitchPreference._(this.name) : backend = null;

  /// [backend] when it runs here and is [MultiPitchTiming.usable], approximate or not; else [fastest].
  const MultiPitchPreference.fixed(MultiPitchBackend this.backend) : name = 'fixed';

  /// Lowest median time per hop, among those that pass parity.
  static const fastest = MultiPitchPreference._('fastest');

  /// Least process CPU time per hop, among those that pass parity and whose paced p95 fits [budget].
  static const leastCpu = MultiPitchPreference._('leastCpu');

  final String name;
  final MultiPitchBackend? backend;

  /// A hop slower than this on an accelerator hands the session to the CPU step.
  Duration get budget => this == fastest ? const Duration(milliseconds: 10) : const Duration(milliseconds: 15);

  @override
  bool operator ==(Object other) => other is MultiPitchPreference && other.name == name && other.backend == backend;

  @override
  int get hashCode => Object.hash(name, backend);

  @override
  String toString() => backend == null ? name : '$name(${backend!.name})';
}

/// The JIT-MPE network with its decision biases and the head it reads per
/// deadline (assets/mpe, MIT, made by tool/export_mpe.py). Build it once and
/// share it: every [MultiPitchEstimator] made from it runs on [backend].
class MultiPitchModel {
  MultiPitchModel(this.weights, this.bias, this.heads, {this.forms = const {}});

  /// The files of assets/mpe by name; keys may be paths, only their last segment counts.
  factory MultiPitchModel.fromFiles(Map<String, Uint8List> files) {
    final byName = {for (final e in files.entries) e.key.split(RegExp(r'[/\\]')).last: e.value};
    Uint8List need(String name) => byName[name] ?? (throw FormatException('assets/mpe lacks $name'));
    final c = jsonDecode(utf8.decode(need('calibration.json'))) as Map<String, dynamic>;
    final delays = [for (final d in c['delays'] as List) d as int];
    if (delays.length != MultiPitchEstimator.delays.length) throw const FormatException('calibration heads');
    final bias = Float32List(MultiPitchEstimator.notes * delays.length);
    void fill(int low, int high, List<dynamic> values) {
      for (var p = low; p <= high; p++) {
        for (var h = 0; h < delays.length; h++) {
          bias[(p - MultiPitchEstimator.lowPitch) * delays.length + h] = (values[h] as num).toDouble();
        }
      }
    }

    fill(MultiPitchEstimator.lowPitch, MultiPitchEstimator.highPitch, c['global'] as List);
    for (final e in (c['registers'] as Map<String, dynamic>).entries) {
      final ends = e.key.split('-').map(int.parse).toList();
      fill(ends[0], ends[1], e.value as List);
    }
    final selection = jsonDecode(utf8.decode(need('head_selection.json'))) as Map<String, dynamic>;
    final clock = selection['scheduled_stale_hold'] as Map<String, dynamic>;
    return MultiPitchModel(
      need('jit_mpe_s.weights'),
      bias,
      {for (final e in clock.entries) int.parse(e.key): e.value as int},
      forms: {
        for (final b in MultiPitchBackend.values)
          if (b.form != null && byName[b.form] != null) b: byName[b.form]!,
      },
    );
  }

  factory MultiPitchModel.fromDirectory(String dir) => MultiPitchModel.fromFiles({
    for (final f in Directory(dir).listSync().whereType<File>()) f.path: f.readAsBytesSync(),
  });

  /// jit_mpe_s.weights, read by the CPU step.
  final Uint8List weights;

  /// Each accelerator backend's own form of the network.
  final Map<MultiPitchBackend, Uint8List> forms;

  /// Added to each logit, by pitch then head.
  final Float32List bias;

  /// Head delay in rows by deadline in ms.
  final Map<int, int> heads;

  /// Backend of the estimators made from now on; [calibrate] picks it.
  MultiPitchBackend backend = MultiPitchBackend.cpu;

  /// A hop slower than this on an accelerator hands the session to the CPU step.
  Duration budget = const Duration(milliseconds: 10);

  /// Backends that can run here: built in, loadable, and with their form present.
  List<MultiPitchBackend> get backends => [
    for (final b in MultiPitchBackend.values)
      if (aiMpeBackendAvailable(b.index) != 0 && (b.form == null || forms.containsKey(b))) b,
  ];

  /// The same network with other biases.
  MultiPitchModel withBias(Float32List bias) => MultiPitchModel(weights, bias, heads, forms: forms)
    ..backend = backend
    ..budget = budget;

  /// Picks [backend] for this device: each available backend runs [rows]
  /// hops of features, one every [pace] as in use; one whose logits stray
  /// from the CPU step's by [MultiPitchCalibration.tolerance] or more is only
  /// taken when [preference] names it and it is [MultiPitchTiming.usable];
  /// [preference] chooses and sets [budget]. With a
  /// [store] file the measurements are kept under [calibrationKey] and taken
  /// again when that changes; another [preference] re-picks from them. The
  /// store also marks the backend under test, so one that brings the app down
  /// is skipped from then on.
  /// Backends in [exclude] are neither run nor chosen: the player turned them off.
  Future<MultiPitchCalibration> calibrate({
    File? store,
    String appVersion = '',
    int rows = 60,
    Duration pace = const Duration(milliseconds: 20),
    Set<MultiPitchBackend> exclude = const {},
    MultiPitchPreference preference = MultiPitchPreference.fastest,
  }) async {
    final key = calibrationKey(appVersion: appVersion);
    final available = backends.where((b) => b == MultiPitchBackend.cpu || !exclude.contains(b)).toList();
    final saved = store == null ? null : _load(store);
    final results = <MultiPitchBackend, MultiPitchTiming>{};
    if (saved != null && saved.key == key) {
      // A store from before CPU time was measured is measured again.
      results.addAll({
        for (final e in saved.results.entries)
          if (e.value.error != null || e.value.cpuUs != null) e.key: e.value,
      });
      final crashed = saved.pending;
      if (crashed != null && crashed != MultiPitchBackend.cpu) {
        results[crashed] = const MultiPitchTiming(error: 'crashed during calibration');
      }
    }
    final measured = available.every(results.containsKey);
    Float32List? reference;
    for (final b in [MultiPitchBackend.cpu, ...available.where((b) => b != MultiPitchBackend.cpu)]) {
      if (measured || (b != MultiPitchBackend.cpu && results.containsKey(b))) continue;
      if (store != null) _save(store, MultiPitchCalibration(key, MultiPitchBackend.cpu, results, pending: b));
      final w = weights, f = forms[b], paceUs = pace.inMicroseconds;
      final run = await Isolate.run(() => _run(w, f, b, rows, paceUs));
      final logits = run.logits;
      if (logits == null) {
        results[b] = MultiPitchTiming(error: run.error);
        continue;
      }
      final want = reference ??= logits;
      var parity = 0.0;
      for (var i = 0; i < logits.length; i++) {
        parity = math.max(parity, (logits[i] - want[i]).abs());
      }
      final warm = math.min(5, rows - 1);
      final t = run.ns.sublist(warm)..sort();
      final cpu = run.cpuNs.sublist(warm);
      results[b] = MultiPitchTiming(
        parity: parity,
        medianUs: t[t.length ~/ 2] / 1000,
        p95Us: t[t.length * 95 ~/ 100] / 1000,
        cpuUs: cpu.reduce((a, c) => a + c) / cpu.length / 1000,
      );
    }
    final chosen = choose(results, available, preference);
    budget = chosen == preference.backend || preference.backend == null
        ? preference.budget
        : MultiPitchPreference.fastest.budget;
    final calibration = MultiPitchCalibration(key, chosen, results);
    backend = chosen;
    if (store != null) _save(store, calibration);
    return calibration;
  }

  /// The backend [preference] takes from [results] among [available] ones.
  static MultiPitchBackend choose(
    Map<MultiPitchBackend, MultiPitchTiming> results,
    List<MultiPitchBackend> available,
    MultiPitchPreference preference,
  ) {
    final fixed = preference.backend;
    if (fixed != null) {
      return available.contains(fixed) && (results[fixed]?.usable ?? false)
          ? fixed
          : choose(results, available, MultiPitchPreference.fastest);
    }
    final passing = {
      for (final e in results.entries)
        if (available.contains(e.key) && e.value.passes) e.key: e.value,
    };
    if (passing.isEmpty) return MultiPitchBackend.cpu;
    if (preference == MultiPitchPreference.leastCpu) {
      final fits = passing.entries.where(
        (e) =>
            e.key == MultiPitchBackend.cpu ||
            (e.value.cpuUs != null && e.value.p95Us <= preference.budget.inMicroseconds),
      );
      if (fits.isNotEmpty) {
        return fits
            .reduce((a, b) => (a.value.cpuUs ?? double.infinity) <= (b.value.cpuUs ?? double.infinity) ? a : b)
            .key;
      }
    }
    return passing.entries.reduce((a, b) => a.value.medianUs <= b.value.medianUs ? a : b).key;
  }

  /// What a stored calibration holds for: device, OS, [appVersion] and model files.
  String calibrationKey({String appVersion = ''}) => [
    MultiPitchEstimator.device,
    Platform.operatingSystem,
    Platform.operatingSystemVersion,
    appVersion,
    _fingerprint(weights),
    for (final e in forms.entries) '${e.key.name}:${_fingerprint(e.value)}',
    // A backend downloaded later (the NPU module) makes the choice stale.
    backends.map((b) => b.name).join(','),
  ].join(' | ');

  static MultiPitchCalibration? _load(File store) {
    try {
      return MultiPitchCalibration.fromJson(jsonDecode(store.readAsStringSync()) as Map<String, dynamic>);
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  static void _save(File store, MultiPitchCalibration c) {
    try {
      store.parent.createSync(recursive: true);
      store.writeAsStringSync(jsonEncode(c.toJson()), flush: true);
    } on FileSystemException {
      // Measured again next time.
    }
  }

  static String _fingerprint(Uint8List b) {
    var h = 0xcbf29ce484222325;
    for (var i = 0; i < b.length; i += 97) {
      h = ((h ^ b[i]) * 0x100000001b3) & 0x7fffffffffffffff;
    }
    return '${b.length}-${h.toRadixString(36)}';
  }
}

/// One backend's calibration run.
class MultiPitchTiming {
  const MultiPitchTiming({this.parity = double.infinity, this.medianUs = 0, this.p95Us = 0, this.cpuUs, this.error});

  factory MultiPitchTiming.fromJson(Map<String, dynamic> j) => MultiPitchTiming(
    parity: (j['parity'] as num?)?.toDouble() ?? double.infinity,
    medianUs: (j['median_us'] as num?)?.toDouble() ?? 0,
    p95Us: (j['p95_us'] as num?)?.toDouble() ?? 0,
    cpuUs: (j['cpu_us'] as num?)?.toDouble(),
    error: j['error'] as String?,
  );

  /// Largest logit difference from the CPU step.
  final double parity;
  final double medianUs;
  final double p95Us;

  /// Process CPU time per paced hop, the backend's own threads included.
  final double? cpuUs;

  /// Why it did not run, if it did not.
  final String? error;

  /// Ran, and its logits match the CPU step's.
  bool get passes => error == null && parity < MultiPitchCalibration.tolerance;

  /// Ran, and its logits are near enough the CPU step's for the player to choose it.
  bool get usable => error == null && parity < MultiPitchCalibration.sanity;

  /// Usable, but only close to the CPU step: fp16 arithmetic, for one.
  bool get approximate => usable && !passes;

  Map<String, dynamic> toJson() => {
    if (parity.isFinite) 'parity': parity,
    'median_us': medianUs,
    'p95_us': p95Us,
    if (cpuUs != null) 'cpu_us': cpuUs,
    if (error != null) 'error': error,
  };

  @override
  String toString() =>
      error ??
      'parity ${parity.toStringAsExponential(1)}, median ${medianUs.round()} us, p95 ${p95Us.round()} us'
          '${cpuUs == null ? '' : ', cpu ${cpuUs!.round()} us'}';
}

/// What [MultiPitchModel.calibrate] measured and chose.
class MultiPitchCalibration {
  const MultiPitchCalibration(this.key, this.chosen, this.results, {this.pending});

  factory MultiPitchCalibration.fromJson(Map<String, dynamic> j) =>
      MultiPitchCalibration(j['key'] as String, MultiPitchBackend.values.byName(j['chosen'] as String), {
        for (final e in (j['results'] as Map<String, dynamic>).entries)
          MultiPitchBackend.values.byName(e.key): MultiPitchTiming.fromJson(e.value as Map<String, dynamic>),
      }, pending: j['pending'] == null ? null : MultiPitchBackend.values.byName(j['pending'] as String));

  /// Largest logit difference from the CPU step a backend may show to be chosen on its own.
  static const tolerance = 1e-3;

  /// Largest one a backend the player picks may show; past it the backend is broken (the Adreno
  /// bitfieldReverse bug put logits about 48 off).
  static const sanity = 0.2;

  /// Device, OS, app version and model the choice holds for.
  final String key;
  final MultiPitchBackend chosen;
  final Map<MultiPitchBackend, MultiPitchTiming> results;

  /// The backend being measured when this was stored, if the run did not end.
  final MultiPitchBackend? pending;

  Map<String, dynamic> toJson() => {
    'key': key,
    'chosen': chosen.name,
    if (pending != null) 'pending': pending!.name,
    'results': {for (final e in results.entries) e.key.name: e.value.toJson()},
  };
}

/// Features in the range the front-end gives, the same on every device.
Float32List _probe(int rows) {
  final r = math.Random(11);
  return Float32List.fromList([for (var i = 0; i < rows * 2 * MultiPitchEstimator.bands; i++) 6 * r.nextDouble()]);
}

/// The network alone on [_probe] features, a hop every [paceUs]: logits of
/// every hop, the time each took and the process CPU time each hop used.
({Float32List? logits, List<int> ns, List<int> cpuNs, String? error}) _run(
  Uint8List weights,
  Uint8List? form,
  MultiPitchBackend backend,
  int rows,
  int paceUs,
) {
  const out = MultiPitchEstimator.notes * 5;
  final h = _create(weights, form, backend, 44100);
  if (h == nullptr || aiMpeBackend(h) != backend.index) {
    if (h != nullptr) aiMpeDestroy(h);
    return (logits: null, ns: const <int>[], cpuNs: const <int>[], error: 'did not open');
  }
  final n = rows * 2 * MultiPitchEstimator.bands;
  final x = calloc<Float>(n), logits = calloc<Float>(rows * out), ns = calloc<Int64>(rows), cpu = calloc<Int64>(rows);
  try {
    x.asTypedList(n).setAll(0, _probe(rows));
    final done = aiMpeRun(h, x, rows, logits, ns, paceUs, cpu);
    if (done < rows) return (logits: null, ns: const <int>[], cpuNs: const <int>[], error: 'failed at hop $done');
    return (
      logits: Float32List.fromList(logits.asTypedList(rows * out)),
      ns: ns.asTypedList(rows).toList(),
      cpuNs: cpu.asTypedList(rows).toList(),
      error: null,
    );
  } finally {
    aiMpeDestroy(h);
    calloc.free(x);
    calloc.free(logits);
    calloc.free(ns);
    calloc.free(cpu);
  }
}

Pointer<Void> _create(Uint8List weights, Uint8List? form, MultiPitchBackend backend, int sampleRate) {
  final w = calloc<Uint8>(weights.length);
  final f = form == null ? nullptr : calloc<Uint8>(form.length);
  try {
    w.asTypedList(weights.length).setAll(0, weights);
    if (form != null) f.asTypedList(form.length).setAll(0, form);
    return aiMpeCreate(w, weights.length, f, form?.length ?? 0, backend.index, sampleRate);
  } finally {
    calloc.free(w);
    if (f != nullptr) calloc.free(f);
  }
}

/// Which of the 88 piano pitches sound, every 20 ms, from raw sample blocks
/// of any rate. Native, on the model's [MultiPitchModel.backend] unless
/// [backend] says otherwise; a failure or a slow hop moves it to the CPU.
class MultiPitchEstimator implements Finalizable {
  MultiPitchEstimator(MultiPitchModel model, {this.sampleRate = 48000, MultiPitchBackend? backend}) {
    final b = backend ?? model.backend;
    _handle = _create(model.weights, model.forms[b], b, sampleRate);
    if (_handle == nullptr) throw StateError('multi-pitch estimator not loaded');
    _finalizer.attach(this, _handle, detach: this);
    if (b != MultiPitchBackend.cpu) aiMpeSetBudget(_handle, model.budget.inMicroseconds);
    aiMpeSetCalibration(_handle, _in.copyIn(model.bias));
    final ms = calloc<Int32>(model.heads.length), delay = calloc<Int32>(model.heads.length);
    var i = 0;
    for (final e in model.heads.entries) {
      ms[i] = e.key;
      delay[i++] = e.value;
    }
    aiMpeSetHeads(_handle, ms, delay, model.heads.length);
    calloc.free(ms);
    calloc.free(delay);
  }

  /// The estimator can run here.
  static bool get available => aiMpeAvailable() != 0;

  /// The device as calibration keys it: model, and on Android the OS build.
  static String get device {
    final p = calloc<Uint8>(512);
    try {
      return utf8.decode(p.asTypedList(aiMpeDevice(p.cast(), 512)), allowMalformed: true);
    } finally {
      calloc.free(p);
    }
  }

  static const lowPitch = 21;
  static const highPitch = 108;
  static const notes = highPitch - lowPitch + 1;
  static const bands = 300;

  /// Rows behind the newest that each head answers for.
  static const delays = [0, 1, 2, 4, 8];

  /// Rows kept for [readRow].
  static const history = 64;

  final int sampleRate;
  late final Pointer<Void> _handle;
  final _in = NativeFloats();
  final _out = NativeFloats();
  bool _disposed = false;

  /// Where the network runs now: the backend asked for, or [MultiPitchBackend.cpu]
  /// once it failed to open, failed or ran over budget.
  MultiPitchBackend get backend {
    _check();
    return MultiPitchBackend.values[aiMpeBackend(_handle)];
  }

  /// Feeds samples; returns how many 20 ms rows they completed.
  int push(Float32List samples) {
    _check();
    return samples.isEmpty ? 0 : aiMpePush(_handle, _in.copyIn(samples), samples.length);
  }

  int get rows => aiMpeRows(_handle);

  /// First pushed sample past [row].
  int rowEnd(int row) => aiMpeRowEnd(_handle, row);

  /// Last row ending at or before [sample], -1 for none.
  int rowEndingBy(int sample) {
    var r = (sample * 44100 / sampleRate / 882).floor();
    while (r >= 0 && rowEnd(r) > sample) {
      r--;
    }
    return r;
  }

  /// Margin of every pitch from [lowPitch] (sounding from 0 up) for the newest
  /// row a [deadline] allows, by the head selected for it; null before then.
  ({int row, Float32List margins})? read(Duration deadline) {
    _check();
    final p = _out.ensure(notes);
    final row = aiMpeRead(_handle, deadline.inMilliseconds, p);
    return row < 0 ? null : (row: row, margins: Float32List.fromList(p.asTypedList(notes)));
  }

  /// Margins of [row] as the head [delay] rows behind gives them; null when
  /// that is not known yet or no longer kept.
  Float32List? readRow(int row, {int delay = 0}) {
    _check();
    final p = _out.ensure(notes);
    return aiMpeReadRow(_handle, row, delay, p) == 0 ? null : Float32List.fromList(p.asTypedList(notes));
  }

  /// Network input of the newest row: [bands] of the 85 ms window, then of the 341 ms one.
  Float32List features() {
    _check();
    final p = _out.ensure(2 * bands);
    return Float32List.fromList(p.asTypedList(aiMpeFeatures(_handle, p)));
  }

  void _check() {
    if (_disposed) throw StateError('MultiPitchEstimator used after dispose');
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _finalizer.detach(this);
    aiMpeDestroy(_handle);
    _in.free();
    _out.free();
  }
}
