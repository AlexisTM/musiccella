import 'dart:io';
import 'dart:math' as math;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:score_model/score_model.dart';
import 'package:midi_io/midi_io.dart';
import 'package:midi_io/testing.dart';
import 'package:musiccella/data/db.dart';
import 'package:musiccella/screens/instrument_choice_screen.dart';
import 'package:musiccella/session/session_controller.dart';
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

  test('only a fresh install is asked for the instrument; earlier users keep the piano', () async {
    Future<String?> pick(Future<void> Function(AppDatabase db) seed) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await seed(db);
      final container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
      addTearDown(container.dispose);
      final id = await container.read(instrumentIdProvider.future);
      expect(await db.setting('instrument'), id);
      return id;
    }

    expect(await pick((db) => db.putSetting('libraryIndex', 'stamp')), isNull, reason: 'seeding alone is not history');
    expect(await pick((db) => db.putSetting('metronomeOn', 'false')), 'piano');
    expect(
      await pick(
        (db) => db
            .into(db.instrumentProfiles)
            .insert(
              InstrumentProfilesCompanion.insert(deviceKey: 'Stage piano', json: '{}', updatedAt: DateTime(2026)),
            ),
      ),
      'piano',
    );
  });

  test('a long part is placed off the UI isolate, keeping its accompaniment and order', () async {
    final b = ScoreBuilder()..addPart('P');
    for (var i = 0; i < 1800; i++) {
      b.note(52 + i % 12, 1);
    }
    final score = b.build();
    final part = score.parts.single;
    final withBacking = score.mapParts(
      (p) => p.copyWith(notes: [for (final n in p.notes) n.copyWith(role: n.id.isEven ? accompanimentRole : 'melody')]),
    );
    final placed = await placeOnNeck(withBacking, part.id, GuitarTuning.standard);
    final notes = placed.parts.single.notes;
    expect(notes, hasLength(part.notes.length));
    expect(notes.where((n) => n.role != accompanimentRole).every((n) => n.fret != null), isTrue);
    expect(notes.where((n) => n.role == accompanimentRole).every((n) => n.fret == null), isTrue);
    for (var i = 1; i < notes.length; i++) {
      final a = notes[i - 1], c = notes[i];
      expect(a.start < c.start || (a.start == c.start && a.pitch <= c.pitch), isTrue);
    }
  });

  test('placing on the neck keeps the staff in step with folded notes', () async {
    final b = ScoreBuilder()..addPart('P', staves: [Clef.bass]);
    b.note(36, 1);
    final score = b.build();
    final placed = await placeOnNeck(score, score.parts.single.id, GuitarTuning.standard);
    final part = placed.parts.single;
    expect(part.notes.single.pitch, 48);
    final heads = [
      for (final m in part.staves.single.measures)
        for (final v in m.voices)
          for (final e in v.elements.whereType<Chord>()) ...e.heads,
    ];
    expect(heads.single.spelling.pitch, 48, reason: 'the staff shows the octave the tab and judge use');
  });

  test('a note the neck cannot take becomes accompaniment instead of vanishing', () async {
    final b = ScoreBuilder()..addPart('P', staves: [Clef.bass]);
    b.chord([28, 31], 2);
    final score = b.build();
    final placed = await placeOnNeck(score, score.parts.single.id, GuitarTuning.standard);
    final notes = placed.parts.single.notes;
    expect(notes, hasLength(2));
    final left = notes.where((n) => n.fret == null).toList();
    expect(left, hasLength(1));
    expect(left.single.role, accompanimentRole);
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

    await container.read(guitarProvider.notifier).setTuning(GuitarTuning.dropD);
    final dropD = await container.read(activeInstrumentProvider.future);
    expect(dropD.range.low, 38, reason: 'the tuner and mic hear the low D');
  });

  test('a range saved for another instrument on the same input is ignored', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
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
    container.listen(activeInstrumentProvider, (_, _) {});
    final repo = container.read(instrumentRepoProvider);
    await repo.save('none', Profiles.piano(const PitchRange(48, 72)));

    await container.read(instrumentIdProvider.notifier).set('recorder');
    expect((await container.read(activeInstrumentProvider.future)).id, 'recorder');

    await container.read(instrumentIdProvider.notifier).set('piano');
    final piano = await container.read(activeInstrumentProvider.future);
    expect(piano.range, const PitchRange(48, 72), reason: 'the piano keeps its own saved range');

    await repo.save('none', Profiles.recorder());
    container.invalidate(activeInstrumentProvider);
    expect((await container.read(activeInstrumentProvider.future)).id, 'piano');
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
