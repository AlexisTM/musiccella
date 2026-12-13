import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_io/audio_io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:midi_io/midi_io.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';

import '../data/repositories.dart';
import '../platform/device_info.dart';
import '../platform/midi_hardware.dart';
import 'guitar.dart';
import 'metronome.dart';
import 'mic_detection.dart';
import 'mic_response.dart';
import 'mpe_component.dart' deferred as mpe_component;
import 'mpe_npu_qualcomm_component.dart' deferred as mpe_npu_qualcomm_component;
import 'providers.dart';
import 'sounds.dart';

/// One [MasterClock] shared by MIDI, mic and the session. A session points
/// it at the audio clock or at the monotonic clock (7.6).
class ClockHub implements MasterClock {
  ClockHub(this.current);
  MasterClock current;

  @override
  Timestamp now() => current.now();
  @override
  Timestamp fromMonotonicNanos(int nanos) => current.fromMonotonicNanos(nanos);
  @override
  int toMonotonicNanos(Timestamp t) => current.toMonotonicNanos(t);
}

final monotonicClockProvider = Provider<MasterClock>((ref) => MonotonicClock());
final clockHubProvider = Provider<ClockHub>((ref) => ClockHub(ref.watch(monotonicClockProvider)));

const bundledSoundAsset = 'assets/sounds/piano.sf3';

/// Byte size of [bundledSoundAsset]; update it with the asset.
const bundledSoundBytes = 5350664;

/// Starts the native engine once and loads the selected sound.
class AudioService {
  AudioService(this._ref) {
    _ref.listen(currentSoundProvider, (_, next) {
      if (next case AsyncData(:final value)) _follow(value.sound);
    });
  }
  final Ref _ref;
  AudioEngine? _engine;
  Future<AudioEngine>? _starting;
  bool _disposed = false;
  String? _fontId;
  Future<void> _queue = Future.value();
  Object? _lastPick;
  String? _sound;
  String? _pending;

  /// Runs just before a starting engine becomes ready.
  @visibleForTesting
  Future<void> Function()? beforeReady;

  AudioEngine? get engine => _engine;

  /// The sound last applied to the engine.
  @visibleForTesting
  String? get sound => _sound;

  /// Completes once queued sound changes are applied.
  @visibleForTesting
  Future<void> get settled => _queue;

  Future<AudioEngine> ensure() {
    if (_disposed) return Future.error(StateError('AudioService is disposed'));
    return _starting ??= _start().catchError((Object e) {
      _starting = null;
      throw e;
    });
  }

  Future<AudioEngine> _start() async {
    final engine = await _ref.read(audioEngineStarterProvider)();
    if (_disposed) {
      await engine.dispose();
      throw StateError('AudioService is disposed');
    }
    try {
      await _apply(engine, (await _ref.read(currentSoundProvider.future)).sound, strict: false);
      engine.synth.setReverb(0.3);
      engine.synth.setClickVolume((await _ref.read(metronomeProvider.future)).level);
      await _applyCorrection(engine);
      if (_disposed) throw StateError('AudioService is disposed');
    } on Object {
      await engine.dispose();
      rethrow;
    }
    await beforeReady?.call();
    _engine = engine;
    // A sound change made while we were starting found no engine to apply to.
    final pending = _pending;
    _pending = null;
    if (pending != null && pending != _sound) _follow(pending);
    // A metronome change made while we were starting only reached a null engine.
    final metronome = _ref.read(metronomeProvider).value;
    if (metronome != null) engine.synth.setClickVolume(metronome.level);
    return engine;
  }

  Future<SoundSource> _bundled() async {
    final dir = await Directory(p.join(_ref.read(storageDirProvider).path, 'sounds')).create(recursive: true);
    final file = File(p.join(dir.path, 'piano.sf3'));
    // Size stands in for a version: catches an updated asset and a copy cut short.
    if (kDebugMode || !await file.exists() || await file.length() != bundledSoundBytes) {
      final data = await rootBundle.load(bundledSoundAsset);
      assert(data.lengthInBytes == bundledSoundBytes, 'bundledSoundBytes is stale: ${data.lengthInBytes}');
      if (!await file.exists() || await file.length() != data.lengthInBytes) {
        final tmp = File('${file.path}.tmp');
        await tmp.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
        await tmp.rename(file.path);
      }
    }
    return SoundSource(id: 'bundled-piano', name: 'Piano', kind: SoundSourceKind.sf3, path: file.path);
  }

