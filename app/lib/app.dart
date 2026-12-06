import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'platform/device_info.dart';
import 'screens/home_screen.dart';
import 'state/providers.dart';
import 'theme.dart';

class PianoApp extends ConsumerWidget {
  const PianoApp({super.key});

  // D-pad centre and game pad A act like a tap; Back pops.
  static const _tvShortcuts = <ShortcutActivator, Intent>{
    SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.gameButtonA): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.goBack): DismissIntent(),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final device = ref.watch(deviceInfoProvider);
    return Shortcuts(
      shortcuts: device.tv ? _tvShortcuts : const {},
      child: MaterialApp(
        title: 'Musiccella',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light, tv: device.tv),
        darkTheme: buildTheme(Brightness.dark, tv: device.tv),
        themeMode: device.tv ? ThemeMode.dark : ThemeMode.system,
        home: const HomeScreen(),
        builder: (context, child) {
          final ff = device.formFactor(MediaQuery.sizeOf(context));
          // Focus starts somewhere visible on TV, where nothing is tapped.
          return FocusTraversalGroup(policy: ff == FormFactor.tv ? ReadingOrderTraversalPolicy() : null, child: child!);
        },
      ),
    );
  }
}
