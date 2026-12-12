import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:audio_io/audio_io.dart' show MicStream;
import 'package:midi_io/midi_io.dart' show MidiConnection;
import 'package:practice_engine/practice_engine.dart' show NoteNames;
import 'package:score_model/score_model.dart';

import '../state/guitar.dart';
import '../state/note_system.dart';
import '../state/providers.dart';
import '../state/services.dart';
import '../theme.dart';
import '../views/fretboard_view.dart';
import '../views/keyboard.dart';
import '../views/recorder_fingering.dart';
import '../platform/keep_awake.dart';

const _sustain = 64;
const _lowest = 21, _highest = 108;

/// The keys and nothing else: touch or a MIDI keyboard plays the piano sound,
/// with no score, no judging and no progress.
class FreeplayScreen extends ConsumerStatefulWidget {
  const FreeplayScreen({super.key});

  @override
  ConsumerState<FreeplayScreen> createState() => _FreeplayScreenState();
}

class _FreeplayScreenState extends ConsumerState<FreeplayScreen> {
  final _highlights = ValueNotifier(const KeyHighlights());
  final _touch = <int>{};

  // How many neck strings ring each pitch, until the neck moves those strings; only the highlight times out.
  final _plucked = <int, int>{};
  final _ringShown = <int, Timer>{};
  final _midi = <int>{};
  final _midiEchoed = <int>{};
  final _subs = <StreamSubscription<Object?>>[];
  MidiConnection? _connection;
  MasterClock? _clock;
  SoundSink? _sink;
  Object? _soundError;
  var _allNames = false;
  var _pedal = false;
  int? _low;
  int? _octaves;
  KeyboardLayout? _layout;
  (int, int)? _layoutRange;
  var _ownSound = false;
  int? _lastFret;
  FretboardLayout? _neck;

  /// The recorder note whose holes are shown: the last one heard or tapped.
  final _shown = ValueNotifier<int?>(null);
  MicService? _micService;
  StreamSubscription<Object?>? _micSub;
  var _micAsked = false;

  @override
  void initState() {
    super.initState();
    unawaited(_startSound());
    ref.listenManual(midiProvider, (_, midi) => _listenTo(midi), fireImmediately: true);
    ref.listenManual(activeInstrumentProvider, (_, p) {
      final profile = p.value;
      if (profile != null && profile.id == 'recorder' && !_micAsked) unawaited(_listenToMic(profile));
    }, fireImmediately: true);
  }

  /// The recorder follows the note the microphone hears, when the mic is the chosen input.
  Future<void> _listenToMic(InstrumentProfile profile) async {
    _micAsked = true;
    final service = ref.read(micServiceProvider);
    if (await ref.read(databaseProvider).setting('inputDevice') != 'mic' || !mounted) return;
    final MicStream? mic;
    try {
      mic = await service.available() ? await service.open() : null;
    } on Object catch (e) {
      debugPrint('Free play could not open the microphone: $e');
      return;
    }
    if (mic == null) return;
    if (!mounted) {
      unawaited(service.close());
      return;
    }
    _micService = service;
    mic.setInstrument(profile.range, polyphonic: false);
    _micSub = mic.notes.listen((n) {
      final p = n.pitch;
      if (p != null && n.on) _shown.value = p;
    });
  }

  Future<void> _startSound() async {
    try {
      final (clock, sink) = await ref.read(audioServiceProvider).speaker();
      if (mounted) {
        setState(() {
          _clock = clock;
          _sink = sink;
        });
      }
    } on Object catch (e) {
      if (mounted) setState(() => _soundError = e);
    }
  }

  void _listenTo(MidiState midi) {
    final c = midi.connection;
    final changed = !identical(c, _connection);
    if (_pedal && (changed || (midi.makesOwnSound && !_ownSound))) _setPedal(false);
    _ownSound = midi.makesOwnSound;
    if (!changed) return;
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _subs.clear();
    for (final p in _midi.toList()) {
      _play(p, false, 0, midi: true);
    }
    _connection = c;
    if (c == null) return;
    _subs
      ..add(
        c.notes.listen((n) {
          final p = n.pitch;
          if (p != null) _play(p, n.on, n.velocity, midi: true);
        }),
      )
      ..add(
        c.controls.listen((cc) {
          if (cc.controller == _sustain && !ref.read(midiProvider).makesOwnSound) {
            if (mounted) setState(() => _pedal = cc.value >= 64);
            _cc(_sustain, cc.value);
          }
        }),
      );
  }

