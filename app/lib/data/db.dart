import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'db.g.dart';

class Pieces extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get composer => text().withDefault(const Constant(''))();
  TextColumn get sourceFormat => text()();

  /// Original file as imported, or an asset path for built-in pieces.
  TextColumn get originalPath => text()();
  TextColumn get cachePath => text().nullable()();
  IntColumn get cacheSchema => integer().withDefault(const Constant(0))();
  BoolColumn get builtIn => boolean().withDefault(const Constant(false))();

  /// Difficulty band, 1 easy to 4 very hard, from [complexity].
  IntColumn get level => integer().nullable()();
  DateTimeColumn get importedAt => dateTime()();

  /// nursery, pop, classical, folk or holiday for built-ins; null for imports.
  TextColumn get style => text().nullable()();

  /// Written tempo in quarter notes per minute.
  RealColumn get bpm => real().nullable()();

  /// 1 to 10, see Complexity in practice_engine.
  RealColumn get complexity => real().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class PieceParts extends Table {
  TextColumn get pieceId => text().references(Pieces, #id, onDelete: KeyAction.cascade)();
  TextColumn get partId => text()();
  TextColumn get name => text()();

  /// play, accompany or mute.
  TextColumn get mode => text()();

  /// JSON list of role ids, one per staff; null keeps automatic assignment.
  TextColumn get staffRoles => text().nullable()();

  @override
  Set<Column> get primaryKey => {pieceId, partId};
}

@DataClassName('SessionConfigRow')
class SessionConfigs extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Preset name, null for a piece's last-used config.
  TextColumn get name => text().nullable()();
  TextColumn get pieceId => text().nullable()();
  TextColumn get configJson => text()();
  DateTimeColumn get updatedAt => dateTime()();
}

@DataClassName('InstrumentProfileRow')
class InstrumentProfiles extends Table {
  /// Device key: MIDI device name, `mic`, or `none`.
  TextColumn get deviceKey => text()();
  TextColumn get json => text()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {deviceKey};
}

class DeviceLatencies extends Table {
  TextColumn get deviceKey => text()();

  /// output, input, midiIn, midiOut or correction.
  TextColumn get direction => text()();
  IntColumn get micros => integer()();

  @override
  Set<Column> get primaryKey => {deviceKey, direction};
}

class Sessions extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get pieceId => text().nullable()();
  TextColumn get lessonId => text().nullable()();
  IntColumn get stepIndex => integer().nullable()();
  TextColumn get mode => text()();
  RealColumn get tempoScale => real()();
  DateTimeColumn get startedAt => dateTime()();
  IntColumn get durationMs => integer()();
  RealColumn get accuracy => real()();
  IntColumn get stars => integer()();
  IntColumn get extras => integer()();
}

class SessionNotes extends Table {
  IntColumn get sessionId => integer().references(Sessions, #id, onDelete: KeyAction.cascade)();
  IntColumn get noteId => integer()();
  IntColumn get originalPitch => integer()();
  IntColumn get presentedPitch => integer()();
  IntColumn get playedPitch => integer().nullable()();
  TextColumn get pitchVerdict => text()();
  TextColumn get onsetVerdict => text()();
  TextColumn get holdVerdict => text()();
  IntColumn get offsetMicros => integer().nullable()();
}

class SkillMasteryRows extends Table {
  @override
  String get tableName => 'skill_mastery';

  TextColumn get skill => text()();
  RealColumn get score => real()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {skill};
}

@DataClassName('SoundSourceRow')
class SoundSources extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get kind => text()();
  TextColumn get path => text()();
  BoolColumn get selected => boolean().withDefault(const Constant(false))();
  DateTimeColumn get importedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class KeyLightProfileRows extends Table {
  @override
  String get tableName => 'key_light_profiles';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get json => text()();
}

class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

@DriftDatabase(
  tables: [
    Pieces,
    PieceParts,
    SessionConfigs,
    InstrumentProfiles,
    DeviceLatencies,
    Sessions,
    SessionNotes,
    SkillMasteryRows,
    SoundSources,
    KeyLightProfileRows,
    Settings,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? driftDatabase(name: 'piano'));

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(pieces, pieces.style);
        await m.addColumn(pieces, pieces.bpm);
        await m.addColumn(pieces, pieces.complexity);
      }
    },
    beforeOpen: (details) async => customStatement('PRAGMA foreign_keys = ON'),
  );

  Future<String?> setting(String key) async =>
      (await (select(settings)..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

  Future<void> deleteSetting(String key) => (delete(settings)..where((s) => s.key.equals(key))).go();

  Future<void> putSetting(String key, String value) =>
      into(settings).insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));
}
