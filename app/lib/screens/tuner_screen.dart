import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:math' as math;

import 'package:audio_io/audio_io.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:instrument_kit/instrument_kit.dart' show GuitarTuning;
import 'package:practice_engine/practice_engine.dart' show NoteNames;
import 'package:score_model/score_model.dart' show PitchRange;

import '../state/guitar.dart';
import '../state/note_system.dart';
import '../state/providers.dart';
import '../state/services.dart';
import '../state/tuning.dart';
import '../theme.dart';
import '../views/keyboard.dart';
import '../views/tuner_meter.dart';
import '../platform/keep_awake.dart';

enum MicProblem { missing, denied }

class TunerMicException implements Exception {
  const TunerMicException(this.problem);
  final MicProblem problem;

  @override
  String toString() => 'TunerMicException(${problem.name})';
}

/// What the tuner hears, null while no steady note is heard. Opens the shared
/// mic for as long as someone listens.
final tunerReadingsProvider = StreamProvider.autoDispose<TunerReading?>((ref) async* {
  final mics = ref.read(micServiceProvider);
  if (!ref.read(deviceInfoProvider).microphone) throw const TunerMicException(MicProblem.missing);
  if (!await mics.available()) throw const TunerMicException(MicProblem.denied);
  final profile = await ref.watch(activeInstrumentProvider.future);
  var tuning = await ref.read(instrumentTuningProvider.future);
  if (!ref.mounted) return;
  final strike = _StrikeBest();
  SendPort? toWorker;
  ref.listen(instrumentTuningProvider, (_, next) {
    final t = next.value;
    if (t == null) return;
    // Start over, or another instrument: the strike held belongs to what came before.
    if (t.profile.id != profile.id || t.notesLearned < tuning.notesLearned) strike.take();
    tuning = t;
    toWorker?.send(_targets(t));
  });
  // Commits also run on dispose, when ref can no longer read.
  final container = ref.container;
  final mic = await mics.open();
  if (mic == null) {
    if (!ref.mounted) return;
    throw const TunerMicException(MicProblem.denied);
  }
  if (!ref.mounted) {
    await mics.close();
    return;
  }
  ref.onDispose(() => unawaited(mics.close()));
  // The mic's notes go unused here; the monophonic path costs less. Left alone
  // when shared, so whoever else listens keeps their settings.
  if (!mics.shared) {
    mic.setInstrument(profile.range, polyphonic: false, stretchCentsPerOctave: profile.stretchCentsPerOctave);
  }
  void commit() {
    final best = strike.take();
    if (best == null) return;
    // On an instrument switch the notifier is already loading the new profile by the next event.
    unawaited(
      Future(() async {
        if ((await container.read(instrumentTuningProvider.future)).profile.id != profile.id) return;
        // Read the notifier now: a rebuild replaces it, and the old one no longer learns.
        await container.read(instrumentTuningProvider.notifier).record(best.$1, best.$2.b, best.$2.sigmaB);
      }),
    );
  }

  final replies = ReceivePort();
  Isolate? worker;
  ref.onDispose(() {
    // The worker builds its tuner on the first block, so killing it before the handshake leaks nothing.
    final port = toWorker;
    port == null ? worker?.kill() : port.send(null);
    replies.close();
    commit();
  });
  worker = await Isolate.spawn(_tunerWorker, (
    replies.sendPort,
    ref.read(audioServiceProvider).engine?.sampleRate ?? 48000,
    profile.range,
    profile.polyphonic,
  ));
  if (!ref.mounted) {
    worker.kill();
    return;
  }
  final inbox = StreamIterator<Object?>(replies);
  if (!await inbox.moveNext()) return;
  final port = toWorker = inbox.current! as SendPort;
  port.send(_targets(tuning));
  final blocks = mic.blocks.listen((b) => port.send(TransferableTypedData.fromList([b.samples])));
  ref.onDispose(() => unawaited(blocks.cancel()));
  yield null;
  while (await inbox.moveNext()) {
    final r = inbox.current as TunerReading?;
    if (strike.ends(r)) commit();
    strike.offer(r);
    yield r;
  }
}, retry: (_, _) => null);

/// Target first partial and expected stiffness of every MIDI pitch.
(Float64List, Float64List) _targets(InstrumentTuning t) => (
  Float64List.fromList([for (var p = 0; p < 128; p++) t.targetHz(p)]),
  Float64List.fromList([for (var p = 0; p < 128; p++) t.expectedB(p)]),
);