  void _cc(int cc, int value) {
    final clock = _clock, sink = _sink;
    if (clock != null && sink != null) sink.scheduleCc(cc, value, clock.now());
  }

  Set<int> get _held => {..._touch, ..._midi, ..._ringShown.keys};

  static const _ringFor = Duration(milliseconds: 2500);

  /// A neck pluck: a new note on a string stops that string's old one; otherwise the synth lets it fade.
  void _pluck(int pitch, bool down) {
    if (!mounted) return;
    final clock = _clock, sink = _sink;
    final strings = _plucked[pitch] ?? 0;
    if (down) {
      if (clock != null && sink != null) {
        if (_sounding(pitch)) sink.scheduleNoteOff(pitch, clock.now());
        sink.scheduleNoteOn(pitch, 90, clock.now());
      }
      _plucked[pitch] = strings + 1;
      _ringShown.remove(pitch)?.cancel();
      _ringShown[pitch] = Timer(_ringFor, () {
        _ringShown.remove(pitch);
        if (mounted) _highlights.value = KeyHighlights(pressed: _held);
      });
      _follow(pitch);
    } else if (strings > 1) {
      _plucked[pitch] = strings - 1;
    } else {
      _plucked.remove(pitch);
      _ringShown.remove(pitch)?.cancel();
      if (clock != null && sink != null && !_sounding(pitch)) sink.scheduleNoteOff(pitch, clock.now());
    }
    _highlights.value = KeyHighlights(pressed: _held);
  }

  bool _sounding(int pitch) => _touch.contains(pitch) || _midiEchoed.contains(pitch) || _plucked.containsKey(pitch);

  /// The sink note stays on while touch or an echoed MIDI key still holds it.
  void _play(int pitch, bool down, int velocity, {required bool midi}) {
    // A finger still down when the screen closed lifts afterwards; dispose already silenced it.
    if (!mounted) return;
    final was = _sounding(pitch);
    final echo = !midi || !ref.read(midiProvider).makesOwnSound;
    if (down) {
      (midi ? _midi : _touch).add(pitch);
      if (midi) echo ? _midiEchoed.add(pitch) : _midiEchoed.remove(pitch);
    } else {
      (midi ? _midi : _touch).remove(pitch);
      if (midi) _midiEchoed.remove(pitch);
    }
    final clock = _clock, sink = _sink;
    if (clock != null && sink != null) {
      if (down && echo) {
        if (was) sink.scheduleNoteOff(pitch, clock.now());
        sink.scheduleNoteOn(pitch, velocity, clock.now());
      } else if (!down && was && !_sounding(pitch)) {
        sink.scheduleNoteOff(pitch, clock.now());
      }
    }
    _highlights.value = KeyHighlights(pressed: _held);
    if (down) _follow(pitch);
  }

  /// A MIDI note off the visible keys moves them by octaves until it shows.
  void _follow(int pitch) {
    final low = _low, octaves = _octaves;
    if (low == null || octaves == null) return;
    final high = low + octaves * 12;
    if (pitch < _visibleLow(low)) {
      setState(() => _low = _clampLow(low - ((low - pitch + 11) ~/ 12) * 12, octaves));
    } else if (pitch > high) {
      setState(() => _low = _clampLow(low + ((pitch - high + 11) ~/ 12) * 12, octaves));
    }
  }

  /// The lowest octave also shows A0 to B0, the keys below the piano's first C.
  static int _visibleLow(int low) => low <= 24 ? _lowest : low;

  static int _clampLow(int low, int octaves) => low.clamp(24, math.max(24, _highest - octaves * 12));

  void _shift(int octaves) => setState(() => _low = _clampLow(_low! + 12 * octaves, _octaves!));

