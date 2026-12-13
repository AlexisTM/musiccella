import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:midi_io/midi_io.dart';
import 'package:score_model/score_model.dart';

import '../state/providers.dart';
import '../state/services.dart';

/// Offers to measure a keyboard the first time it connects, from wherever the app is.
class KeyboardRangeOffer extends ConsumerWidget {
  const KeyboardRangeOffer({super.key, required this.navigator, required this.child});
  final GlobalKey<NavigatorState> navigator;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(midiProvider, (was, now) {
      final c = now.connection;
      if (c == null || !now.offerRange || (was?.offerRange ?? false)) return;
      final at = navigator.currentContext;
      if (at == null) return;
      unawaited(ref.read(midiProvider.notifier).rangeOffered());
      unawaited(
        showDialog<void>(
          context: at,
          barrierDismissible: false,
          builder: (_) => _MeasureDialog(connection: c),
        ),
      );
    });
    return child;
  }
}

class _MeasureDialog extends ConsumerStatefulWidget {
  const _MeasureDialog({required this.connection});
  final MidiConnection connection;

  @override
  ConsumerState<_MeasureDialog> createState() => _MeasureDialogState();
}

class _MeasureDialogState extends ConsumerState<_MeasureDialog> {
  final _cal = MidiRangeCalibration();
  late final StreamSubscription<NoteInput> _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.connection.notes.listen((n) {
      if (!n.on || n.pitch == null) return;
      setState(() => _cal.onNote(n.pitch!));
      final r = _cal.result;
      if (r != null) unawaited(_save(r));
    });
    // The keyboard unplugged: nothing left to measure.
    unawaited(widget.connection.done.then((_) => _close()));
  }

  Future<void> _save(PitchRange range) async {
    await _sub.cancel();
    await ref.read(instrumentRepoProvider).save(widget.connection.device.name, Profiles.piano(range));
    ref.invalidate(activeInstrumentProvider);
    _close();
  }

  void _close() {
    if (mounted && ModalRoute.of(context)?.isCurrent == true) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    unawaited(_sub.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    icon: const Icon(Icons.piano),
    title: Text(_cal.step == MidiCalibrationStep.lowest ? 'Press the lowest key' : 'Now press the highest key'),
    content: Text(
      _cal.error ??
          'New keyboard: ${widget.connection.device.name}. Its first and last key tell the app its size, '
              'so pieces fit it.',
    ),
    // Without a measure the app assumes a full piano.
    actions: [TextButton(onPressed: () => _save(Profiles.fullRange), child: const Text('Skip (88 keys)'))],
  );
}
