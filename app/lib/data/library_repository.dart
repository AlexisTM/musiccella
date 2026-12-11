import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:practice_engine/practice_engine.dart' show Complexity, Difficulty;
import 'package:score_io/score_io.dart';
import 'package:score_model/score_model.dart';

import '../curriculum/course.dart';
import 'db.dart';

enum PartMode { play, accompany, mute }

class PartMapping {
  const PartMapping({required this.partId, required this.name, required this.mode, this.staffRoles});
  final PartId partId;
  final String name;
  final PartMode mode;
  final List<RoleId>? staffRoles;

  PartMapping copyWith({PartMode? mode, List<RoleId>? staffRoles, bool clearRoles = false}) => PartMapping(
    partId: partId,
    name: name,
    mode: mode ?? this.mode,
    staffRoles: clearRoles ? null : (staffRoles ?? this.staffRoles),
  );
}

const _assetPrefix = 'asset:';

/// Bump when seeding code changes what it writes for an unchanged index.
const _seedVersion = 1;

SourceFormat _formatOf(String file) => switch (file.split('.').last.toLowerCase()) {
  'mid' || 'midi' => SourceFormat.midi,
  'musicxml' || 'xml' || 'mxl' => SourceFormat.musicXml,
  'mscz' || 'mscx' => SourceFormat.museScore,
  _ => SourceFormat.abc,
};

/// 1 easy to 4 very hard.
int levelOf(double complexity) => Complexity.band(complexity).index + 1;

Difficulty difficultyOfLevel(int level) => Difficulty.values[(level - 1).clamp(0, 3)];

/// Imported and built-in pieces: original file kept as-is, a cached
/// serialized [Score] next to it, re-imported when the schema changes.
class LibraryRepository {
  LibraryRepository(this.db, this.storageDir, {AssetBundle? bundle, ImportRegistry? importers})
    : _bundle = bundle ?? rootBundle,
      _importers = importers ?? ImportRegistry();

  final AppDatabase db;
  final Directory storageDir;
  final AssetBundle _bundle;
  final ImportRegistry _importers;
  final _memory = <String, Score>{};

  Stream<List<Piece>> watchPieces() =>
      (db.select(db.pieces)..orderBy([
            (t) => OrderingTerm(expression: t.builtIn, mode: OrderingMode.desc),
            (t) => OrderingTerm(expression: t.title),
          ]))
          .watch();

  /// Writes the bundled index into the database when it changed since the last run,
  /// and drops built-ins it no longer lists.
  Future<void> seedBuiltIns() async {
    final text = await _bundle.loadString(libraryIndexAsset);
    // FNV-1a, since String.hashCode is not promised to be stable across runs.
    var hash = 0xcbf29ce484222325;
    for (final c in text.codeUnits) {
      hash = (hash ^ c) * 0x100000001b3;
    }
    final stamp = '$_seedVersion:${Complexity.bands.join(',')}:${text.length}:${hash.toRadixString(16)}';
    if (await db.setting('libraryIndex') == stamp) return;
    final entries = parseLibraryIndex(text);
    final ids = {for (final e in entries) 'lib:${e.id}'};
    await db.transaction(() async {
      final gone = (db.selectOnly(db.pieces)
        ..addColumns([db.pieces.id])
        ..where(db.pieces.builtIn.equals(true) & db.pieces.id.isNotIn(ids)));
      await (db.delete(db.sessionConfigs)..where((t) => t.pieceId.isInQuery(gone))).go();
      await db.batch((b) {
        b.insertAllOnConflictUpdate(db.pieces, [
          for (final e in entries)
            PiecesCompanion.insert(
              id: 'lib:${e.id}',
              title: e.title,
              composer: Value(e.composer),
              sourceFormat: _formatOf(e.file).name,
              originalPath: '${_assetPrefix}assets/library/${e.file}',
              builtIn: const Value(true),
              level: Value(levelOf(e.complexity)),
              importedAt: DateTime.fromMillisecondsSinceEpoch(0),
              style: Value(e.style),
              bpm: Value(e.bpm),
              complexity: Value(e.complexity),
            ),
        ]);
      });
      await (db.delete(db.pieces)..where((t) => t.builtIn.equals(true) & t.id.isNotIn(ids))).go();
      await db.putSetting('libraryIndex', stamp);
    });
  }

  /// Fills in tempo and complexity for pieces imported before they were measured.
  Future<void> measureImports() async {
    final rows = await (db.select(db.pieces)..where((t) => t.builtIn.equals(false) & t.complexity.isNull())).get();
    for (final r in rows) {
      try {
        await _saveStats(r.id, await load(r.id));
      } on Object {
        // An unreadable file keeps its blank stats; opening it reports the error.
      }
    }
  }

  Future<void> _saveStats(String pieceId, Score score) {
    final c = Complexity.of(score).score;
    return (db.update(db.pieces)..where((t) => t.id.equals(pieceId))).write(
      PiecesCompanion(bpm: Value(score.tempoMap.changes.first.bpm), complexity: Value(c), level: Value(levelOf(c))),
    );
  }