  /// Plays [sound] (a voice name or `font:<id>`) from now on; throws when its SoundFont does not load.
  Future<void> use(String sound) async {
    final engine = await ensure();
    final run = _queue.then((_) => _apply(engine, sound, strict: true));
    _queue = run.catchError((Object _) {});
    await run;
  }

  /// Picks [sound] for [instrument] and plays it. The choice is saved first, so the
  /// change it causes applies the same sound and the preview hears no older one.
  Future<void> choose(String instrument, String sound) async {
    final pick = _lastPick = Object();
    final choice = _ref.read(soundChoiceProvider.notifier);
    final before = (await _ref.read(soundChoiceProvider.future))[instrument];
    await choice.select(instrument, sound);
    try {
      await use(sound);
    } on Object {
      if (before != null) await choice.select(instrument, before);
      rethrow;
    }
    await _ref.read(currentSoundProvider.future);
    await settled;
    // A later pick took over meanwhile; its own preview plays it.
    if (!identical(pick, _lastPick)) return;
    await preview(instrument);
  }

  /// A short phrase in [instrument]'s style, so a picked sound is heard at once.
  Future<void> preview(String instrument) async {
    final synth = (await ensure()).synth;
    final start = synth.clock.renderHeadFrame + synth.sampleRate ~/ 20;
    int at(double s) => start + (s * synth.sampleRate).round();
    final (notes, spread, step, hold) = switch (instrument) {
      'guitar' => (const [48, 52, 55, 60, 64], 0.03, 0.0, 1.8),
      'recorder' => (const [72, 76, 79, 84], 0.0, 0.32, 0.3),
      _ => (const [60, 64, 67, 72], 0.0, 0.0, 1.4),
    };
    for (final (i, n) in notes.indexed) {
      final on = i * (spread + step);
      synth.noteOnAtFrame(n, 90, at(on));
      synth.noteOffAtFrame(n, at(on + hold));
    }
  }

  void _follow(String sound) {
    final engine = _engine;
    if (engine == null) {
      _pending = sound;
      return;
    }
    _queue = _queue.then((_) => _apply(engine, sound, strict: false)).catchError((Object e) {
      debugPrint('Sound $sound did not apply: $e');
    });
  }

  Future<void> _apply(AudioEngine engine, String sound, {required bool strict}) async {
    final font = fontOf(sound);
    if (font != null) {
      await _loadFont(engine, font, strict: strict);
      engine.synth.setVoice(SynthVoice.soundFont);
      _sound = sound;
      return;
    }
    // Drums and a later switch back to a font still need one loaded.
    if (_fontId == null) {
      final piano = (await _ref.read(soundChoiceProvider.future))['piano'];
      await _loadFont(engine, fontOf(piano ?? bundledFont) ?? 'bundled-piano', strict: false);
    }
    engine.synth.setVoice(voiceOf(sound) ?? SynthVoice.soundFont);
    _sound = sound;
  }

  Future<void> _loadFont(AudioEngine engine, String id, {required bool strict}) async {
    if (id == _fontId) return;
    final source = await _fontSource(id);
    try {
      await engine.synth.loadInstrument(source);
      _fontId = source.id;
    } on Object catch (e) {
      if (strict || source.id == 'bundled-piano') rethrow;
      debugPrint('Sound ${source.name} did not load, using the bundled piano: $e');
      await engine.synth.loadInstrument(await _bundled());
      _fontId = 'bundled-piano';
    }
  }

  Future<SoundSource> _fontSource(String id) async {
    if (id == 'bundled-piano') return _bundled();
    final db = _ref.read(databaseProvider);
    final row = await (db.select(db.soundSources)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null || !File(row.path).existsSync()) return _bundled();
    return SoundSource(id: row.id, name: row.name, kind: SoundSourceKind.values.byName(row.kind), path: row.path);
  }

  /// Clock and sink for sessions that sound on this device.
  Future<(MasterClock, SoundSink)> speaker() async {
    final e = await ensure();
    // The route may have changed since the engine started.
    await _applyCorrection(e);
    return (e.clock, e.synth as SoundSink);
  }

