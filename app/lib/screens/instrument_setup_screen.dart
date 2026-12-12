import 'dart:async';

import 'package:audio_io/audio_io.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:midi_io/midi_io.dart';
import 'package:path/path.dart' as p;
import 'package:practice_engine/practice_engine.dart' show NoteNames;

import 'dart:io';

import 'package:score_model/score_model.dart';

import '../data/db.dart';
import '../data/repositories.dart';
import '../state/guitar.dart';
import '../state/mic_detection.dart';
import '../state/mic_response.dart';
import '../state/note_system.dart';
import '../state/providers.dart';
import '../state/services.dart';
import '../state/sounds.dart';
import 'key_light_editor_screen.dart';
import 'sync_screen.dart';
import 'tuner_screen.dart';
import '../platform/keep_awake.dart';

class _GuitarTuningPicker extends ConsumerWidget {
  const _GuitarTuningPicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tuning = ref.watch(guitarProvider).value?.tuning ?? GuitarTuning.standard;
    String strings(GuitarTuning t) => [for (var s = t.strings; s >= 1; s--) t.label(s)].join(' ');
    return RadioGroup<String>(
      groupValue: tuning.id,
      onChanged: (id) => ref.read(guitarProvider.notifier).setTuning(GuitarTuning.byId(id)),
      child: Column(
        children: [
          for (final t in GuitarTuning.all)
            RadioListTile(
              key: ValueKey('tuning-${t.id}'),
              value: t.id,
              title: Text(t.name),
              subtitle: Text(strings(t)),
            ),
        ],
      ),
    );
  }
}

class InstrumentSetupScreen extends ConsumerStatefulWidget {
  const InstrumentSetupScreen({super.key});

  @override
  ConsumerState<InstrumentSetupScreen> createState() => _InstrumentSetupScreenState();
}

class _InstrumentSetupScreenState extends ConsumerState<InstrumentSetupScreen> {
  StreamSubscription<List<MidiDeviceInfo>>? _devicesSub;
  List<MidiDeviceInfo> _devices = const [];
  String _instrument = 'piano';
  String _input = 'none';
  String? _status;
  late final MidiService _midi;

  @override
  void initState() {
    super.initState();
    _midi = ref.read(midiServiceProvider);
    _devicesSub = _midi.devices.listen((d) => setState(() => _devices = d));
    _midi.startScan();
    _loadChoices();
  }

  Future<void> _loadChoices() async {
    final db = ref.read(databaseProvider);
    _instrument = await ref.read(instrumentIdProvider.future) ?? 'piano';
    _input = await db.setting('inputDevice') ?? 'none';
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _devicesSub?.cancel();
    _midi.stopScan();
    super.dispose();
  }

  ({String midi, String thing, String mic, String? screen}) get _words => switch (_instrument) {
    'guitar' => (
      midi: 'MIDI guitar',
      thing: 'guitar',
      mic: 'Any acoustic or amplified guitar. Headphones help when the app plays along.',
      screen: 'on-screen neck',
    ),
    'recorder' => (
      midi: 'MIDI wind controller',
      thing: 'instrument',
      mic: 'Your recorder, one note at a time. Headphones help when the app plays along.',
      screen: null,
    ),
    _ => (
      midi: 'MIDI keyboard',
      thing: 'keyboard',
      mic: 'Any piano. Headphones help when the app plays along.',
      screen: 'on-screen keys',
    ),
  };

  String get _deviceKey => ref.read(midiProvider).connection?.device.name ?? _input;

  Future<void> _saveRange(PitchRange range) async {
    final base = _instrument == 'recorder' ? Profiles.recorder() : Profiles.piano();
    final container = ProviderScope.containerOf(context, listen: false);
    await ref.read(instrumentRepoProvider).save(_deviceKey, base.copyWith(range: range));
    container.invalidate(activeInstrumentProvider);
    if (!mounted) return;
    setState(
      () => _status =
          'Saved range ${ref.readPitchText(range.low)} to ${ref.readPitchText(range.high)} (${range.span} keys).',
    );
  }