  void _zoom(int by) => setState(() {
    _octaves = (_octaves! + by).clamp(1, 7);
    _low = _clampLow(_low!, _octaves!);
  });

  void _setPedal(bool on) {
    setState(() => _pedal = on);
    _cc(_sustain, on ? 127 : 0);
  }

  @override
  void dispose() {
    for (final t in _ringShown.values) {
      t.cancel();
    }
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    final clock = _clock, sink = _sink;
    if (clock != null && sink != null) {
      sink.scheduleCc(_sustain, 0, clock.now());
      sink.allNotesOff();
    }
    unawaited(_micSub?.cancel());
    // Kept from opening: ref is not usable once the screen is unmounting.
    if (_micService case final mic?) unawaited(mic.close());
    _highlights.dispose();
    _shown.dispose();
    super.dispose();
  }

  Widget _heldAndStatus(ThemeData theme, NoteNames system, String status, {required bool pedal}) {
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: ValueListenableBuilder(
                    valueListenable: _highlights,
                    builder: (context, h, _) {
                      final held = (h.pressed.toList()..sort()).map((p) => noteLabel(p, system, octave: true));
                      return Text(
                        held.isEmpty ? ' ' : held.join('  '),
                        key: const Key('heldNotes'),
                        style: theme.textTheme.displaySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: FeedbackColours.pressed,
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  status,
                  style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (pedal) ...[
            const SizedBox(width: 16),
            FilterChip(
              key: const Key('pedal'),
              avatar: const Icon(Icons.keyboard_double_arrow_down),
              label: const Text('Pedal'),
              tooltip: 'Hold notes like the sustain pedal',
              selected: _pedal,
              showCheckmark: false,
              onSelected: _sink == null ? null : _setPedal,
            ),
          ],
        ],
      ),
    );
  }

