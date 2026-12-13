import 'dart:io';

import 'package:audio_io/audio_io.dart' show AudioEngine, AudioTestBackend, SynthVoice;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonivella/data/db.dart';
import 'package:sonivella/state/providers.dart';
import 'package:sonivella/state/services.dart';
import 'package:sonivella/state/sounds.dart';

class _Spy extends AudioService {
  _Spy(super.ref);
  final heard = <String?>[];

  @override
  Future<void> preview(String instrument) async => heard.add(sound);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<(ProviderContainer, _Spy)> open() async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final storage = Directory.systemTemp.createTempSync('sound_choose');
    addTearDown(() => storage.deleteSync(recursive: true));
    await db.putSetting('instrument', 'piano');
    late _Spy spy;
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        storageDirProvider.overrideWithValue(storage),
        audioEngineStarterProvider.overrideWithValue(() => AudioEngine.start(testBackend: const AudioTestBackend())),
        audioServiceProvider.overrideWith((ref) => spy = _Spy(ref)),
      ],
    );
    addTearDown(container.dispose);
    container.read(audioServiceProvider);
    await container.read(currentSoundProvider.future);
    await spy.ensure();
    await spy.settled;
    return (container, spy);
  }

  test('the preview plays the sound just chosen', () async {
    final (container, spy) = await open();
    await spy.choose('piano', SynthVoice.pianoFelt.name);
    expect(spy.heard, [SynthVoice.pianoFelt.name]);
    expect((await container.read(soundChoiceProvider.future))['piano'], SynthVoice.pianoFelt.name);
  });

  test('quick picks end on the last one, and no preview hears a sound picked before it', () async {
    final (container, spy) = await open();
    final picks = [SynthVoice.pianoElectric.name, SynthVoice.pianoFelt.name, SynthVoice.pianoBright.name];
    await Future.wait([for (final p in picks) spy.choose('piano', p)]);
    await spy.settled;
    expect(spy.sound, SynthVoice.pianoBright.name);
    expect(spy.heard.last, SynthVoice.pianoBright.name);
    for (final (i, h) in spy.heard.indexed) {
      expect(picks.indexOf(h!), greaterThanOrEqualTo(i), reason: 'preview $i heard an older pick: ${spy.heard}');
    }
    expect((await container.read(soundChoiceProvider.future))['piano'], SynthVoice.pianoBright.name);
  });
}
