import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;

import '../state/note_system.dart';
import '../state/providers.dart';
import '../state/services.dart';
import '../theme.dart';
import 'keyboard.dart' show noteLabel;

/// Turns the microphone on or off for the whole app, asking the system first when needed.
Future<bool> toggleMic(BuildContext context, WidgetRef ref, bool on) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final access = await ref.read(inputDeviceProvider.notifier).setMic(on);
  final text = switch (access) {
    MicAccess.granted => null,
    MicAccess.denied => 'Allow the microphone so the app can hear you play.',
    MicAccess.blocked => 'The microphone is blocked for this app. Allow it in the system settings.',
    MicAccess.none => 'This device has no microphone the app can use.',
  };
  if (text != null) {
    messenger?.showSnackBar(
      SnackBar(
        content: Text(text),
        action: access == MicAccess.blocked
            ? SnackBarAction(label: 'Open settings', onPressed: () => openAppSettings())
            : null,
      ),
    );
  }
  return access == MicAccess.granted;
}

/// One tap to listen through the microphone; while on it names what it hears.
class MicButton extends ConsumerWidget {
  const MicButton({super.key, this.heard});

  /// The notes heard last, shown beside the icon.
  final ValueNotifier<Set<int>>? heard;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(deviceInfoProvider).microphone) return const SizedBox.shrink();
    final on = ref.watch(micOnProvider);
    final system = ref.watchNoteSystem();
    final scheme = Theme.of(context).colorScheme;
    final icon = IconButton(
      key: const Key('micToggle'),
      tooltip: on ? 'Stop listening' : 'Listen through the microphone',
      isSelected: on,
      icon: const Icon(Icons.mic_off_outlined),
      selectedIcon: const Icon(Icons.mic),
      style: on ? IconButton.styleFrom(backgroundColor: scheme.primaryContainer) : null,
      onPressed: () => toggleMic(context, ref, !on),
    );
    final h = heard;
    if (!on || h == null) return icon;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        icon,
        ValueListenableBuilder(
          valueListenable: h,
          builder: (context, notes, _) => AnimatedSwitcher(
            duration: const Duration(milliseconds: 120),
            child: Text(
              notes.isEmpty ? '' : (notes.toList()..sort()).map((p) => noteLabel(p, system, octave: true)).join(' '),
              key: ValueKey(notes),
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(color: FeedbackColours.heard, fontWeight: FontWeight.w700),
            ),
          ),
        ),
        const SizedBox(width: 4),
      ],
    );
  }
}

/// How loud the microphone hears the room, so the player sees it is listening.
class MicLevel extends StatelessWidget {
  const MicLevel({super.key, required this.level, this.width = 96});
  final Stream<double> level;
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: StreamBuilder<double>(
      stream: level,
      builder: (context, snap) => ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: LinearProgressIndicator(
          key: const Key('micLevel'),
          value: snap.data ?? 0,
          minHeight: 6,
          color: FeedbackColours.heard,
          backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
        ),
      ),
    ),
  );
}
