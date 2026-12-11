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