  Future<void> _applyCorrection(AudioEngine e) async {
    final correction = await _ref.read(latencyRepoProvider).get(await outputDeviceKey(), LatencyDirection.correction);
    e.setLatencyCorrection(correction ?? Duration.zero);
  }

  Future<void> dispose() async {
    _disposed = true;
    try {
      await _starting;
    } on Object {
      return;
    }
    await _engine?.dispose();
  }
}

/// Output device key for stored latencies; Bluetooth gets its own entry.
/// Asks the platform each time, so it follows the current audio route.
Future<String> outputDeviceKey() async => (await DeviceInfo.load()).bluetoothAudio ? 'bluetooth' : 'speaker';

/// Starts the engine and loads the sound while the user is still on the home
/// screen, so the first lesson opens without waiting.
final audioWarmupProvider = FutureProvider<void>((ref) async {
  try {
    await ref.read(audioServiceProvider).ensure();
  } on Object {
    // A session retries and reports the error if it needs the speaker.
  }
});

/// Starts the native engine; tests swap in a null audio backend.
final audioEngineStarterProvider = Provider<Future<AudioEngine> Function()>((ref) => AudioEngine.start);

final audioServiceProvider = Provider<AudioService>((ref) {
  final s = AudioService(ref);
  ref.onDispose(s.dispose);
  return s;
});

/// The connected MIDI device, if any, plus its key light driver.
class MidiState {
  const MidiState({
    this.connection,
    this.lights,
    this.makesOwnSound = true,
    this.offerRange = false,
    this.rockjamFix = false,
  });
  final MidiConnection? connection;
  final KeyLightDriver? lights;
  final bool makesOwnSound;

  /// A keyboard connected for the first time, with no range measured: offer to measure it.
  final bool offerRange;

  /// The Rockjam firmware glitch guard is on for this keyboard; see [MidiConnection.rockjamGuard].
  final bool rockjamFix;

  MidiState copyWith({
    KeyLightDriver? lights,
    bool clearLights = false,
    bool? makesOwnSound,
    bool? offerRange,
    bool? rockjamFix,
  }) => MidiState(
    connection: connection,
    lights: clearLights ? null : lights ?? this.lights,
    makesOwnSound: makesOwnSound ?? this.makesOwnSound,
    offerRange: offerRange ?? this.offerRange,
    rockjamFix: rockjamFix ?? this.rockjamFix,
  );

  String get deviceKey => connection?.device.key ?? 'none';
}

final midiServiceProvider = Provider<MidiService>((ref) {
  final s = MidiService(
    clock: ref.watch(clockHubProvider),
    backend: FlutterMidiBackend(describe: describeMidiHardware),
  );
  ref.onDispose(s.dispose);
  return s;
});

class MidiController extends Notifier<MidiState> {
  int _generation = 0;
  bool _auto = false;

  static const _knownKey = 'midi:known';
  static String _manualOffKey(String name) => 'midi:off:$name';
  static String _rangeAskedKey(String name) => 'midi:rangeAsked:$name';
  static String _rockjamKey(String name) => 'midi:rockjamFix:$name';

  /// Device ids in the last list, to tell a device just plugged in.
  final _seen = <String>{};

  @override
  MidiState build() {
    final service = ref.watch(midiServiceProvider);
    final sub = service.devices.listen(_autoConnect);
    ref.onDispose(sub.cancel);
    service.refresh().ignore();
    return const MidiState();
  }

  /// Connects a keyboard connected before as soon as it shows up, unless it was disconnected by hand.
  Future<void> _autoConnect(List<MidiDeviceInfo> devices) async {
    final fresh = [
      for (final d in devices)
        if (_seen.add(d.id)) d,
    ];
    _seen.removeWhere((id) => !devices.any((d) => d.id == id));
    final offered = ref.read(midiOfferProvider);
    if (offered != null && !devices.any((d) => d.id == offered.id)) ref.read(midiOfferProvider.notifier).dismiss();
    if (_auto || state.connection != null || devices.isEmpty) return;
    _auto = true;
    try {
      final db = ref.read(databaseProvider);
      final known = await _known();
      for (final d in devices) {
        if (!known.contains(d.key) || await db.setting(_manualOffKey(d.key)) == 'true') continue;
        if (state.connection != null) return;
        await connect(d);
        return;
      }
      // Nothing it may connect by itself: offer one just plugged in. Bluetooth ones only list while scanning in setup.
      for (final d in fresh) {
        if (d.link != MidiLink.usb || state.connection != null) continue;
        ref.read(midiOfferProvider.notifier).offer(d);
        return;
      }
    } on Object catch (e) {
      debugPrint('MIDI autoconnect failed: $e');
    } finally {
      _auto = false;
    }
  }

