import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'screens/home_screen.dart';
import 'screens/instrument_choice_screen.dart';
import 'state/guitar.dart';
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
        home: const _Start(),
      ),
    );
  }
}

/// The instrument choice on first launch, home after that.
class _Start extends ConsumerWidget {
  const _Start();

  @override
  Widget build(BuildContext context, WidgetRef ref) => switch (ref.watch(instrumentIdProvider)) {
    AsyncData(value: null) => const InstrumentChoiceScreen(),
    AsyncData() || AsyncError() => const HomeScreen(),
    _ => const Scaffold(),
  };
}