  Future<void> _setInput(String key) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final midi = ref.read(midiProvider.notifier);
    await ref.read(databaseProvider).putSetting('inputDevice', key);
    if (key != 'midi') await midi.disconnect();
    container.invalidate(activeInstrumentProvider);
    if (mounted) setState(() => _input = key);
  }

  @override
  Widget build(BuildContext context) => KeepAwake(child: _screen(context));

  Widget _screen(BuildContext context) {
    final theme = Theme.of(context);
    final midi = ref.watch(midiProvider);
    final profile = ref.watch(activeInstrumentProvider).value;
    final device = ref.watch(deviceInfoProvider);
    Widget header(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
      child: Text(t, style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.primary)),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Instrument setup')),
      body: ListView(
        children: [
          if (_status != null) ListTile(leading: const Icon(Icons.check_circle), title: Text(_status!)),
          header('Instrument'),
          RadioGroup<String>(
            groupValue: _instrument,
            onChanged: (v) async {
              await ref.read(instrumentIdProvider.notifier).set(v!);
              if (mounted) setState(() => _instrument = v);
            },
            child: const Column(
              children: [
                RadioListTile(value: 'piano', title: Text('Piano or keyboard')),
                RadioListTile(
                  key: Key('instrument-guitar'),
                  value: 'guitar',
                  title: Text('Guitar'),
                  subtitle: Text('Microphone or MIDI guitar, with a fretboard and tab'),
                ),
                RadioListTile(
                  value: 'recorder',
                  title: Text('Recorder'),
                  subtitle: Text('Microphone only, one note at a time'),
                ),
              ],
            ),
          ),
          if (_instrument == 'guitar') ...[header('Guitar tuning'), const _GuitarTuningPicker()],
          header('How you play'),
          ListTile(
            leading: const Icon(Icons.cable),
            title: Text(
              midi.connection == null ? '${_words.midi}: not connected' : 'MIDI: ${midi.connection!.device.name}',
            ),
            subtitle: const Text('USB or Bluetooth. Best timing, every note exact.'),
          ),
          for (final (i, d) in _devices.indexed)
            ListTile(
              autofocus: i == 0,
              contentPadding: const EdgeInsets.only(left: 56, right: 16),
              title: Text(d.name),
              subtitle: Text('${d.link.name.toUpperCase()}${d.hasOutput ? ', can light keys / play sound' : ''}'),
              trailing: midi.connection?.device.id == d.id
                  ? TextButton(onPressed: () => _setInput('none'), child: const Text('Disconnect'))
                  : FilledButton.tonal(
                      onPressed: () async {
                        try {
                          await ref.read(midiProvider.notifier).connect(d);
                        } on Object catch (e) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context)
                                .showSnackBar(SnackBar(content: Text('Could not connect: $e')));
                          }
                          return;
                        }
                        if (mounted) await _setInput('midi');
                      },
                      child: const Text('Connect'),
                    ),
            ),
          if (midi.connection != null)
            SwitchListTile(
              contentPadding: const EdgeInsets.only(left: 56, right: 16),
              title: Text('This ${_words.thing} has its own speakers'),
              subtitle: const Text('Then the app does not play back what you press.'),
              value: midi.makesOwnSound,
              onChanged: (v) => ref.read(midiProvider.notifier).setMakesOwnSound(v),
            ),
          if (device.microphone)
            ListTile(
              leading: const Icon(Icons.mic),
              title: const Text('Microphone'),
              subtitle: Text(_words.mic),
              trailing: _input == 'mic' ? const Icon(Icons.check) : null,
              onTap: () => _setInput('mic'),
            ),
          // The recorder goes through the one-note tracker, which has nothing to tune.
          if (device.microphone && _input == 'mic' && _instrument != 'recorder') const MicResponseTile(),
          ListTile(
            leading: const Icon(Icons.touch_app),
            title: Text(
              device.tv || _words.screen == null
                  ? 'No instrument (watch and listen)'
                  : 'No instrument (${_words.screen})',
            ),
            trailing: _input == 'none' ? const Icon(Icons.check) : null,
            onTap: () => _setInput('none'),
          ),
          header('Note names'),
          ListTile(
            title: const Text('Name notes as'),
            subtitle: const Text('On the keys, the tuner and wherever a note is named'),
            trailing: SegmentedButton<NoteNames>(
              key: const Key('noteSystem'),
              segments: const [
                ButtonSegment(value: NoteNames.letters, label: Text('C D E')),
                ButtonSegment(value: NoteNames.solfege, label: Text('Do Re Mi')),
              ],
              selected: {ref.watchNoteSystem()},
              onSelectionChanged: (s) => ref.read(noteSystemProvider.notifier).set(s.single),
            ),
          ),
          // Only a keyboard's size varies; the guitar and recorder ranges come with the instrument.
          if (_instrument == 'piano') ...[
            header('Range'),
            ListTile(
              title: Text(
                profile == null
                    ? '...'
                    : '${profile.range.span} keys, ${ref.pitchText(profile.range.low)} to ${ref.pitchText(profile.range.high)}',
              ),
              subtitle: const Text('Notes outside your range are still shown; the app plays them for you.'),
            ),
            if (midi.connection != null)
              _MidiCalibration(
                key: ValueKey(midi.connection!.device.id),
                connection: midi.connection!,
                onDone: _saveRange,
              ),
            if (midi.connection == null && _input == 'mic') _MicCalibration(onDone: _saveRange),
            if (midi.connection == null && _input != 'mic')
              _SizePicker(onDone: (n) => _saveRange(KeyboardSizes.rangeFor(n))),
          ],
          header('Tuning'),
          ListTile(
            leading: const Icon(Icons.tune),
            title: const Text('Tune instrument'),
            subtitle: const Text('Play one note; the bars turn green when it is in tune.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TunerScreen())),
          ),
          header('Timing'),
          _LatencyTiles(input: _input),
          if (midi.connection != null && midi.connection!.device.hasOutput)
            _MidiOutLatency(key: ValueKey(midi.connection!.device.name), deviceName: midi.connection!.device.name),
          if (midi.connection != null && midi.connection!.device.hasOutput) ...[
            header('Key lights'),
            ListTile(
              leading: const Icon(Icons.lightbulb),
              title: Text(
                midi.lights == null ? 'No light profile for this keyboard' : 'Profile: ${midi.lights!.profile.label}',
              ),
              subtitle: Text(
                midi.lights == null
                    ? 'Create one if your keyboard has lights.'
                    : (midi.lights!.audible ? 'Lighting a key also plays it on this keyboard.' : 'Silent lights.'),
              ),
              trailing: const Icon(Icons.edit),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      KeyLightEditorScreen(deviceName: midi.connection!.device.name, existing: midi.lights?.profile),
                ),
              ),
            ),
          ],
          header('Sound'),
          _SoundSources(instrument: _instrument),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}

