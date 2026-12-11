import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';
import 'services.dart';

class MetronomeSettings {
  const MetronomeSettings({this.on = true, this.volume = 0.7});
  final bool on;

  /// 0 to 1; 1 is the engine's full click.
  final double volume;

  double get level => on ? volume : 0;
}

/// The metronome for every piece and lesson: on or off, and how loud.
class MetronomeController extends AsyncNotifier<MetronomeSettings> {
  @override
  Future<MetronomeSettings> build() async {
    final db = ref.watch(databaseProvider);
    return MetronomeSettings(
      on: await db.setting('metronomeOn') != 'false',
      volume: double.tryParse(await db.setting('metronomeVolume') ?? '') ?? 0.7,
    );
  }

  Future<void> setOn(bool on) async {
    final now = await future;
    await _save(MetronomeSettings(on: on, volume: now.volume));
  }

  Future<void> setVolume(double volume) async {
    final now = await future;
    await _save(MetronomeSettings(on: now.on, volume: volume.clamp(0, 1)));
  }

  Future<void> _save(MetronomeSettings s) async {
    state = AsyncData(s);
    ref.read(audioServiceProvider).engine?.synth.setClickVolume(s.level);
    final db = ref.read(databaseProvider);
    await db.putSetting('metronomeOn', '${s.on}');
    await db.putSetting('metronomeVolume', '${s.volume}');
  }
}

final metronomeProvider = AsyncNotifierProvider<MetronomeController, MetronomeSettings>(MetronomeController.new);