/// Runs the tuner off the UI isolate. Takes targets, mic blocks, and null to
/// stop; sends its port first, then each new reading.
void _tunerWorker((SendPort, int, PitchRange, bool) args) {
  final (out, sampleRate, range, struck) = args;
  late (Float64List, Float64List) targets;
  Tuner? tuner;
  TunerReading? last;
  final inbox = ReceivePort();
  out.send(inbox.sendPort);
  inbox.listen((m) {
    switch (m) {
      case final (Float64List, Float64List) t:
        targets = t;
      case final TransferableTypedData samples:
        final r = (tuner ??= Tuner(
          sampleRate: sampleRate,
          range: range,
          target: (p) => targets.$1[p.clamp(0, 127)],
          priorB: (p) => targets.$2[p.clamp(0, 127)],
          followStrikes: struck,
        )).process(samples.materialize().asFloat32List());
        if (!identical(r, last)) out.send(last = r);
      case null:
        tuner?.dispose();
        inbox.close();
    }
  });
}

/// The best stiffness measured during one strike. A strike ends when the note
/// stops or changes, or when the fit starts over (a new strike, a pin turning).
class _StrikeBest {
  (int, PartialFit)? _best;

  static bool _usable(PartialFit f) => f.seconds >= 0.3 && f.partials.length >= 5 && f.b > 0 && f.sigmaB < 0.05 * f.b;

  bool ends(TunerReading? r) {
    final best = _best;
    if (best == null) return false;
    final f = r?.fit;
    return r == null || r.pitch != best.$1 || (f != null && f.seconds < best.$2.seconds - 0.05);
  }

  void offer(TunerReading? r) {
    final f = r?.fit;
    if (r == null || f == null || !_usable(f)) return;
    final best = _best;
    if (best == null || f.sigmaB / f.b < best.$2.sigmaB / best.$2.b) _best = (r.pitch, f);
  }

  (int, PartialFit)? take() {
    final b = _best;
    _best = null;
    return b;
  }
}

/// Listens to the user's instrument and shows the nearest note, in the
/// instrument's written pitch, with a cents meter that turns green in tune.
class TunerScreen extends ConsumerWidget {
  const TunerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => KeepAwake(child: _screen(context, ref));

  Widget _screen(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(activeInstrumentProvider).value;
    final transposition = profile?.transposition ?? 0;
    final strings = profile?.fretted ?? false
        ? (ref.watch(guitarProvider).value?.tuning ?? GuitarTuning.standard)
        : null;
    final tuning = ref.watch(instrumentTuningProvider).value;
    final stiff = tuning?.profile.stiffStrings ?? false;
    return Scaffold(
      appBar: AppBar(
        // Nothing else on this screen takes focus, so a remote starts here.
        leading: IconButton(
          autofocus: true,
          icon: const BackButtonIcon(),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => Navigator.maybePop(context),
        ),
        title: const Text('Tune instrument'),
        actions: [
          if (stiff)
            PopupMenuButton<void>(
              tooltip: 'More',
              itemBuilder: (_) => [
                PopupMenuItem(
                  onTap: () => ref.read(instrumentTuningProvider.notifier).forget(),
                  child: Text('Start over for another ${tuning!.profile.name.toLowerCase()}'),
                ),
              ],
            ),
        ],
      ),
      body: SafeArea(
        // Readings arrive every few milliseconds; only the readout rebuilds for them.
        child: Consumer(
          builder: (context, ref, _) => ref
              .watch(tunerReadingsProvider)
              .when(
                loading: () => const _Message(icon: Icons.mic, text: 'Starting the microphone', busy: true),
                error: (e, _) => _Message(icon: Icons.mic_off, text: _problemText(e)),
                data: (r) => _Readout(
                  reading: r,
                  transposition: transposition,
                  strings: strings,
                  learned: stiff ? tuning!.notesLearned : null,
                  instrument: tuning?.profile.name.toLowerCase() ?? '',
                  system: ref.watchNoteSystem(),
                ),
              ),
        ),
      ),
    );
  }

  static String _problemText(Object e) => switch (e) {
    TunerMicException(problem: MicProblem.missing) => 'This device has no microphone, so the tuner cannot listen.',
    TunerMicException(problem: MicProblem.denied) =>
      'The tuner needs the microphone. Allow it in the system settings, then come back.',
    _ => 'Could not start the microphone: $e',
  };
}

class _Readout extends StatelessWidget {
  const _Readout({
    required this.reading,
    required this.transposition,
    this.strings,
    this.learned,
    this.instrument = '',
    this.system = NoteNames.letters,
  });
  final TunerReading? reading;
  final NoteNames system;
  final int transposition;