class _MidiCalibration extends StatefulWidget {
  const _MidiCalibration({super.key, required this.connection, required this.onDone});
  final MidiConnection connection;
  final ValueChanged<PitchRange> onDone;

  @override
  State<_MidiCalibration> createState() => _MidiCalibrationState();
}

class _MidiCalibrationState extends State<_MidiCalibration> {
  MidiRangeCalibration? _cal;
  StreamSubscription<NoteInput>? _sub;

  void _start() {
    _sub?.cancel();
    setState(() => _cal = MidiRangeCalibration());
    _sub = widget.connection.notes.listen((n) {
      if (!n.on || n.pitch == null) return;
      setState(() => _cal!.onNote(n.pitch!));
      final r = _cal!.result;
      if (r != null) {
        _sub?.cancel();
        widget.onDone(r);
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cal = _cal;
    if (cal == null || cal.step == MidiCalibrationStep.done) {
      return ListTile(
        leading: const Icon(Icons.straighten),
        title: const Text('Measure my keyboard'),
        trailing: FilledButton.tonal(onPressed: _start, child: const Text('Start')),
      );
    }
    return ListTile(
      leading: const Icon(Icons.piano),
      title: Text(cal.step == MidiCalibrationStep.lowest ? 'Press the lowest key' : 'Now press the highest key'),
      subtitle: cal.error != null ? Text(cal.error!) : null,
    );
  }
}

class _MicCalibration extends ConsumerStatefulWidget {
  const _MicCalibration({required this.onDone});
  final ValueChanged<PitchRange> onDone;

  @override
  ConsumerState<_MicCalibration> createState() => _MicCalibrationState();
}

class _MicCalibrationState extends ConsumerState<_MicCalibration> {
  final _cal = MicRangeCalibration();
  late final MicService _mics;
  MicStream? _mic;
  StreamSubscription<NoteInput>? _sub;

  Future<void> _listen() async {
    var mic = _mic;
    if (mic == null) {
      mic = await _mics.open();
      if (mic == null) return;
      if (!mounted || _mic != null) {
        unawaited(_mics.close());
        if (!mounted) return;
      }
      _mic = mic;
    }
    mic.setInstrument(const PitchRange(21, 108), polyphonic: true, stretchCentsPerOctave: 1.5);
    mic.setExpected(const {});
    unawaited(_sub?.cancel());
    _sub = mic.notes.listen((n) {
      if (n.on && n.pitch != null) setState(() => _cal.onDetected(n.pitch!));
    });
  }

  @override
  void initState() {
    super.initState();
    _mics = ref.read(micServiceProvider);
  }

  @override
  void dispose() {
    _sub?.cancel();
    if (_mic != null) unawaited(_mics.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    switch (_cal.step) {
      case MicCalibrationStep.size:
        return _SizePicker(
          onDone: (n) {
            setState(() => _cal.chooseSize(n));
            _listen();
          },
        );
      case MicCalibrationStep.lowest:
        final low = _cal.detectedLowest!;
        return Column(
          children: [
            ListTile(
              leading: const Icon(Icons.hearing),
              title: const Text('Play your lowest key and hold it for a second'),
              subtitle: Text('Heard: ${ref.pitchText(low)}. Low notes are hard for phone mics, nudge it if needed.'),
            ),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(onPressed: () => setState(() => _cal.nudge(-12)), child: const Text('Octave -')),
                OutlinedButton(onPressed: () => setState(() => _cal.nudge(-1)), child: const Text('-1')),
                OutlinedButton(onPressed: () => setState(() => _cal.nudge(1)), child: const Text('+1')),
                OutlinedButton(onPressed: () => setState(() => _cal.nudge(12)), child: const Text('Octave +')),
                FilledButton(
                  onPressed: () {
                    _cal.confirm();
                    widget.onDone(_cal.result!);
                    _sub?.cancel();
                    _sub = null;
                    if (_mic != null) {
                      _mic = null;
                      unawaited(_mics.close());
                    }
                    setState(() {});
                  },
                  child: const Text('Looks right'),
                ),
                TextButton(
                  onPressed: () {
                    _cal.skipCheck();
                    widget.onDone(_cal.result!);
                    _sub?.cancel();
                    _sub = null;
                    if (_mic != null) {
                      _mic = null;
                      unawaited(_mics.close());
                    }
                    setState(() {});
                  },
                  child: const Text('Skip'),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
        );
      case MicCalibrationStep.done:
        return ListTile(
          title: const Text('Range saved'),
          trailing: TextButton(
            onPressed: () => setState(() => _cal.step = MicCalibrationStep.size),
            child: const Text('Redo'),
          ),
        );
    }
  }
}

class _SizePicker extends StatelessWidget {
  const _SizePicker({required this.onDone});
  final ValueChanged<int> onDone;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('How many keys?'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final n in KeyboardSizes.sizes) OutlinedButton(onPressed: () => onDone(n), child: Text('$n')),
          ],
        ),
      ],
    ),
  );
}

class _LatencyTiles extends ConsumerStatefulWidget {
  const _LatencyTiles({required this.input});
  final String input;

