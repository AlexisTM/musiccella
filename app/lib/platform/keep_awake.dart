import 'package:flutter/widgets.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Keeps the screen on while [child] is shown: the device must not dim,
/// lock or sleep while someone tunes or plays. Nested ones share one lock,
/// released when the last goes away.
class KeepAwake extends StatefulWidget {
  const KeepAwake({super.key, required this.child});

  final Widget child;

  /// Replaced in tests, where no platform plugin answers.
  static Future<void> Function(bool on) toggle = (on) => WakelockPlus.toggle(enable: on);

  static int _holders = 0;
  static int get holders => _holders;

  @override
  State<KeepAwake> createState() => _KeepAwakeState();
}

class _KeepAwakeState extends State<KeepAwake> {
  @override
  void initState() {
    super.initState();
    if (KeepAwake._holders++ == 0) _set(true);
  }

  @override
  void dispose() {
    if (--KeepAwake._holders == 0) _set(false);
    super.dispose();
  }

  // No lock on a platform without the plugin is no reason to fail the screen.
  void _set(bool on) {
    try {
      KeepAwake.toggle(on).catchError((Object _) {});
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
