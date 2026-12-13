import 'package:audio_io/audio_io.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'guitar.dart';
import 'providers.dart';

/// The built-in piano SoundFont, as a sound choice.
const bundledFont = 'font:bundled-piano';

const soundInstruments = ['piano', 'guitar', 'recorder'];

/// Built-in voices of [instrument], in the order the settings list them.
List<SynthVoice> voicesFor(String instrument) => [
  for (final v in SynthVoice.values)
    if (v.instrument == instrument) v,
];

String defaultSound(String instrument) {
  final voices = voicesFor(instrument);
  return instrument == 'piano' || voices.isEmpty ? bundledFont : voices.first.name;
}

/// Font id of a `font:` choice, else null.
String? fontOf(String sound) => sound.startsWith('font:') ? sound.substring(5) : null;

/// Voice of a voice choice; null for a font or a name this build no longer has.
SynthVoice? voiceOf(String sound) => SynthVoice.values.where((v) => v.name == sound).firstOrNull;

/// One saved sound per instrument: a voice name, or `font:<soundSourceId>`.
class SoundChoiceController extends AsyncNotifier<Map<String, String>> {
  @override
  Future<Map<String, String>> build() async {
    final db = ref.watch(databaseProvider);
    final out = <String, String>{};
    for (final i in soundInstruments) {
      final saved = await db.setting('sound:$i');
      out[i] = saved != null && _fits(i, saved) ? saved : await _fallback(i);
    }
    return out;
  }

  // A voice is only kept for its own instrument; a font suits any of them.
  static bool _fits(String instrument, String sound) =>
      fontOf(sound) != null || voiceOf(sound)?.instrument == instrument;

  Future<String> _fallback(String instrument) async {
    if (instrument == 'guitar') return defaultSound(instrument);
    // Before sounds were per instrument, the one marked selected played the piano and the recorder.
    final db = ref.read(databaseProvider);
    final legacy = await (db.select(db.soundSources)..where((t) => t.selected.equals(true))).getSingleOrNull();
    return legacy == null ? defaultSound(instrument) : 'font:${legacy.id}';
  }

  Future<void> select(String instrument, String sound) async {
    state = AsyncData({...await future, instrument: sound});
    await ref.read(databaseProvider).putSetting('sound:$instrument', sound);
  }
}

final soundChoiceProvider = AsyncNotifierProvider<SoundChoiceController, Map<String, String>>(
  SoundChoiceController.new,
);

/// The chosen instrument and the sound it plays with.
final currentSoundProvider = FutureProvider<({String instrument, String sound})>((ref) async {
  final instrument = await ref.watch(instrumentIdProvider.future) ?? 'piano';
  final sounds = await ref.watch(soundChoiceProvider.future);
  return (instrument: instrument, sound: sounds[instrument] ?? defaultSound(instrument));
});