  Future<Set<String>> _known() async {
    final raw = await ref.read(databaseProvider).setting(_knownKey);
    return raw == null ? <String>{} : {...(jsonDecode(raw) as List<Object?>).cast<String>()};
  }

  Future<void> connect(MidiDeviceInfo device) async {
    final gen = ++_generation;
    if (device.link == MidiLink.ble && defaultTargetPlatform == TargetPlatform.android) {
      final statuses = await [Permission.bluetoothScan, Permission.bluetoothConnect].request();
      if (!statuses.values.every((s) => s.isGranted)) {
        throw StateError('Bluetooth permission is needed to connect ${device.name}.');
      }
    }
    if (gen != _generation) return;
    await _close();
    if (gen != _generation) return;
    final c = await ref.read(midiServiceProvider).connect(device);
    final bool ownSound;
    final KeyLightProfile? profile;
    final bool offerRange;
    final bool rockjamFix;
    try {
      final db = ref.read(databaseProvider);
      rockjamFix = await db.setting(_rockjamKey(device.key)) == 'true';
      ownSound = (await db.setting('ownSound:${device.key}')) != 'false';
      profile = KeyLightProfiles.match(device.name) ?? await _manualProfile(device.name);
      final known = await _known();
      if (known.add(device.key)) await db.putSetting(_knownKey, jsonEncode(known.toList()));
      await db.putSetting(_manualOffKey(device.key), 'false');
      // Guitars and recorders bring their range with them; only a keyboard's size varies.
      offerRange =
          await db.setting('instrument') == 'piano' &&
          await db.setting(_rangeAskedKey(device.key)) != 'true' &&
          await ref.read(instrumentRepoProvider).forDevice(device.key) == null;
    } on Object {
      await c.close();
      rethrow;
    }
    if (gen != _generation) {
      await c.close();
      return;
    }
    c.rockjamGuard = rockjamFix;
    ref.read(midiOfferProvider.notifier).dismiss();
    state = MidiState(
      connection: c,
      lights: profile == null || !device.hasOutput ? null : KeyLightDriver(c, profile),
      makesOwnSound: ownSound,
      offerRange: offerRange,
      rockjamFix: rockjamFix,
    );
    // Unplugged: forget it, so plugging it back connects it again.
    unawaited(
      c.done.then((_) {
        if (identical(state.connection, c)) state = const MidiState();
      }),
    );
  }

  /// The measure was offered for this keyboard: not again, whatever the answer.
  Future<void> rangeOffered() async {
    final c = state.connection;
    if (c == null) return;
    await ref.read(databaseProvider).putSetting(_rangeAskedKey(c.device.key), 'true');
    if (!identical(state.connection, c)) return;
    state = state.copyWith(offerRange: false);
  }

  /// Turns the Rockjam firmware glitch guard on or off for the connected keyboard, and remembers it.
  Future<void> setRockjamFix(bool v) async {
    final c = state.connection;
    if (c == null) return;
    await ref.read(databaseProvider).putSetting(_rockjamKey(c.device.key), '$v');
    if (!identical(state.connection, c)) return;
    c.rockjamGuard = v;
    state = state.copyWith(rockjamFix: v);
  }

  Future<KeyLightProfile?> _manualProfile(String deviceName) async {
    final db = ref.read(databaseProvider);
    for (final row in await db.select(db.keyLightProfileRows).get()) {
      final prof = KeyLightProfile.fromJson(jsonDecode(row.json) as Map<String, Object?>);
      if (prof.matches(deviceName)) return prof;
    }
    return null;
  }

  Future<void> setMakesOwnSound(bool v) async {
    final c = state.connection;
    if (c == null) return;
    await ref.read(databaseProvider).putSetting('ownSound:${c.device.key}', '$v');
    if (!identical(state.connection, c)) return;
    state = state.copyWith(makesOwnSound: v);
  }

