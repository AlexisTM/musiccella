import 'dart:io';

import 'package:audio_io/audio_io.dart' show AudioEngine, AudioTestBackend, SynthVoice;
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musiccella/data/db.dart';
import 'package:musiccella/state/guitar.dart';
import 'package:musiccella/state/providers.dart';
import 'package:musiccella/state/services.dart';
import 'package:musiccella/state/sounds.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a sound change made while the engine starts reaches the engine', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final storage = Directory.systemTemp.createTempSync('audio_start');
    addTearDown(() => storage.deleteSync(recursive: true));
    await db.putSetting('instrument', 'piano');
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        storageDirProvider.overrideWithValue(storage),
        audioEngineStarterProvider.overrideWithValue(() => AudioEngine.start(testBackend: const AudioTestBackend())),
      ],
    );
    addTearDown(container.dispose);
    await container.read(currentSoundProvider.future);
    final audio = container.read(audioServiceProvider);
    audio.beforeReady = () async {
      await container.read(instrumentIdProvider.notifier).set('guitar');
      await container.read(currentSoundProvider.future);
    };
    await audio.ensure();
    await audio.settled;
    expect(audio.sound, SynthVoice.guitarSteel.name);
  });

  testWidgets('courses are offered only to the instruments they are written for', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    addTearDown(container.dispose);
    Future<int> count(String id) async {
      await tester.runAsync(() => db.putSetting('instrument', id));
      container.invalidate(instrumentIdProvider);
      return (await tester.runAsync(() => container.read(coursesProvider.future)))!.length;
    }

    expect(await count('piano'), greaterThan(0));
    expect(await count('recorder'), 0, reason: 'the piano courses are not recorder courses');
    expect(await count('guitar'), 0, reason: 'the piano courses are not guitar courses');
  });

  test('each instrument keeps its own sound', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    addTearDown(container.dispose);
    expect(await container.read(soundChoiceProvider.future), {
      'piano': bundledFont,
      'guitar': SynthVoice.guitarSteel.name,
      'recorder': SynthVoice.recorderWood.name,
    });

    await container.read(soundChoiceProvider.notifier).select('guitar', SynthVoice.guitarNylon.name);
    await db.putSetting('instrument', 'guitar');
    container.invalidate(instrumentIdProvider);
    expect((await container.read(currentSoundProvider.future)).sound, SynthVoice.guitarNylon.name);

    await db.putSetting('instrument', 'recorder');
    container.invalidate(instrumentIdProvider);
    expect((await container.read(currentSoundProvider.future)).sound, SynthVoice.recorderWood.name);

    // A guitar voice saved for the recorder is not one of its sounds.
    await db.putSetting('sound:recorder', SynthVoice.guitarSteel.name);
    container.invalidate(soundChoiceProvider);
    expect((await container.read(currentSoundProvider.future)).sound, SynthVoice.recorderWood.name);
  });

  test('the SoundFont a user had selected stays their piano and recorder sound', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db
        .into(db.soundSources)
        .insert(
          SoundSourcesCompanion.insert(
            id: 'grand',
            name: 'Grand',
            kind: 'sf2',
            path: '/nowhere/grand.sf2',
            selected: const Value(true),
            importedAt: DateTime(2026),
          ),
        );
    final container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    addTearDown(container.dispose);
    final sounds = await container.read(soundChoiceProvider.future);
    expect(sounds['piano'], 'font:grand');
    expect(sounds['recorder'], 'font:grand', reason: 'that font played the recorder too');
    expect(sounds['guitar'], SynthVoice.guitarSteel.name);
  });
}
