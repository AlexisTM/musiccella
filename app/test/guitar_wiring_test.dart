import 'dart:io';
import 'dart:math' as math;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:score_model/score_model.dart' show PitchRange;
import 'package:midi_io/midi_io.dart';
import 'package:midi_io/testing.dart';
import 'package:audio_io/audio_io.dart' show SynthVoice;
import 'package:musiccella/data/db.dart';
import 'package:musiccella/screens/instrument_choice_screen.dart';
import 'package:musiccella/screens/tuner_screen.dart';
import 'package:musiccella/state/guitar.dart';
import 'package:musiccella/state/providers.dart';
import 'package:musiccella/state/services.dart';

void main() {
  testWidgets('the first page saves the instrument picked', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final storage = Directory.systemTemp.createTempSync('guitar_wiring');
    addTearDown(() => storage.deleteSync(recursive: true));
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        storageDirProvider.overrideWithValue(storage),
        midiServiceProvider.overrideWith((ref) {
          final clock = ref.watch(monotonicClockProvider);
          return MidiService(
            clock: clock,
            backend: FakeMidiBackend(clock: clock),
          );
        }),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: InstrumentChoiceScreen()),
      ),
    );
    await tester.pump();
    expect(await tester.runAsync(() => container.read(instrumentIdProvider.future)), isNull);
    for (final id in ['piano', 'guitar', 'recorder']) {
      expect(find.byKey(ValueKey('choose-$id')), findsOneWidget);
    }

    await tester.tap(find.byKey(const ValueKey('choose-guitar')));
    await tester.pump();
    expect(await tester.runAsync(() => db.setting('instrument')), 'guitar');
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
    expect(await count('recorder'), greaterThan(0));
    expect(await count('guitar'), 0, reason: 'the piano courses are not guitar courses');
  });

  test('guitar wins over a saved keyboard range', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.putSetting('instrument', 'guitar');
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        midiServiceProvider.overrideWith((ref) {
          final clock = ref.watch(monotonicClockProvider);
          return MidiService(
            clock: clock,
            backend: FakeMidiBackend(clock: clock),
          );
        }),
      ],
    );
    addTearDown(container.dispose);
    await container.read(instrumentRepoProvider).save('none', Profiles.piano(const PitchRange(48, 72)));
    final profile = await container.read(activeInstrumentProvider.future);
    expect(profile.id, 'guitar');
    expect(profile.fretted, isTrue);
  });

  test('only the guitar plays on the plucked-string voice', () {
    expect(voiceFor('guitar'), SynthVoice.guitar);
    for (final id in ['piano', 'recorder', null]) {
      expect(voiceFor(id), SynthVoice.soundFont);
    }
  });

  test('the tuner aims at the nearest open string, even far off', () {
    const t = GuitarTuning.standard;
    double hz(num midi) => 440 * math.pow(2, (midi - 69) / 12).toDouble();
    expect(nearestString(t, hz(40))!.stringNumber, 6);
    expect(nearestString(t, hz(40))!.cents.abs(), lessThan(0.01));
    final flatA = nearestString(t, hz(45 - 1.5))!;
    expect(flatA.stringNumber, 5, reason: 'an A string a tone and a half flat is still the A string');
    expect(flatA.cents, closeTo(-150, 0.01));
    expect(nearestString(t, hz(64.3))!.stringNumber, 1);
    expect(nearestString(null, hz(64)), isNull);
  });
}