  Future<void> reloadLights() async {
    final c = state.connection;
    if (c == null) return;
    final profile = KeyLightProfiles.match(c.device.name) ?? await _manualProfile(c.device.name);
    if (!identical(state.connection, c)) return;
    state.lights?.allOff();
    final lights = profile == null || !c.device.hasOutput ? null : KeyLightDriver(c, profile);
    state = state.copyWith(lights: lights, clearLights: lights == null);
  }

  /// Forgets every keyboard connected before and what was set for it; the connected one stays connected.
  Future<int> forgetRemembered() async {
    final db = ref.read(databaseProvider);
    final known = await _known();
    for (final k in known) {
      for (final s in [_manualOffKey(k), _rangeAskedKey(k), _rockjamKey(k), 'ownSound:$k']) {
        await db.deleteSetting(s);
      }
      await (db.delete(db.instrumentProfiles)..where((t) => t.deviceKey.equals(k))).go();
      await (db.delete(db.deviceLatencies)..where((t) => t.deviceKey.equals(k))).go();
    }
    await db.deleteSetting(_knownKey);
    state.connection?.rockjamGuard = false;
    if (state.connection != null) state = state.copyWith(rockjamFix: false, makesOwnSound: true, offerRange: false);
    ref.invalidate(activeInstrumentProvider);
    return known.length;
  }

  /// By hand: this keyboard is not connected again by itself until connected by hand.
  Future<void> disconnect() async {
    _generation++;
    final key = state.connection?.device.key;
    if (key != null) await ref.read(databaseProvider).putSetting(_manualOffKey(key), 'true');
    await _close();
  }

  Future<void> _close() async {
    state.lights?.allOff();
    try {
      await state.connection?.close();
    } finally {
      state = const MidiState();
    }
  }
}

final midiProvider = NotifierProvider<MidiController, MidiState>(MidiController.new);

/// A MIDI device just plugged in that the app did not connect by itself, offered with one tap.
class MidiOfferController extends Notifier<MidiDeviceInfo?> {
  @override
  MidiDeviceInfo? build() => null;

  void offer(MidiDeviceInfo device) => state = device;

  void dismiss() => state = null;

  Future<void> accept() async {
    final d = state;
    if (d == null) return;
    state = null;
    await ref.read(midiProvider.notifier).connect(d);
  }
}

final midiOfferProvider = NotifierProvider<MidiOfferController, MidiDeviceInfo?>(MidiOfferController.new);

enum MpeModelStatus { idle, downloading, ready, failed }

class MpeModelState {
  const MpeModelState(this.status, [this.model, this.calibration]);
  final MpeModelStatus status;
  final MultiPitchModel? model;

  /// What each backend measured here; null until calibration ran.
  final MultiPitchCalibration? calibration;
}

/// Every file of the multi-pitch model by name. On a Play install the files
/// come in the `mpe` deferred component, fetched by its first [loadLibrary].
Future<Map<String, Uint8List>> loadMpeFiles() async {
  await mpe_component.loadLibrary();
  final dir = mpe_component.mpeAssetDir();
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  return {
    for (final asset in manifest.listAssets().where((a) => a.startsWith(dir)))
      asset.substring(dir.length): (await rootBundle.load(asset)).buffer.asUint8List(),
  };
}

final mpeFilesProvider = Provider<Future<Map<String, Uint8List>> Function()>((ref) => loadMpeFiles);

/// The one [MultiPitchModel] every mic detector shares, loaded on first [load].
class MpeModelController extends Notifier<MpeModelState> {
  Future<MultiPitchModel?>? _loading;

  @override
  MpeModelState build() => const MpeModelState(MpeModelStatus.idle);

  /// Downloads where needed; after a failure, tries again.
  Future<MultiPitchModel?> load() {
    if (state.status == MpeModelStatus.ready) return Future.value(state.model);
    return _loading ??= _load().whenComplete(() => _loading = null);
  }

  Future<MultiPitchModel?> _load() async {
    state = const MpeModelState(MpeModelStatus.downloading);
    try {
      final model = MultiPitchModel.fromFiles(await ref.read(mpeFilesProvider)());
      if (await ref.read(databaseProvider).setting(mpeNpuSetting) == 'on' && ref.read(deviceInfoProvider).qualcommNpu) {
        try {
          await ref.read(mpeNpuLoaderProvider)();
        } on Object catch (e) {
          debugPrint('NPU libraries unavailable: $e');
        }
      }
      state = MpeModelState(MpeModelStatus.ready, model, await _pickBackend(model));
      return model;
    } on Object catch (e) {
      debugPrint('AI model unavailable: $e');
      state = const MpeModelState(MpeModelStatus.failed);
      return null;
    }
  }

