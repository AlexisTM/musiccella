import 'package:audio_io/audio_io.dart' show SynthVoice;
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musiccella/data/db.dart';
import 'package:musiccella/state/guitar.dart';
import 'package:musiccella/state/providers.dart';
import 'package:musiccella/state/sounds.dart';

void main() {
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

  test('the SoundFont a piano user had selected stays their piano sound', () async {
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
    expect(sounds['guitar'], SynthVoice.guitarSteel.name);
  });
}
