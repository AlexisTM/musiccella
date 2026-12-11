import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:practice_engine/practice_engine.dart';

import 'db.dart';

class PresetRepository {
  PresetRepository(this.db);
  final AppDatabase db;

  Future<SessionConfig?> lastUsed(String pieceId) async {
    final row =
        await (db.select(db.sessionConfigs)
              ..where((t) => t.pieceId.equals(pieceId) & t.name.isNull())
              ..limit(1))
            .getSingleOrNull();
    return row == null ? null : SessionConfig.fromJson(jsonDecode(row.configJson) as Map<String, Object?>);
  }

  Future<void> saveLastUsed(String pieceId, SessionConfig c) => db.transaction(() async {
    await (db.delete(db.sessionConfigs)..where((t) => t.pieceId.equals(pieceId) & t.name.isNull())).go();
    await db
        .into(db.sessionConfigs)
        .insert(
          SessionConfigsCompanion.insert(
            pieceId: Value(pieceId),
            configJson: jsonEncode(c.toJson()),
            updatedAt: DateTime.now(),
          ),
        );
  });

  Stream<List<(String, SessionConfig)>> watchPresets() =>
      (db.select(db.sessionConfigs)..where((t) => t.name.isNotNull())).watch().map(
        (rows) => [
          for (final r in rows) (r.name!, SessionConfig.fromJson(jsonDecode(r.configJson) as Map<String, Object?>)),
        ],
      );

  Future<void> savePreset(String name, SessionConfig c) => db.transaction(() async {
    await (db.delete(db.sessionConfigs)..where((t) => t.name.equals(name))).go();
    await db
        .into(db.sessionConfigs)
        .insert(
          SessionConfigsCompanion.insert(
            name: Value(name),
            configJson: jsonEncode(c.toJson()),
            updatedAt: DateTime.now(),
          ),
        );
  });

  Future<void> deletePreset(String name) => (db.delete(db.sessionConfigs)..where((t) => t.name.equals(name))).go();
}

/// Calibrated instrument per device, so one tablet remembers two keyboards.
class InstrumentRepository {
  InstrumentRepository(this.db);
  final AppDatabase db;

  Future<InstrumentProfile?> forDevice(String deviceKey) async {
    final row = await (db.select(db.instrumentProfiles)..where((t) => t.deviceKey.equals(deviceKey))).getSingleOrNull();
    return row == null ? null : InstrumentProfile.fromJson(jsonDecode(row.json) as Map<String, Object?>);
  }

  Future<void> save(String deviceKey, InstrumentProfile p) => db
      .into(db.instrumentProfiles)
      .insertOnConflictUpdate(
        InstrumentProfilesCompanion.insert(
          deviceKey: deviceKey,
          json: jsonEncode(p.toJson()),
          updatedAt: DateTime.now(),
        ),
      );
}

enum LatencyDirection { output, input, midiIn, midiOut, correction }

class LatencyRepository {
  LatencyRepository(this.db);
  final AppDatabase db;

  Future<Duration?> get(String deviceKey, LatencyDirection d) async {
    final row = await (db.select(
      db.deviceLatencies,
    )..where((t) => t.deviceKey.equals(deviceKey) & t.direction.equals(d.name))).getSingleOrNull();
    return row == null ? null : Duration(microseconds: row.micros);
  }

  Future<void> put(String deviceKey, LatencyDirection d, Duration value) => db
      .into(db.deviceLatencies)
      .insertOnConflictUpdate(
        DeviceLatenciesCompanion.insert(deviceKey: deviceKey, direction: d.name, micros: value.inMicroseconds),
      );
}

class StepBest {
  const StepBest(this.lessonId, this.stepIndex, this.stars);
  final String lessonId;
  final int stepIndex;
  final int stars;
}

class ProgressRepository {
  ProgressRepository(this.db);
  final AppDatabase db;

  Future<int> record({
    String? pieceId,
    String? lessonId,
    int? stepIndex,
    required Mode mode,
    required double tempoScale,
    required DateTime startedAt,
    required Duration duration,
    required SessionResult result,
    required List<String> skills,
  }) async {
    return db.transaction(() async {
      final id = await db
          .into(db.sessions)
          .insert(
            SessionsCompanion.insert(
              pieceId: Value(pieceId),
              lessonId: Value(lessonId),
              stepIndex: Value(stepIndex),
              mode: mode.name,
              tempoScale: tempoScale,
              startedAt: startedAt,
              durationMs: duration.inMilliseconds,
              accuracy: result.accuracy,
              stars: result.stars,
              extras: result.extras,
            ),
          );
      await db.batch((b) {
        for (final n in result.recording) {
          b.insert(
            db.sessionNotes,
            SessionNotesCompanion.insert(
              sessionId: id,
              noteId: n.note,
              originalPitch: n.originalPitch,
              presentedPitch: n.presentedPitch,
              playedPitch: Value(n.playedPitch),
              pitchVerdict: n.verdict.pitch.name,
              onsetVerdict: n.verdict.onset.name,
              holdVerdict: n.verdict.hold.name,
              offsetMicros: Value(n.verdict.offset?.inMicroseconds),
            ),
          );
        }
      });
      final now = DateTime.now();
      for (final skill in skills) {
        final old = await (db.select(db.skillMasteryRows)..where((t) => t.skill.equals(skill))).getSingleOrNull();
        final updated = Mastery.update(
          old == null ? null : SkillMastery(old.score, old.updatedAt),
          result.accuracy,
          now,
        );
        await db
            .into(db.skillMasteryRows)
            .insertOnConflictUpdate(
              SkillMasteryRowsCompanion.insert(skill: skill, score: updated.score, updatedAt: updated.updated),
            );
      }
      return id;
    });
  }

  Future<Map<String, SkillMastery>> mastery() async => {
    for (final r in await db.select(db.skillMasteryRows).get()) r.skill: SkillMastery(r.score, r.updatedAt),
  };

  Stream<Map<String, int>> watchLessonStars() {
    final q = db.customSelect(
      'SELECT lesson_id, step_index, MAX(stars) AS best FROM sessions '
      'WHERE lesson_id IS NOT NULL AND step_index IS NOT NULL GROUP BY lesson_id, step_index',
      readsFrom: {db.sessions},
    );
    return q.watch().map(
      (rows) => {
        for (final r in rows) '${r.read<String>('lesson_id')}#${r.read<int>('step_index')}': r.read<int>('best'),
      },
    );
  }

  Stream<List<Session>> watchRecent({int limit = 30}) =>
      (db.select(db.sessions)
            ..orderBy([(t) => OrderingTerm(expression: t.startedAt, mode: OrderingMode.desc)])
            ..limit(limit))
          .watch();

  Future<List<String>> songsPlayed() async {
    final rows = await db
        .customSelect('SELECT DISTINCT s.piece_id FROM sessions s JOIN pieces p ON p.id = s.piece_id')
        .get();
    return [for (final r in rows) r.read<String>('piece_id')];
  }
}
