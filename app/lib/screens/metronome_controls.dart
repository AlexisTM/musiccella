import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/metronome.dart';
import '../state/services.dart';

/// On or off, and how loud; changes are heard right away.
class MetronomeControls extends ConsumerWidget {
  const MetronomeControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(metronomeProvider).value ?? const MetronomeSettings();
    final ctrl = ref.read(metronomeProvider.notifier);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SwitchListTile(
          key: const Key('metronomeOn'),
          secondary: Icon(m.on ? Icons.av_timer : Icons.timer_off_outlined),
          title: const Text('Metronome'),
          subtitle: const Text('Clicks on the beat and counts you in'),
          value: m.on,
          onChanged: ctrl.setOn,
        ),
        ListTile(
          leading: const Icon(Icons.volume_down),
          title: Slider(
            key: const Key('metronomeVolume'),
            value: m.volume,
            divisions: 10,
            label: '${(m.volume * 100).round()}%',
            onChanged: m.on ? ctrl.setVolume : null,
            // One click at the new level, to hear it.
            onChangeEnd: (_) async {
              final (clock, sink) = await ref.read(audioServiceProvider).speaker();
              sink.scheduleClick(clock.now(), accent: true);
            },
          ),
          trailing: const Icon(Icons.volume_up),
        ),
      ],
    );
  }
}

/// The toolbar's metronome button: shows whether it clicks, opens the controls.
class MetronomeButton extends ConsumerWidget {
  const MetronomeButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(metronomeProvider).value?.on ?? true;
    return IconButton(
      key: const Key('metronome'),
      tooltip: on ? 'Metronome on' : 'Metronome off',
      isSelected: on,
      icon: const Icon(Icons.timer_off_outlined),
      selectedIcon: const Icon(Icons.av_timer),
      onPressed: () => showMetronomeDialog(context),
    );
  }
}

Future<void> showMetronomeDialog(BuildContext context) => showDialog<void>(
  context: context,
  builder: (d) => AlertDialog(
    contentPadding: const EdgeInsets.symmetric(vertical: 16),
    content: const SizedBox(width: 360, child: MetronomeControls()),
    actions: [TextButton(autofocus: true, onPressed: () => Navigator.pop(d), child: const Text('Done'))],
  ),
);
