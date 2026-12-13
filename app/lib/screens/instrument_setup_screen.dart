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
import '../state/heard_notes.dart';
import '../theme.dart';
import '../views/keyboard_glitch_banner.dart' show rockjamGlitchInfo;
import '../views/keyboard.dart' show noteLabel;
import '../views/mic_button.dart';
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
    _instrument = await ref.read(instrumentIdProvider.future) ?? 'piano';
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

  String get _input => ref.watch(inputDeviceProvider).value ?? 'none';

  String get _deviceKey =>
      ref.read(midiProvider).connection?.device.key ?? ref.read(inputDeviceProvider).value ?? 'none';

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

  Future<void> _forgetMidi(BuildContext context) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Forget remembered MIDI devices?'),
        content: const Text(
          'Keyboards stop connecting by themselves, and what was set for each one (range, speakers, '
          'Rockjam fix, timing) is cleared. A keyboard plugged in is offered again.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Forget')),
        ],
      ),
    );
    if (sure != true) return;
    final n = await ref.read(midiProvider.notifier).forgetRemembered();
    if (mounted) setState(() => _status = n == 1 ? 'Forgot 1 MIDI device.' : 'Forgot $n MIDI devices.');
  }

  Future<void> _setInput(String key) async {
    final midi = ref.read(midiProvider.notifier);
    if (key == 'mic') {
      if (!await toggleMic(context, ref, true)) return;
    } else {
      await ref.read(inputDeviceProvider.notifier).set(key);
    }
    if (key != 'midi') await midi.disconnect();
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
          if (midi.connection != null && _instrument == 'piano')
            SwitchListTile(
              key: const Key('rockjamFix'),
              contentPadding: const EdgeInsets.only(left: 56, right: 16),
              title: const Text('Rockjam MIDI firmware fix'),
              subtitle: const Text(
                '$rockjamGlitchInfo Detects it, releases the held keys and tells you how to fix it. '
                'Leave off for any other keyboard.',
              ),
              value: midi.rockjamFix,
              onChanged: (v) => ref.read(midiProvider.notifier).setRockjamFix(v),
            ),
          ListTile(
            key: const Key('forgetMidi'),
            contentPadding: const EdgeInsets.only(left: 56, right: 16),
            title: const Text('Forget remembered MIDI devices'),
            subtitle: const Text('They stop connecting by themselves, and their settings and ranges are cleared.'),
            trailing: const Icon(Icons.delete_sweep),
            onTap: () => _forgetMidi(context),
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
          if (device.microphone && _input == 'mic') const MicTryPanel(),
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
            _MidiOutLatency(key: ValueKey(midi.connection!.device.key), deviceName: midi.connection!.device.key),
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
    'pianoElectric': 'Mellow and bell-like, a tine electric piano',
    'pianoFelt': 'Soft and close, a felted upright',
    'pianoBright': 'Bright and jangly, a honky-tonk upright',
  };

  Future<void> _use(BuildContext context, WidgetRef ref, String sound, String name) async {
    try {
      await ref.read(audioServiceProvider).choose(instrument, sound);
    } on Object catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not use $name: $e')));
      }
    }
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
          // Toggleable tiles report a tap on the picked sound as null: it plays again, to compare.
          onChanged: (v) {
            if (v == null || v == chosen) {
              unawaited(ref.read(audioServiceProvider).preview(instrument));
            } else {
              _use(context, ref, v, names[v] ?? v);
            }
          },
          child: Column(
            children: [
              for (final (id, label, detail) in builtIn)
                RadioListTile<String>(
                  key: ValueKey('sound-$id'),
                  toggleable: true,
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
                  toggleable: true,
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

/// How the mic judges strikes: one pick among the response modes and the AI, then the AI's own options.
class MicResponseTile extends ConsumerWidget {
  const MicResponseTile({super.key});

  static const _padding = EdgeInsets.only(left: 56, right: 16);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(micDetectionProvider).value ??
        const MicDetectionSettings(MicDetection.standard, MicDetection.defaultAiDeadlineMs);
    final ai = settings.detection == MicDetection.ai && ref.watch(mpeAvailableProvider);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _mode(context, ref, ai),
        if (ai &&
            ref.watch(mpeNpuBuiltProvider) &&
            ref.watch(deviceInfoProvider).qualcommNpu &&
            ref.watch(mpeModelProvider).status == MpeModelStatus.ready)
          _npu(ref),
        if (ai && ref.watch(mpeModelProvider).calibration != null) _processor(ref),
      ],
    );
  }

  /// Fast and Chords are the standard detector's response; AI is the network, which judges chords at 100 ms.
  Widget _mode(BuildContext context, WidgetRef ref, bool ai) {
    final theme = Theme.of(context);
    final response = ref.watch(micResponseProvider).value ?? MicResponse.fast;
    final offerAi = ref.watch(mpeAvailableProvider);
    final model = ref.watch(mpeModelProvider).status;
    void load() => unawaited(ref.read(mpeModelProvider.notifier).load());
    const fast = 'fast', chords = 'chords', aiKey = 'ai';
    final selected = ai
        ? aiKey
        : response == MicResponse.fast
        ? fast
        : chords;
    final (String what, Widget? action) = switch (selected) {
      fast => (
        'Names a note about 80 ms after you play it, always within 100 ms. '
            'Best for melodies and quick passages; a chord with low notes may get no verdict.',
        null,
      ),
      chords => (
        'Waits for the low notes of a chord to settle: about 135 ms, up to 200 ms. '
            'Hears the most of each chord.',
        null,
      ),
      _ => switch (model) {
        MpeModelStatus.ready => (
          'In lessons and pieces a neural network judges each chord after hearing 100 ms of it. '
              'Single notes, and free play, use Fast.',
          null,
        ),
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
      },
    };
    return Padding(
      padding: _padding.add(const EdgeInsets.symmetric(vertical: 8)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('How it listens', style: theme.textTheme.titleMedium),
          const SizedBox(height: 2),
          Text(
            'Your timing is measured from the moment you play, so none of these makes you late. '
            'They change how soon the app reacts, and how much of a chord it hears first.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<String>(
              key: const Key('micMode'),
              showSelectedIcon: false,
              segments: [
                const ButtonSegment(value: fast, label: Text('Fast')),
                const ButtonSegment(value: chords, label: Text('Chords')),
                if (offerAi) const ButtonSegment(value: aiKey, label: Text('AI')),
              ],
              selected: {selected},
              onSelectionChanged: (s) {
                final v = s.single;
                // The AI was measured over the fast comb, which also takes the single notes.
                unawaited(
                  ref.read(micResponseProvider.notifier).set(v == chords ? MicResponse.slow : MicResponse.fast),
                );
                unawaited(
                  ref
                      .read(micDetectionProvider.notifier)
                      .setDetection(v == aiKey ? MicDetection.ai : MicDetection.standard),
                );
                if (v == aiKey) load();
              },
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Flexible(child: Text(what, style: theme.textTheme.bodyMedium)),
              if (action != null) ...[const SizedBox(width: 8), action],
            ],
          ),
        ],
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
}

/// Listens while the mic options are on screen: the input gain, and each choice tried on the spot.
class MicTryPanel extends ConsumerStatefulWidget {
  const MicTryPanel({super.key});

  @override
  ConsumerState<MicTryPanel> createState() => _MicTryPanelState();
}

class _MicTryPanelState extends ConsumerState<MicTryPanel> {
  late final MicService _mics = ref.read(micServiceProvider);
  final _heard = HeardNotes(hold: const Duration(seconds: 3));
  MicStream? _mic;
  AudioEngine? _engine;
  StreamSubscription<NoteInput>? _sub;
  String? _failed;

  /// How long each recent strike took to be named, in ms; cleared when the choice changes.
  final _answers = <int>[];

  /// Redraws the automatic gain as it follows the room.
  Timer? _gainTick;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
    ref.listenManual(micResponseProvider, (_, _) => _restart());
    ref.listenManual(micDetectionProvider, (_, _) => _restart());
    ref.listenManual(micInputGainProvider, (_, _) => _restart());
    ref.listenManual(activeInstrumentProvider, (_, _) => _fit());
  }

  void _restart() {
    _heard.clear();
    if (mounted) setState(_answers.clear);
  }

  Future<void> _open() async {
    // The answer times need the engine's clock; the mic must not wait for it.
    unawaited(ref.read(audioServiceProvider).ensure().then((e) => _engine = e, onError: (Object _) => null));
    try {
      final mic = await _mics.open();
      if (mic == null) {
        if (mounted) setState(() => _failed = 'The microphone could not be opened.');
        return;
      }
      if (!mounted) {
        unawaited(_mics.close());
        return;
      }
      _mic = mic;
      _fit();
      _sub = mic.notes.listen(_onNote);
      _gainTick = Timer.periodic(const Duration(milliseconds: 400), (_) {
        if (mounted && ref.read(micInputGainProvider).value == null) setState(() {});
      });
      setState(() {});
    } on Object catch (e) {
      if (mounted) setState(() => _failed = 'The microphone could not be opened: $e');
    }
  }

  void _fit() {
    final mic = _mic, profile = ref.read(activeInstrumentProvider).value;
    if (mic == null || mic.isClosed || profile == null) return;
    mic.setExpected(const {});
    mic.setInstrument(
      profile.range,
      polyphonic: profile.polyphonic,
      stretchCentsPerOctave: profile.stretchCentsPerOctave,
    );
  }

  void _onNote(NoteInput n) {
    final startsChord = n.on && n.pitch != null && _heard.value.isEmpty;
    _heard.add(n);
    final engine = _engine;
    if (!startsChord || engine == null || !mounted) return;
    final ms = (engine.clock.now().micros - n.at.micros) ~/ 1000;
    if (ms < 0 || ms > 2000) return;
    setState(() {
      _answers.add(ms);
      if (_answers.length > 8) _answers.removeAt(0);
    });
  }

  @override
  void dispose() {
    _gainTick?.cancel();
    unawaited(_sub?.cancel());
    if (_mic != null) unawaited(_mics.close());
    _heard.dispose();
    super.dispose();
  }

  /// Automatic follows the room's noise; the slider sets it by hand.
  Widget _gain(ThemeData theme, MicStream? mic) {
    final manual = ref.watch(micInputGainProvider).value;
    final auto = manual == null;
    final now = manual ?? mic?.inputGain.db ?? 0;
    final store = ref.read(micInputGainProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Input gain', style: theme.textTheme.titleSmall),
            const SizedBox(width: 8),
            Text('+${now.round()} dB', key: const Key('micGainValue'), style: theme.textTheme.titleSmall),
            const Spacer(),
            FilterChip(
              key: const Key('micGainAuto'),
              label: const Text('Automatic'),
              selected: auto,
              onSelected: (on) => store.set(on ? null : now.roundToDouble()),
            ),
          ],
        ),
        Slider(
          key: const Key('micGain'),
          min: 0,
          max: 30,
          divisions: 30,
          value: now.clamp(0, 30).toDouble(),
          label: '+${now.round()} dB',
          // Dragging takes it off automatic at once, so the player hears the change.
          onChanged: (v) => store.set(v.roundToDouble()),
        ),
        Text(
          auto
              ? 'Automatic lifts a quiet mic until the room\'s background sits just under what counts as a note. '
                    'It stays low in a noisy room, where a louder mic only hears more noise.'
              : 'Fixed by you. Automatic follows the room instead.',
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final system = ref.watchNoteSystem();
    String chord(Set<int> notes) => (notes.toList()..sort()).map((p) => noteLabel(p, system, octave: true)).join(' ');
    final mic = _mic;
    final sorted = [..._answers]..sort();
    final answer = sorted.isEmpty ? null : sorted[sorted.length ~/ 2];
    return Padding(
      padding: const EdgeInsets.fromLTRB(56, 4, 16, 12),
      child: Card.outlined(
        key: const Key('micTry'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.hearing, color: FeedbackColours.heard),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Microphone check', style: theme.textTheme.titleMedium)),
                  if (mic != null) MicLevel(level: mic.level),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                _failed ??
                    'Play a note, then a chord, from where you usually sit. If nothing shows, raise the gain; '
                        'if notes show while you are not playing, lower it. Then try how it listens above.',
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              _gain(theme, mic),
              const SizedBox(height: 4),
              SizedBox(
                height: 48,
                child: ValueListenableBuilder(
                  valueListenable: _heard,
                  builder: (context, notes, _) => FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      notes.isEmpty ? (mic == null ? '' : 'Listening...') : chord(notes),
                      key: const Key('micTryHeard'),
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: notes.isEmpty ? theme.colorScheme.outline : FeedbackColours.heard,
                      ),
                    ),
                  ),
                ),
              ),
              ValueListenableBuilder(
                valueListenable: _heard.recent,
                builder: (context, recent, _) => Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final c in recent.skip(1)) Chip(label: Text(chord(c)), visualDensity: VisualDensity.compact),
                  ],
                ),
              ),
              if (answer != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Here it names a strike about $answer ms after you play it',
                  key: const Key('micTryDelay'),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
