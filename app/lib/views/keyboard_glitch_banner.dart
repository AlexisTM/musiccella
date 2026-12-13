import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/services.dart';

const rockjamGlitchInfo =
    'The Rockjam MIDI pianos break if a key was pressed before being connected through USB '
    'or if the connection is unstable.';

/// Tells the player, on any screen, that their keyboard is in its firmware glitch mode and how to get out.
class KeyboardGlitchBanner extends ConsumerWidget {
  const KeyboardGlitchBanner({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final midi = ref.watch(midiProvider);
    final c = midi.connection;
    if (c == null || !midi.rockjamFix) return child;
    return StreamBuilder<bool>(
      key: ValueKey(c),
      stream: c.glitchChanges,
      initialData: c.glitched,
      builder: (context, snap) {
        if (snap.data != true) return child;
        final scheme = Theme.of(context).colorScheme;
        return Column(
          children: [
            Material(
              color: scheme.errorContainer,
              child: SafeArea(
                bottom: false,
                child: ListTile(
                  leading: Icon(Icons.warning_amber_rounded, color: scheme.onErrorContainer),
                  title: Text(
                    '${c.device.name} glitched and its held keys were released. '
                    'Press C2, or unplug it and plug it back without touching the keys.',
                    style: TextStyle(color: scheme.onErrorContainer, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(rockjamGlitchInfo, style: TextStyle(color: scheme.onErrorContainer)),
                ),
              ),
            ),
            Expanded(
              child: MediaQuery.removePadding(context: context, removeTop: true, child: child),
            ),
          ],
        );
      },
    );
  }
}