  /// Picks the backend again after the NPU libraries came or went, or the
  /// processor setting changed; measures only backends with no result yet.
  Future<void> recalibrate() async {
    final model = state.model;
    if (model == null) return;
    final calibration = await _pickBackend(model);
    if (state.model == model) state = MpeModelState(state.status, model, calibration ?? state.calibration);
  }

  /// Measured once per device, OS, app and model, then chosen by the
  /// processor setting; a failure leaves the CPU step.
  Future<MultiPitchCalibration?> _pickBackend(MultiPitchModel model) async {
    try {
      final store = File(p.join(ref.read(storageDirProvider).path, 'mpe_backend.json'));
      final app = await PackageInfo.fromPlatform();
      final db = ref.read(databaseProvider);
      final npu = await db.setting(mpeNpuSetting) == 'on';
      return await model.calibrate(
        store: store,
        appVersion: '${app.version}+${app.buildNumber}',
        exclude: npu ? const {} : const {MultiPitchBackend.liteRtQnn},
        preference: micProcessorPreference(await db.setting(micProcessorSetting)),
      );
    } on Object catch (e) {
      debugPrint('AI backend check failed, staying on the CPU: $e');
      return null;
    }
  }
}

final mpeModelProvider = NotifierProvider<MpeModelController, MpeModelState>(MpeModelController.new);

const mpeNpuSetting = 'micNpu';

/// True only in builds made with flauk's NPU=1, the others leave the NPU component out.
final mpeNpuBuiltProvider = Provider<bool>((ref) => const String.fromEnvironment('NPU') == '1');

/// Installs the optional `mpe_npu_qualcomm` component (Qualcomm's QNN runtime); its
/// libraries are loaded on the Android side once it is in.
Future<void> loadMpeNpu() async {
  await mpe_npu_qualcomm_component.loadLibrary();
  mpe_npu_qualcomm_component.mpeNpuLoaded();
}

final mpeNpuLoaderProvider = Provider<Future<void> Function()>((ref) => loadMpeNpu);

enum MpeNpuStatus { off, downloading, ready, unsupported, failed }

/// The optional NPU download: off until the player asks for it.
class MpeNpuController extends AsyncNotifier<MpeNpuStatus> {
  @override
  Future<MpeNpuStatus> build() async {
    final on = await ref.watch(databaseProvider).setting(mpeNpuSetting) == 'on';
    if (!on) return MpeNpuStatus.off;
    final model = ref.watch(mpeModelProvider).model;
    if (model == null) return MpeNpuStatus.downloading;
    return model.backends.contains(MultiPitchBackend.liteRtQnn) ? MpeNpuStatus.ready : MpeNpuStatus.unsupported;
  }

  /// QNN came in the build itself (a plain APK built with it): nothing to download.
  bool get builtIn => ref.read(mpeModelProvider).model?.backends.contains(MultiPitchBackend.liteRtQnn) ?? false;

  Future<void> enable() async {
    state = const AsyncData(MpeNpuStatus.downloading);
    try {
      await ref.read(mpeNpuLoaderProvider)();
    } on Object catch (e) {
      debugPrint('NPU download failed: $e');
      state = const AsyncData(MpeNpuStatus.failed);
      return;
    }
    await ref.read(databaseProvider).putSetting(mpeNpuSetting, 'on');
    final models = ref.read(mpeModelProvider.notifier);
    final model = await models.load();
    await models.recalibrate();
    state = AsyncData(
      model != null && model.backends.contains(MultiPitchBackend.liteRtQnn)
          ? MpeNpuStatus.ready
          : MpeNpuStatus.unsupported,
    );
  }

  Future<void> disable() async {
    state = const AsyncData(MpeNpuStatus.off);
    await ref.read(databaseProvider).putSetting(mpeNpuSetting, 'off');
    await ref.read(mpeModelProvider.notifier).recalibrate();
    if (builtIn) return;
    try {
      await DeferredComponent.uninstallDeferredComponent(componentName: 'mpe_npu_qualcomm');
    } on Object catch (e) {
      debugPrint('NPU module kept: $e');
    }
  }
}

