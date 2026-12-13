import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:midi_io/midi_io.dart';

import '../platform/usb_reset.dart';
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
        return Column(
          children: [
            _GlitchBar(device: c.device),
            Expanded(
              child: MediaQuery.removePadding(context: context, removeTop: true, child: child),
            ),
          ],
        );
      },
    );
  }
}

class _GlitchBar extends ConsumerStatefulWidget {
  const _GlitchBar({required this.device});
  final MidiDeviceInfo device;

  @override
  ConsumerState<_GlitchBar> createState() => _GlitchBarState();
}

class _GlitchBarState extends ConsumerState<_GlitchBar> {
  String? _said;
  var _busy = false;
  (int, int)? _attempt;

  /// Resets the keyboard over USB, as a replug would, and shows what happened.
  Future<void> _reset() async {
    setState(() {
      _busy = true;
      _said = null;
    });
    final said = await ref.read(usbResetProvider)(widget.device, (n, of) {
      if (mounted) setState(() => _attempt = (n, of));
    });
    debugPrint('USB reset of ${widget.device.key}: $said');
    if (mounted) {
      setState(() {
        _busy = false;
        _attempt = null;
        _said = said;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final on = scheme.onErrorContainer;
    return Material(
      color: scheme.errorContainer,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          child: Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: on),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${widget.device.name} glitched and its held keys were released. '
                      'Press C2, or unplug it and plug it back without touching the keys.',
                      style: TextStyle(color: on, fontWeight: FontWeight.w600),
                    ),
                    Text(rockjamGlitchInfo, style: TextStyle(color: on)),
                    if (_busy)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(
                          children: [
                            SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2, color: on)),
                            const SizedBox(width: 8),
                            Text(switch (_attempt) {
                              (final n, final of) => 'Resetting, try $n of $of',
                              null => 'Resetting',
                            }, style: TextStyle(color: on, fontStyle: FontStyle.italic)),
                          ],
                        ),
                      )
                    else if (_said case final said?)
                      Text(
                        said,
                        style: TextStyle(color: on, fontStyle: FontStyle.italic),
                      ),
                  ],
                ),
              ),
              if (Platform.isAndroid || Platform.isLinux) ...[
                const SizedBox(width: 12),
                FilledButton(
                  key: const Key('resetKeyboard'),
                  onPressed: _busy ? null : _reset,
                  child: Text(_busy ? 'Resetting' : 'Reset keyboard'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