  @override
  ConsumerState<_LatencyTiles> createState() => _LatencyTilesState();
}

class _LatencyTilesState extends ConsumerState<_LatencyTiles> {
  Duration? _output;
  Duration? _mic;
  bool _running = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final audio = ref.read(audioServiceProvider);
    final repo = ref.read(latencyRepoProvider);
    try {
      final engine = await audio.ensure();
      final mic = await repo.get('mic', LatencyDirection.input);
      if (!mounted) return;
      setState(() {
        _output = engine.outputLatency;
        _mic = mic;
      });
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _calibrate() async {
    setState(() => _running = true);
    try {
      final mics = ref.read(micServiceProvider);
      final engine = await ref.read(audioServiceProvider).ensure();
      final result = await LoopbackCalibrator().run(engine);
      await mics.saveCalibration(result.micLatency, result.ownLevelByBand);
      if (mounted) setState(() => _mic = result.micLatency);
    } on Object catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Calibration failed: $e')));
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final echo = _output?.inMilliseconds;
    return Column(
      children: [
        ListTile(
          leading: const Icon(Icons.speaker),
          title: Text(
            echo != null
                ? 'Touch to sound: about $echo ms'
                : (_failed ? 'Speaker latency: audio did not start' : 'Speaker latency: measuring'),
          ),
          subtitle: Text(
            echo != null && echo > 50
                ? 'Above the 50 ms target on this device. A MIDI piano does not need it.'
                : 'Reported by the system and compensated for the app\'s own sound.',
          ),
        ),
        if (widget.input == 'mic')
          ListTile(
            leading: const Icon(Icons.mic),
            title: Text(_mic == null ? 'Microphone not calibrated' : 'Microphone latency: ${_mic!.inMilliseconds} ms'),
            subtitle: const Text('The app plays a few clicks and listens to them. Keep the room quiet.'),
            trailing: _running
                ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                : FilledButton.tonal(onPressed: _calibrate, child: const Text('Calibrate')),
          ),
        ListTile(
          leading: const Icon(Icons.bluetooth_audio),
          title: const Text('Bluetooth audio sync'),
          subtitle: const Text('Line up a click with a bouncing ball by eye and ear.'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SyncScreen())),
        ),
      ],
    );
  }
}

/// MIDI out to the piano: a small fixed default, adjustable by ear (7.6).
class _MidiOutLatency extends ConsumerStatefulWidget {
  const _MidiOutLatency({super.key, required this.deviceName});
  final String deviceName;

