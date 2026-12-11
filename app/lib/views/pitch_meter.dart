import 'package:flutter/material.dart';
import 'package:practice_engine/practice_engine.dart';

import 'keyboard.dart';

/// Visualizer for instruments without lanes: the note to play next to the
/// note last heard.
class PitchMeter extends StatelessWidget {
  const PitchMeter({
    super.key,
    required this.expected,
    required this.heard,
    this.noteNames = NoteNames.letters,
    this.system = NoteNames.letters,
  });

  final ValueNotifier<Set<int>> expected;
  final ValueNotifier<int?> heard;
  final NoteNames noteNames;
  final NoteNames system;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final names = noteNames == NoteNames.off ? system : noteNames;
    return ListenableBuilder(
      listenable: Listenable.merge([expected, heard]),
      builder: (context, _) {
        final got = heard.value;
        final want = expected.value.isEmpty
            ? null
            : got == null
            ? expected.value.first
            : expected.value.reduce((a, b) => (a - got).abs() <= (b - got).abs() ? a : b);
        final ok = want != null && got == want;
        return Container(
          color: theme.colorScheme.surfaceContainerLow,
          alignment: Alignment.center,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _Cell(label: 'Play', value: want == null ? '-' : noteLabel(want, names, octave: true)),
              Icon(
                ok ? Icons.check_circle : Icons.hearing,
                size: 40,
                color: ok ? Colors.green : theme.colorScheme.outline,
              ),
              _Cell(label: 'Heard', value: got == null ? '-' : noteLabel(got, names, octave: true)),
            ],
          ),
        );
      },
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      Text(value, style: Theme.of(context).textTheme.displaySmall),
    ],
  );
}
