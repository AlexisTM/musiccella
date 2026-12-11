import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:musiccella/data/db.dart';
import 'package:musiccella/state/providers.dart';
import 'package:musiccella/state/services.dart';
import 'package:musiccella/state/tuning.dart';

ProviderContainer _container(AppDatabase db, InstrumentProfile profile) {
  final c = ProviderContainer(
    overrides: [databaseProvider.overrideWithValue(db), activeInstrumentProvider.overrideWith((ref) => profile)],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('a measured note stretches the targets, and is remembered for the next session', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final first = _container(db, Profiles.piano());
    final before = await first.read(instrumentTuningProvider.future);
    expect(before.notesLearned, 0);
    expect(before.targetHz(69), closeTo(440, 1e-6));
    await first.read(instrumentTuningProvider.notifier).record(96, 0.02, 5e-4);
    final after = await first.read(instrumentTuningProvider.future);
    expect(after.notesLearned, 1);
    expect(after.targetHz(108), greaterThan(before.targetHz(108)));

    final next = await _container(db, Profiles.piano()).read(instrumentTuningProvider.future);
    expect(next.notesLearned, 1);
    expect(next.model.measured[96]!.b, closeTo(0.02, 1e-9));
  });

  test('an instrument without stiff strings stays in equal temperament and learns nothing', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final c = _container(db, Profiles.recorder());
    await c.read(instrumentTuningProvider.notifier).record(84, 0.001, 1e-5);
    final t = await c.read(instrumentTuningProvider.future);
    expect(t.notesLearned, 0);
    expect(t.curve, isNull);
    expect(t.targetHz(81), closeTo(880, 1e-6));
    expect(t.expectedB(81), 0);
  });

  test('starting over forgets what was learned', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final c = _container(db, Profiles.piano());
    await c.read(instrumentTuningProvider.notifier).record(60, 4e-4, 1e-5);
    await c.read(instrumentTuningProvider.notifier).forget();
    expect((await c.read(instrumentTuningProvider.future)).notesLearned, 0);
    expect((await _container(db, Profiles.piano()).read(instrumentTuningProvider.future)).notesLearned, 0);
  });

  test('two strikes recorded at once both count', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final c = _container(db, Profiles.piano());
    final n = c.read(instrumentTuningProvider.notifier);
    await Future.wait([n.record(60, 4e-4, 1e-5), n.record(72, 6e-4, 1e-5)]);
    expect((await c.read(instrumentTuningProvider.future)).notesLearned, 2);
  });

  test('a corrupt saved value starts the tuner fresh', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.putSetting('inharmonicity:${Profiles.piano().id}', '{not json');
    final t = await _container(db, Profiles.piano()).read(instrumentTuningProvider.future);
    expect(t.notesLearned, 0);
  });
}