  @override
  ConsumerState<_MidiOutLatency> createState() => _MidiOutLatencyState();
}

class _MidiOutLatencyState extends ConsumerState<_MidiOutLatency> {
  double? _ms;

  @override
  void initState() {
    super.initState();
    ref.read(latencyRepoProvider).get(widget.deviceName, LatencyDirection.midiOut).then((d) {
      if (mounted) setState(() => _ms = (d ?? MidiOutSink.defaultLatency).inMicroseconds / 1000);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ms = _ms ?? MidiOutSink.defaultLatency.inMilliseconds.toDouble();
    return ListTile(
      leading: const Icon(Icons.piano),
      title: Text('Piano sound delay: ${ms.round()} ms'),
      subtitle: Slider(
        min: 0,
        max: 100,
        divisions: 100,
        value: ms.clamp(0, 100),
        onChanged: (v) => setState(() => _ms = v),
        onChangeEnd: (v) => ref
            .read(latencyRepoProvider)
            .put(widget.deviceName, LatencyDirection.midiOut, Duration(microseconds: (v * 1000).round())),
      ),
    );
  }
}

class _SoundSources extends ConsumerWidget {
  const _SoundSources({required this.instrument});
  final String instrument;

  static const _details = {
    'guitarSteel': 'Bright and ringing, a steel-string acoustic',
    'guitarNylon': 'Warm and round, a classical guitar',
    'guitarElectric': 'Clean amp, long sustain',
    'recorderWood': 'Soft and warm, a wooden soprano',
    'recorderPlastic': 'Clear and airy, a school recorder',
  };

  Future<void> _use(BuildContext context, WidgetRef ref, String sound, String name) async {
    final audio = ref.read(audioServiceProvider);
    // Read before the await: a slow font load can outlive the screen.
    final choice = ref.read(soundChoiceProvider.notifier);
    try {
      await audio.use(sound);
    } on Object catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not use $name: $e')));
      }
      return;
    }
    await choice.select(instrument, sound);
    unawaited(audio.preview(instrument));
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['sf2', 'sf3', 'npno']);
    final file = picked.singleOrNull;
    if (file == null) return;
    final SoundSource source;
    try {
      final dir = Directory(p.join(ref.read(storageDirProvider).path, 'sounds'))..createSync(recursive: true);
      source = await SoundSourceImporter.import(await file.readAsBytes(), file.name, dir);
      final db = ref.read(databaseProvider);
      await db
          .into(db.soundSources)
          .insertOnConflictUpdate(
            SoundSourcesCompanion.insert(
              id: source.id,
              name: source.name,
              kind: source.kind.name,
              path: source.path,
              importedAt: DateTime.now(),
            ),
          );
    } on Object catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not use ${file.name}: $e')));
      }
      return;
    }
    if (context.mounted) await _use(context, ref, 'font:${source.id}', source.name);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(databaseProvider);
    final chosen = ref.watch(soundChoiceProvider).value?[instrument] ?? defaultSound(instrument);
    final builtIn = <(String, String, String)>[
      if (instrument == 'piano') (bundledFont, 'Built-in piano', 'Sampled grand piano'),
      for (final v in voicesFor(instrument)) (v.name, v.label, _details[v.name] ?? ''),
    ];
    final icon = switch (instrument) {
      'guitar' => Icons.music_note,
      'recorder' => Icons.air,
      _ => Icons.piano,
    };
    return StreamBuilder<List<SoundSourceRow>>(
      stream: db.select(db.soundSources).watch(),
      builder: (context, snap) {
        final rows = snap.data ?? const [];
        final names = {for (final b in builtIn) b.$1: b.$2, for (final r in rows) 'font:${r.id}': r.name};
        return RadioGroup<String>(
          groupValue: chosen,
          onChanged: (v) {
            if (v != null && v != chosen) _use(context, ref, v, names[v] ?? v);
          },
          child: Column(
            children: [
              for (final (id, label, detail) in builtIn)
                RadioListTile<String>(
                  key: ValueKey('sound-$id'),
                  value: id,
                  secondary: Icon(icon),
                  title: Text(label),
                  subtitle: detail.isEmpty ? null : Text(detail),
                ),
              if (rows.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Your SoundFonts', style: Theme.of(context).textTheme.labelLarge),
                  ),
                ),
              for (final r in rows)
                RadioListTile<String>(
                  key: ValueKey('sound-font:${r.id}'),
                  value: 'font:${r.id}',
                  secondary: const Icon(Icons.library_music_outlined),
                  title: Text(r.name),
                  subtitle: Text(r.kind.toUpperCase()),
                ),
              ListTile(
                leading: const Icon(Icons.add),
                title: const Text('Import a sound (SoundFont SF2 / SF3)'),
                onTap: () => _import(context, ref),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// How the mic judges strikes: the response mode, or the AI and its deadline.
class MicResponseTile extends ConsumerWidget {
  const MicResponseTile({super.key});

  static const _padding = EdgeInsets.only(left: 56, right: 16);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(micDetectionProvider).value ??
        const MicDetectionSettings(MicDetection.standard, MicDetection.defaultAiDeadlineMs);
    final ai = settings.detection == MicDetection.ai;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (ref.watch(mpeAvailableProvider)) _detection(context, ref, ai),
        if (ai &&
            ref.watch(mpeNpuBuiltProvider) &&
            ref.watch(deviceInfoProvider).qualcommNpu &&
            ref.watch(mpeModelProvider).status == MpeModelStatus.ready)
          _npu(ref),
        if (ai && ref.watch(mpeModelProvider).calibration != null) _processor(ref),
        if (ai) _deadline(ref, settings.aiDeadlineMs) else _response(ref),
      ],
    );
  }

  Widget _detection(BuildContext context, WidgetRef ref, bool ai) {
    final model = ref.watch(mpeModelProvider).status;
    void load() => unawaited(ref.read(mpeModelProvider.notifier).load());
    final (String subtitle, Widget? action) = !ai
        ? ('Harmonic analysis of each strike', null)
        : switch (model) {
            MpeModelStatus.ready => ('A neural network hears the chords', null),
            MpeModelStatus.downloading => (
              'Downloading the AI model',
              const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            ),
            MpeModelStatus.failed => (
              'Download failed',
              TextButton(key: const Key('micAiRetry'), onPressed: load, child: const Text('Retry')),
            ),
            MpeModelStatus.idle => (
              'The AI model is not downloaded yet',
              TextButton(key: const Key('micAiDownload'), onPressed: load, child: const Text('Download')),
            ),
          };
    return ListTile(
      contentPadding: _padding,
      title: const Text('Detection'),
      subtitle: Row(
        children: [
          Flexible(child: Text(subtitle)),
          if (action != null) ...[const SizedBox(width: 8), action],
        ],
      ),
      trailing: SegmentedButton<MicDetection>(
        key: const Key('micDetection'),
        segments: const [
          ButtonSegment(value: MicDetection.standard, label: Text('Standard')),
          ButtonSegment(value: MicDetection.ai, label: Text('AI')),
        ],
        selected: {ai ? MicDetection.ai : MicDetection.standard},
        onSelectionChanged: (s) {
          unawaited(ref.read(micDetectionProvider.notifier).setDetection(s.single));
          if (s.single == MicDetection.ai) load();
        },
      ),
    );
  }

  Widget _npu(WidgetRef ref) {
    final status = ref.watch(mpeNpuProvider).value ?? MpeNpuStatus.off;
    final npu = ref.read(mpeNpuProvider.notifier);
    final subtitle = switch (status) {
      MpeNpuStatus.off => 'Optional 230 MB download for the Snapdragon neural processor',
      MpeNpuStatus.downloading => 'Downloading',
      MpeNpuStatus.ready => 'Used when it answers faster than the processor',
      MpeNpuStatus.unsupported => 'This phone cannot run it; the processor answers',
      MpeNpuStatus.failed => 'Download failed',
    };
    return SwitchListTile(
      key: const Key('micNpu'),
      contentPadding: _padding,
      title: const Text('Use the neural processor'),
      subtitle: Text(subtitle),
      secondary: status == MpeNpuStatus.downloading
          ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
          : null,
      value: status != MpeNpuStatus.off && status != MpeNpuStatus.failed,
      onChanged: status == MpeNpuStatus.downloading
          ? null
          : (on) async {
              if (!on) return npu.disable();
              if (npu.builtIn || await _confirmNpuInstall(ref.context)) await npu.enable();
            },
    );
  }

  static const _processorLabels = {
    MultiPitchBackend.cpu: 'Processor',
    MultiPitchBackend.cpuFp16: 'Processor (fp16)',
    MultiPitchBackend.gles: 'GPU',
    MultiPitchBackend.liteRtGpu: 'GPU via LiteRT',
    MultiPitchBackend.liteRtQnn: 'Neural processor',
    MultiPitchBackend.coreMl: 'Apple Neural Engine',
  };

  /// For backends whose results are only close to the processor's, fp16 ones here.
  static const _approximateLabels = {
    MultiPitchBackend.cpuFp16: 'Processor (fp16, approximate)',
    MultiPitchBackend.liteRtQnn: 'Neural processor (fp16, approximate)',
  };

  Widget _processor(WidgetRef ref) {
    final model = ref.watch(mpeModelProvider);
    final here = model.model?.backends ?? const [];
    final npu = ref.watch(mpeNpuProvider).value == MpeNpuStatus.ready;
    final results = model.calibration!.results;
    final offered = [
      for (final e in results.entries)
        if (e.value.usable && here.contains(e.key) && (e.key != MultiPitchBackend.liteRtQnn || npu)) e.key,
    ]..sort((a, b) => a.index.compareTo(b.index));
    String label(MultiPitchBackend b) {
      final name = _processorLabels[b] ?? b.name;
      return results[b]!.approximate ? _approximateLabels[b] ?? '$name (approximate)' : name;
    }

    final shown = micProcessorShown(ref.watch(micProcessorProvider).value, offered);
    final subtitle = switch (shown) {
      'auto' => 'The fastest here',
      'battery' => 'The least work for the processor, for longer practice on battery',
      'cpu' => 'Always the main processor',
      _ => 'Falls back to the main processor if it cannot keep up',
    };
    return ListTile(
      contentPadding: _padding,
      title: const Text('Processor'),
      subtitle: Text(subtitle),
      trailing: DropdownButton<String>(
        key: const Key('micProcessor'),
        value: shown,
        items: [
          const DropdownMenuItem(value: 'auto', child: Text('Automatic')),
          const DropdownMenuItem(value: 'battery', child: Text('Battery saver')),
          for (final b in offered) DropdownMenuItem(value: b.name, child: Text(label(b))),
        ],
        onChanged: (v) {
          if (v != null) unawaited(ref.read(micProcessorProvider.notifier).set(v));
        },
      ),
    );
  }

  static Future<bool> _confirmNpuInstall(BuildContext context) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Install neural processor support?'),
          content: const Text(
            "A 230 MB download from Google Play that lets the AI run on this phone's Snapdragon neural processor. "
            "You can then pick it under Processor; Automatic uses it only where its results match the processor's.",
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(
              key: const Key('micNpuInstall'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Install'),
            ),
          ],
        ),
      ) ??
      false;

  Widget _deadline(WidgetRef ref, int ms) => ListTile(
    contentPadding: _padding,
    title: const Text('AI answers within'),
    subtitle: Slider(
      key: const Key('micAiDeadline'),
      min: MicDetection.aiDeadlines.first.toDouble(),
      max: MicDetection.aiDeadlines.last.toDouble(),
      divisions: MicDetection.aiDeadlines.length - 1,
      value: ms.toDouble(),
      label: '$ms ms',
      onChanged: (v) => ref.read(micDetectionProvider.notifier).setAiDeadline(v.round()),
    ),
    trailing: Text('$ms ms'),
  );

  Widget _response(WidgetRef ref) {
    final response = ref.watch(micResponseProvider).value ?? MicResponse.fast;
    final subtitle = switch (response) {
      MicResponse.fast => 'Answers within a tenth of a second',
      MicResponse.medium => 'A little later, hears more of each chord',
      MicResponse.slow => 'Waits for low notes in chords to settle',
    };
    return ListTile(
      contentPadding: _padding,
      title: const Text('Response'),
      subtitle: Text(subtitle),
      trailing: SegmentedButton<MicResponse>(
        key: const Key('micResponse'),
        segments: const [
          ButtonSegment(value: MicResponse.fast, label: Text('Fast')),
          ButtonSegment(value: MicResponse.medium, label: Text('Medium')),
          ButtonSegment(value: MicResponse.slow, label: Text('Slow')),
        ],
        selected: {response},
        onSelectionChanged: (s) => ref.read(micResponseProvider.notifier).set(s.single),
      ),
    );
  }
}
