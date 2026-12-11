import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:instrument_kit/instrument_kit.dart';

import '../data/db.dart';
import 'providers.dart';

/// Guitar-only choices: the tuning and whether the highway is drawn in perspective.
class GuitarSettings {
  const GuitarSettings({this.tuning = GuitarTuning.standard, this.highway3d = true});
  final GuitarTuning tuning;
  final bool highway3d;

  GuitarSettings copyWith({GuitarTuning? tuning, bool? highway3d}) =>
      GuitarSettings(tuning: tuning ?? this.tuning, highway3d: highway3d ?? this.highway3d);
}

class GuitarController extends AsyncNotifier<GuitarSettings> {
  @override
  Future<GuitarSettings> build() async {
    final db = ref.watch(databaseProvider);
    return GuitarSettings(
      tuning: GuitarTuning.byId(await db.setting('guitarTuning')),
      highway3d: await db.setting('highway3d') != 'false',
    );
  }

  Future<void> setTuning(GuitarTuning t) async {
    state = AsyncData((await future).copyWith(tuning: t));
    await ref.read(databaseProvider).putSetting('guitarTuning', t.id);
  }

  Future<void> setHighway3d(bool on) async {
    state = AsyncData((await future).copyWith(highway3d: on));
    await ref.read(databaseProvider).putSetting('highway3d', '$on');
  }
}

final guitarProvider = AsyncNotifierProvider<GuitarController, GuitarSettings>(GuitarController.new);

/// The instrument the player picked: 'piano', 'guitar' or 'recorder'; null until the first choice.
class InstrumentIdController extends AsyncNotifier<String?> {
  @override
  Future<String?> build() async {
    final db = ref.watch(databaseProvider);
    final id = await db.setting('instrument');
    if (id != null || !await _hasHistory(db)) return id;
    // Someone who used the app before it asked was playing the piano.
    await db.putSetting('instrument', 'piano');
    return 'piano';
  }

  static Future<bool> _hasHistory(AppDatabase db) async {
    final checks = <Selectable<Object?>>[
      // The library index stamp is written on every first launch, so it says nothing about the user.
      (db.select(db.settings)
        ..where((t) => t.key.equals('libraryIndex').not())
        ..limit(1)),
      (db.select(db.pieces)
        ..where((t) => t.builtIn.equals(false))
        ..limit(1)),
      (db.select(db.sessions)..limit(1)),
      (db.select(db.instrumentProfiles)..limit(1)),
      (db.select(db.deviceLatencies)..limit(1)),
      (db.select(db.sessionConfigs)..limit(1)),
      (db.select(db.soundSources)..limit(1)),
      (db.select(db.skillMasteryRows)..limit(1)),
      (db.select(db.keyLightProfileRows)..limit(1)),
    ];
    for (final q in checks) {
      if ((await q.get()).isNotEmpty) return true;
    }
    return false;
  }

  Future<void> set(String id) async {
    state = AsyncData(id);
    await ref.read(databaseProvider).putSetting('instrument', id);
  }
}

final instrumentIdProvider = AsyncNotifierProvider<InstrumentIdController, String?>(InstrumentIdController.new);
