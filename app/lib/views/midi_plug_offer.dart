import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/services.dart';

/// On any screen: a MIDI device was just plugged in, and one tap connects it.
class MidiPlugOffer extends ConsumerWidget {
  const MidiPlugOffer({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keeps the MIDI controller running, which is what notices devices.
    ref.watch(midiProvider.select((m) => m.connection));
    final device = ref.watch(midiOfferProvider);
    if (device == null) return child;
    final offers = ref.read(midiOfferProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Material(
          color: scheme.primaryContainer,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  Icon(Icons.piano, color: scheme.onPrimaryContainer),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '${device.name} plugged in',
                      style: TextStyle(color: scheme.onPrimaryContainer, fontWeight: FontWeight.w600),
                    ),
                  ),
                  FilledButton(onPressed: () => unawaited(offers.accept()), child: const Text('Connect')),
                  // Above the navigator: no overlay for a tooltip.
                  IconButton(
                    icon: Icon(Icons.close, color: scheme.onPrimaryContainer, semanticLabel: 'Not now'),
                    onPressed: offers.dismiss,
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: MediaQuery.removePadding(context: context, removeTop: true, child: child),
        ),
      ],
    );
  }
}