final mpeNpuProvider = AsyncNotifierProvider<MpeNpuController, MpeNpuStatus>(MpeNpuController.new);

/// Microphone permission and stream.
class MicService {
  MicService(this._ref);
  final Ref _ref;
  MicStream? _stream;
  Future<MicStream?>? _opening;
  Future<void>? _closing;
  int _users = 0;
  bool _disposed = false;

  Future<bool> available() async {
    if (!_ref.read(deviceInfoProvider).microphone) return false;
    if (defaultTargetPlatform != TargetPlatform.android && defaultTargetPlatform != TargetPlatform.iOS) return true;
    try {
      return !(await Permission.microphone.isPermanentlyDenied);
    } on Exception {
      return false;
    }
  }

  /// Asks for the microphone where the system guards it; [MicAccess.blocked] means only the system settings can grant it.
  Future<MicAccess> requestAccess() async {
    if (!_ref.read(deviceInfoProvider).microphone) return MicAccess.none;
    if (defaultTargetPlatform != TargetPlatform.android && defaultTargetPlatform != TargetPlatform.iOS) {
      return MicAccess.granted;
    }
    try {
      final status = await Permission.microphone.request();
      if (status.isGranted) return MicAccess.granted;
      return status.isPermanentlyDenied ? MicAccess.blocked : MicAccess.denied;
    } on Exception {
      return MicAccess.none;
    }
  }

  /// The shared mic stream. Each non-null result needs one [close].
  Future<MicStream?> open() async {
    final stream = await (_opening ??= _open().whenComplete(() => _opening = null));
    if (stream != null) _users++;
    return stream;
  }

  /// Someone else holds the mic too.
  bool get shared => _users > 1;

  Future<MicStream?> _open() async {
    await _closing;
    if (_stream != null) return _stream;
    if (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS) {
      if (!(await Permission.microphone.request()).isGranted) return null;
    }
    final engine = await _ref.read(audioServiceProvider).ensure();
    final latency = await _ref.read(latencyRepoProvider).get('mic', LatencyDirection.input);
    final levels = await _ownLevels();
    if (_disposed) return null;
    final stream = await engine.openMic(micLatency: latency);
    if (_disposed) {
      await stream.close();
      return null;
    }
    if (levels != null) stream.setOwnLevels(levels);
    final response = await _ref.read(micResponseProvider.future);
    if (!stream.isClosed) stream.setResponse(response);
    final gain = await _ref.read(micInputGainProvider.future);
    if (!stream.isClosed) stream.setInputGain(gain);
    _stream = stream;
    final detection = await _ref.read(micDetectionProvider.future);
    if (detection.detection == MicDetection.ai) unawaited(_ref.read(mpeModelProvider.notifier).load());
    setDetection(detection, _ref.read(mpeModelProvider).model);
    return stream;
  }

  Future<Map<int, double>?> _ownLevels() async {
    final raw = await _ref.read(databaseProvider).setting('micOwnLevels');
    if (raw == null) return null;
    try {
      return {
        for (final e in (jsonDecode(raw) as Map<String, Object?>).entries)
          int.parse(e.key): (e.value as num).toDouble(),
      };
    } on Object catch (e) {
      debugPrint('Ignoring bad micOwnLevels: $e');
      return null;
    }
  }

  /// Applies a changed gain choice to the open stream.
  void setInputGain(double? db) {
    final s = _stream;
    if (s != null && !s.isClosed) s.setInputGain(db);
  }

  /// The open stream, for a screen that shows what it hears.
  MicStream? get current => _stream;

  /// Applies a changed response choice to the open stream.
  void setResponse(MicResponse response) {
    final s = _stream;
    if (s != null && !s.isClosed) s.setResponse(response);
  }

  /// Applies the detection choice to the open stream; AI waits for [model].
  void setDetection(MicDetectionSettings settings, MultiPitchModel? model) {
    final s = _stream;
    if (s == null || s.isClosed) return;
    final ai = settings.detection == MicDetection.ai && model != null;
    s.setDetection(
      ai ? MicDetection.ai : MicDetection.standard,
      aiDeadlineMs: settings.aiDeadlineMs,
      model: ai ? model : null,
    );
  }

