import 'package:audio_io/audio_io.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';

/// How soon the mic answers a strike: fast answers within 100 ms, slow waits
/// longer and hears more of the notes in chords.
class MicResponseController extends AsyncNotifier<MicResponse> {
  @override
  Future<MicResponse> build() async {
    final raw = await ref.watch(databaseProvider).setting('micResponse');
    return MicResponse.values.asNameMap()[raw] ?? MicResponse.fast;
  }

  Future<void> set(MicResponse response) async {
    state = AsyncData(response);
    await ref.read(databaseProvider).putSetting('micResponse', response.name);
  }
}

final micResponseProvider = AsyncNotifierProvider<MicResponseController, MicResponse>(MicResponseController.new);

/// The player's mic gain in dB, or null for automatic, which follows the room.
class MicInputGainController extends AsyncNotifier<double?> {
  @override
  Future<double?> build() async => double.tryParse(await ref.watch(databaseProvider).setting('micInputGain') ?? '');

  Future<void> set(double? db) async {
    state = AsyncData(db);
    await ref.read(databaseProvider).putSetting('micInputGain', db == null ? 'auto' : db.toStringAsFixed(0));
  }
}

final micInputGainProvider = AsyncNotifierProvider<MicInputGainController, double?>(MicInputGainController.new);