  /// A fretted instrument's tuning: the reading aims at the nearest open string.
  final GuitarTuning? strings;

  /// Notes learned on an instrument whose targets stretch; null otherwise.
  final int? learned;
  final String instrument;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final r = reading;
    final target = r == null ? null : nearestString(strings, r.hz);
    final cents = target?.cents ?? r?.cents ?? 0;
    final inTune = r != null && isInTune(cents);
    final written = r == null
        ? null
        : (target == null ? r.pitch : strings!.openPitch(target.stringNumber)) - transposition;
    final noteColour = r == null ? scheme.outline : (inTune ? FeedbackColours.good : scheme.onSurface);
    final big = theme.textTheme.displayLarge!;
    final String status;
    String detail = '';
    if (r == null) {
      status = 'Play a note';
    } else if (inTune) {
      status = 'In tune';
    } else {
      final c = cents.round();
      status = c > 0 ? 'Too high, tune down' : 'Too low, tune up';
      detail = '${c > 0 ? '+' : ''}$c cents';
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Expanded(
              flex: 5,
              child: FittedBox(
                child: written == null
                    ? Icon(Icons.mic_none, size: 160, color: noteColour.withValues(alpha: 0.5))
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            noteLabel(written, system),
                            style: big.copyWith(
                              fontSize: 160,
                              fontWeight: FontWeight.w600,
                              height: 1.1,
                              color: noteColour,
                            ),
                          ),
                          Text('${written ~/ 12 - 1}', style: big.copyWith(fontSize: 64, color: noteColour)),
                        ],
                      ),
              ),
            ),
            if (transposition != 0)
              Text(
                r == null ? '' : 'Concert ${noteLabel(r.pitch, system, octave: true)}',
                style: theme.textTheme.titleMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
            Text(
              status,
              style: theme.textTheme.headlineSmall?.copyWith(
                color: r == null ? scheme.onSurfaceVariant : tuneColour(cents.clamp(-50, 50)),
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(detail, style: theme.textTheme.titleSmall?.copyWith(color: scheme.onSurfaceVariant)),
            const SizedBox(height: 12),
            Flexible(
              flex: 3,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720, maxHeight: 140),
                child: TunerMeter(cents: r == null ? null : cents.clamp(-50, 50).toDouble()),
              ),
            ),
            if (strings != null) ...[
              const SizedBox(height: 12),
              _StringRow(tuning: strings!, current: target?.stringNumber, inTune: inTune),
            ],
            const SizedBox(height: 8),
            Text(
              [
                r == null ? 'Listening' : '${r.hz.toStringAsFixed(1)} Hz',
                if (learned != null)
                  learned == 0 ? 'Learns your $instrument as you play' : 'Fitted to your $instrument: $learned notes',
              ].join('  ·  '),
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// The open string nearest to [hz] within a tritone, and how far off it is.
({int stringNumber, double cents})? nearestString(GuitarTuning? tuning, double hz) {
  if (tuning == null || hz <= 0) return null;
  ({int stringNumber, double cents})? best;
  for (var s = 1; s <= tuning.strings; s++) {
    final target = 440 * math.pow(2, (tuning.openPitch(s) - 69) / 12);
    final c = 1200 * math.log(hz / target) / math.ln2;
    if (c.abs() <= 600 && (best == null || c.abs() < best.cents.abs())) best = (stringNumber: s, cents: c);
  }
  return best;
}

class _StringRow extends StatelessWidget {
  const _StringRow({required this.tuning, required this.current, required this.inTune});
  final GuitarTuning tuning;
  final int? current;
  final bool inTune;

  static const _colours = [
    Color(0xFFE5484D),
    Color(0xFFF0B429),
    Color(0xFF3D7DF5),
    Color(0xFFF08A24),
    Color(0xFF2BAE66),
    Color(0xFF1FA39A),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: [
        for (var s = tuning.strings; s >= 1; s--)
          AnimatedContainer(
            key: ValueKey('string-$s'),
            duration: const Duration(milliseconds: 150),
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: s == current
                  ? (inTune ? FeedbackColours.good : _colours[(s - 1) % _colours.length])
                  : scheme.surfaceContainerHighest,
            ),
            child: Text(
              tuning.label(s),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: s == current ? Colors.white : scheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.busy = false});
  final IconData icon;
  final String text;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            busy ? const CircularProgressIndicator() : Icon(icon, size: 48, color: theme.colorScheme.outline),
            const SizedBox(height: 16),
            Text(text, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