  /// Keeps what loopback calibration measured for every later mic session.
  Future<void> saveCalibration(Duration micLatency, Map<int, double> ownLevels) async {
    await _ref.read(latencyRepoProvider).put('mic', LatencyDirection.input, micLatency);
    await _ref
        .read(databaseProvider)
        .putSetting('micOwnLevels', jsonEncode({for (final e in ownLevels.entries) '${e.key}': e.value}));
    _stream?.setMicLatency(micLatency);
    _stream?.setOwnLevels(ownLevels);
  }

  Future<void> close() async {
    if (_users > 0) _users--;
    if (_users > 0) return;
    final s = _stream;
    _stream = null;
    if (s == null) return;
    final closing = _closing = s.close();
    try {
      await closing;
    } finally {
      if (identical(_closing, closing)) _closing = null;
    }
  }

  Future<void> dispose() {
    _disposed = true;
    _users = 0;
    return close();
  }
}

enum MicAccess { granted, denied, blocked, none }

/// How the player plays, app wide: `midi`, `mic` or `none`. Lessons, pieces and free play all follow it.
class InputDeviceController extends AsyncNotifier<String> {
  @override
  Future<String> build() async => await ref.watch(databaseProvider).setting('inputDevice') ?? 'none';

  Future<void> set(String key) async {
    state = AsyncData(key);
    await ref.read(databaseProvider).putSetting('inputDevice', key);
  }

  /// Turns the microphone on or off; off falls back to a connected MIDI instrument.
  Future<MicAccess> setMic(bool on) async {
    if (!on) {
      await set(ref.read(midiProvider).connection != null ? 'midi' : 'none');
      return MicAccess.granted;
    }
    final access = await ref.read(micServiceProvider).requestAccess();
    if (access == MicAccess.granted) await set('mic');
    return access;
  }
}

final inputDeviceProvider = AsyncNotifierProvider<InputDeviceController, String>(InputDeviceController.new);

/// Whether the microphone is the chosen input.
final micOnProvider = Provider<bool>((ref) => ref.watch(inputDeviceProvider).value == 'mic');

final micServiceProvider = Provider<MicService>((ref) {
  final s = MicService(ref);
  ref.onDispose(s.dispose);
  ref.listen(micInputGainProvider, (_, next) {
    if (next case AsyncData(:final value)) s.setInputGain(value);
  });
  ref.listen(micResponseProvider, (_, next) {
    final r = next.value;
    if (r != null) s.setResponse(r);
  });
  void detection() {
    final d = ref.read(micDetectionProvider).value;
    if (d != null) s.setDetection(d, ref.read(mpeModelProvider).model);
  }

  ref.listen(micDetectionProvider, (_, _) => detection());
  ref.listen(mpeModelProvider, (_, _) => detection());
  return s;
});

/// Instrument profile for whatever is connected: the MIDI device's own
/// calibration, else the mic or no-instrument profile.
final activeInstrumentProvider = FutureProvider<InstrumentProfile>((ref) async {
  final midiDevice = ref.watch(midiProvider.select((m) => m.connection?.device.key));
  final repo = ref.watch(instrumentRepoProvider);
  final instrument = await ref.watch(instrumentIdProvider.future);
  // A keyboard's saved range says nothing about a guitar.
  if (instrument == 'guitar') return Profiles.guitar(await ref.watch(guitarProvider.selectAsync((g) => g.tuning)));
  final String key = midiDevice ?? await ref.watch(inputDeviceProvider.future);
  final chosen = instrument == 'recorder' ? Profiles.recorder() : Profiles.piano();
  final saved = await repo.forDevice(key);
  // A range saved for another instrument on this input does not apply.
  return saved != null && saved.id == chosen.id ? saved : chosen;
});

/// Lets a session adapt practice_engine light cues to the MIDI driver.
class LightAdapter implements LightSink {
  LightAdapter(this.driver);
  final KeyLightDriver driver;
  @override
  void lightOn(int pitch, RoleId role, Timestamp at) => driver.lightOn(pitch, role, at);
  @override
  void lightOff(int pitch, Timestamp at) => driver.lightOff(pitch, at);
  @override
  void cancelScheduledAfter(Timestamp t) => driver.cancelScheduledAfter(t);
  @override
  void allOff() => driver.allOff();
}
