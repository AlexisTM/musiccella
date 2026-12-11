import 'package:audio_io/audio_io.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musiccella/data/db.dart';
import 'package:musiccella/state/mic_response.dart';
import 'package:musiccella/state/providers.dart';

ProviderContainer _container(AppDatabase db) {
  final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('the mic answers fast until the player picks otherwise, and the choice is kept', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final c = _container(db);
    expect(await c.read(micResponseProvider.future), MicResponse.fast);
    await c.read(micResponseProvider.notifier).set(MicResponse.slow);
    expect(await c.read(micResponseProvider.future), MicResponse.slow);
    expect(await _container(db).read(micResponseProvider.future), MicResponse.slow);
  });
}