  /// Imports [bytes] named [name]; throws [ImportException] on unreadable files.
  Future<String> import(Uint8List bytes, String name) async {
    final score = _importers.read(bytes, name);
    final complexity = Complexity.of(score).score;
    final id = 'imp:${DateTime.now().microsecondsSinceEpoch}';
    final dir = Directory(p.join(storageDir.path, 'pieces', id.replaceAll(':', '_')))..createSync(recursive: true);
    try {
      final original = File(p.join(dir.path, p.basename(name)));
      await original.writeAsBytes(bytes);
      final cache = File(p.join(dir.path, 'score.json'));
      await cache.writeAsString(ScoreCodec.encodeString(score));
      final title = score.meta.title.isNotEmpty ? score.meta.title : p.basenameWithoutExtension(name);
      await db.transaction(() async {
        await db
            .into(db.pieces)
            .insert(
              PiecesCompanion.insert(
                id: id,
                title: title,
                composer: Value(score.meta.composer),
                sourceFormat: score.meta.source.name,
                originalPath: original.path,
                cachePath: Value(cache.path),
                cacheSchema: const Value(Score.schemaVersion),
                importedAt: DateTime.now(),
                bpm: Value(score.tempoMap.changes.first.bpm),
                complexity: Value(complexity),
                level: Value(levelOf(complexity)),
              ),
            );
        await _writeDefaultMapping(id, score);
      });
    } on Object {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      rethrow;
    }
    _memory[id] = score;
    return id;
  }

  Future<void> _writeDefaultMapping(String pieceId, Score score) async {
    final first = score.parts.indexWhere((pt) => pt.notes.isNotEmpty);
    for (var i = 0; i < score.parts.length; i++) {
      final part = score.parts[i];
      await db
          .into(db.pieceParts)
          .insertOnConflictUpdate(
            PiecePartsCompanion.insert(
              pieceId: pieceId,
              partId: part.id,
              name: part.name.isEmpty ? 'Part ${i + 1}' : part.name,
              mode: (i == first ? PartMode.play : (part.notes.isEmpty ? PartMode.mute : PartMode.accompany)).name,
            ),
          );
    }
  }

  Future<Score> load(String pieceId) async {
    final hit = _memory[pieceId];
    if (hit != null) return hit;
    final row = await (db.select(db.pieces)..where((t) => t.id.equals(pieceId))).getSingle();
    Score? score;
    // Built-ins are read from the bundle every run, so an app update always brings their new version.
    if (!row.builtIn && row.cachePath != null && row.cacheSchema == Score.schemaVersion) {
      final f = File(row.cachePath!);
      if (f.existsSync()) {
        try {
          score = ScoreCodec.decodeString(await f.readAsString());
        } on SchemaMismatch {
          score = null;
        } on FormatException {
          score = null;
        }
      }
    }
    if (score == null) {
      final bytes = row.originalPath.startsWith(_assetPrefix)
          ? (await _bundle.load(row.originalPath.substring(_assetPrefix.length))).buffer.asUint8List()
          : await File(row.originalPath).readAsBytes();
      score = _importers.read(bytes, p.basename(row.originalPath));
      final existing = await (db.select(db.pieceParts)..where((t) => t.pieceId.equals(pieceId))).get();
      final partIds = {for (final pt in score.parts) pt.id};
      if (existing.length != partIds.length || !existing.every((r) => partIds.contains(r.partId))) {
        final s = score;
        await db.transaction(() async {
          await (db.delete(db.pieceParts)..where((t) => t.pieceId.equals(pieceId))).go();
          await _writeDefaultMapping(pieceId, s);
        });
      }
      _memory[pieceId] = score;
      if (row.builtIn) return score;
      final dir = Directory(p.join(storageDir.path, 'pieces', pieceId.replaceAll(':', '_')))
        ..createSync(recursive: true);
      final cache = File(p.join(dir.path, 'score.json'));
      await cache.writeAsString(ScoreCodec.encodeString(score));
      await (db.update(db.pieces)..where((t) => t.id.equals(pieceId))).write(
        PiecesCompanion(cachePath: Value(cache.path), cacheSchema: const Value(Score.schemaVersion)),
      );
    }
    _memory[pieceId] = score;
    return score;
  }

  Future<List<PartMapping>> mapping(String pieceId) async {
    final query = db.select(db.pieceParts)..where((t) => t.pieceId.equals(pieceId));
    var rows = await query.get();
    if (rows.isEmpty) {
      // load() may answer from memory without writing a mapping, and a score with no parts writes none.
      await _writeDefaultMapping(pieceId, await load(pieceId));
      rows = await query.get();
    }
    return [
      for (final r in rows)
        PartMapping(
          partId: r.partId,
          name: r.name,
          mode: PartMode.values.byName(r.mode),
          staffRoles: r.staffRoles == null ? null : [for (final e in jsonDecode(r.staffRoles!) as List) e as String],
        ),
    ];
  }

  Future<void> saveMapping(String pieceId, List<PartMapping> parts) => db.batch((b) {
    for (final m in parts) {
      b.insert(
        db.pieceParts,
        PiecePartsCompanion.insert(
          pieceId: pieceId,
          partId: m.partId,
          name: m.name,
          mode: m.mode.name,
          staffRoles: Value(m.staffRoles == null ? null : jsonEncode(m.staffRoles)),
        ),
        mode: InsertMode.insertOrReplace,
      );
    }
  });

  Future<void> delete(String pieceId) async {
    final row = await (db.select(db.pieces)..where((t) => t.id.equals(pieceId))).getSingleOrNull();
    if (row == null || row.builtIn) return;
    await (db.delete(db.pieces)..where((t) => t.id.equals(pieceId))).go();
    final dir = Directory(p.join(storageDir.path, 'pieces', pieceId.replaceAll(':', '_')));
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    _memory.remove(pieceId);
  }
}