  /// Every note the recorder plays, to tap and hear; sharps sit lower and darker as on a keyboard diagram.
  Widget _noteStrip(ThemeData theme, NoteNames system, PitchRange range) {
    final scheme = theme.colorScheme;
    return SizedBox(
      height: 76,
      child: ListView(
        key: const Key('recorderNotes'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        children: [
          for (var p = range.low; p <= range.high; p++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Listener(
                onPointerDown: (_) {
                  _shown.value = p;
                  _play(p, true, 90, midi: false);
                },
                onPointerUp: (_) => _play(p, false, 0, midi: false),
                onPointerCancel: (_) => _play(p, false, 0, midi: false),
                child: ValueListenableBuilder(
                  valueListenable: _shown,
                  builder: (context, shown, _) {
                    final sharp = KeyboardLayout.isBlack(p);
                    final on = shown == p;
                    return Container(
                      key: ValueKey('recorderNote-$p'),
                      width: 52,
                      margin: EdgeInsets.only(top: sharp ? 8 : 0),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: on
                            ? FeedbackColours.pressed
                            : sharp
                            ? scheme.surfaceContainerHighest
                            : scheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: scheme.outlineVariant),
                      ),
                      child: Text(
                        noteLabel(p, system, octave: true),
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: on ? Colors.white : scheme.onSurface,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => KeepAwake(child: _screen(context));

  Widget _screen(BuildContext context) {
    final theme = Theme.of(context);
    final midi = ref.watch(midiProvider);
    final system = ref.watchNoteSystem();
    final device = midi.connection?.device.name;
    final profile = ref.watch(activeInstrumentProvider).value;
    final guitar = profile?.fretted ?? false;
    final recorder = profile?.id == 'recorder';
    final tuning = ref.watch(guitarProvider).value?.tuning ?? GuitarTuning.standard;
    final status = _soundError != null
        ? 'The sound could not start: $_soundError'
        : device != null
        ? 'Playing from $device'
        : guitar
        ? 'Touch a string at a fret, or connect a MIDI instrument in Instrument setup'
        : recorder
        ? 'Play into the microphone, or tap a note to see its fingering and hear it'
        : 'Touch the keys, or connect a keyboard in Instrument setup';

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          autofocus: true,
          icon: const BackButtonIcon(),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => Navigator.maybePop(context),
        ),
        title: const Text('Free play'),
        actions: [
          if (guitar) ...[
            IconButton(
              key: const Key('fewerFrets'),
              tooltip: 'Fewer, wider frets',
              icon: const Icon(Icons.zoom_in),
              onPressed: _lastFret == null || _lastFret! <= 5 ? null : () => setState(() => _lastFret = _lastFret! - 2),
            ),
            IconButton(
              key: const Key('moreFrets'),
              tooltip: 'More frets',
              icon: const Icon(Icons.zoom_out),
              onPressed: _lastFret == null || _lastFret! >= 15
                  ? null
                  : () => setState(() => _lastFret = _lastFret! + 2),
            ),
            const SizedBox(width: 8),
          ] else if (!recorder) ...[
            IconButton(
              key: const Key('octaveDown'),
              tooltip: 'Octave down',
              icon: const Icon(Icons.chevron_left),
              onPressed: _low == null || _low! <= 24 ? null : () => _shift(-1),
            ),
            IconButton(
              key: const Key('octaveUp'),
              tooltip: 'Octave up',
              icon: const Icon(Icons.chevron_right),
              onPressed: _low == null || _low! + _octaves! * 12 >= _highest ? null : () => _shift(1),
            ),
            IconButton(
              key: const Key('fewerKeys'),
              tooltip: 'Fewer, bigger keys',
              icon: const Icon(Icons.zoom_in),
              onPressed: _octaves == null || _octaves! <= 1 ? null : () => _zoom(-1),
            ),
            IconButton(
              key: const Key('moreKeys'),
              tooltip: 'More keys',
              icon: const Icon(Icons.zoom_out),
              onPressed: _octaves == null || _octaves! >= 7 ? null : () => _zoom(1),
            ),
            IconButton(
              key: const Key('noteNames'),
              tooltip: _allNames ? 'Name only the Cs' : 'Name every key',
              isSelected: _allNames,
              icon: const Icon(Icons.abc),
              onPressed: () => setState(() => _allNames = !_allNames),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, box) {
            if (recorder) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: 2, child: _heldAndStatus(theme, system, status, pedal: false)),
                  Expanded(
                    flex: 3,
                    child: ValueListenableBuilder(
                      valueListenable: _shown,
                      builder: (context, p, _) => RecorderFingeringView(pitch: p, names: system),
                    ),
                  ),
                  _noteStrip(theme, system, profile!.range),
                ],
              );
            }
            if (guitar) {
              _lastFret ??= box.maxWidth >= 700 ? 12 : 7;
              if (_neck?.lastFret != _lastFret || _neck?.tuning != tuning) {
                _neck = FretboardLayout(tuning: tuning, lastFret: _lastFret!);
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: 2, child: _heldAndStatus(theme, system, status, pedal: false)),
                  Expanded(
                    flex: 3,
                    child: FretboardView(
                      key: const Key('freeplayNeck'),
                      layout: _neck!,
                      highlights: _highlights,
                      letRing: true,
                      onNote: _pluck,
                    ),
                  ),
                ],
              );
            }
            // Keys about a phone's thumb wide at first; the zoom buttons change it after.
            _octaves ??= (box.maxWidth / 7 / 56).floor().clamp(2, 4);
            _low ??= _clampLow(60 - 12 * (_octaves! ~/ 2), _octaves!);
            final from = _visibleLow(_low!), to = math.min(_highest, _low! + _octaves! * 12);
            if (_layoutRange != (from, to)) {
              _layoutRange = (from, to);
              _layout = KeyboardLayout(PitchRange(from, to));
            }
            final layout = _layout!;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 2, child: _heldAndStatus(theme, system, status, pedal: true)),
                Expanded(
                  flex: 3,
                  child: KeyboardView(
                    layout: layout,
                    highlights: _highlights,
                    noteNames: _allNames ? system : NoteNames.off,
                    system: system,
                    pressedColour: FeedbackColours.pressed,
                    onKey: (p, down) => _play(p, down, 90, midi: false),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
