import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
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

  Future<void> seedBuiltIns() async {
    final entries = await loadLibraryIndex(_bundle);
    for (final e in entries) {
      await db
          .into(db.pieces)
          .insertOnConflictUpdate(
            PiecesCompanion.insert(
              id: 'lib:${e.id}',
              title: e.title,
              composer: Value(e.composer),
              sourceFormat: SourceFormat.abc.name,
              originalPath: '${_assetPrefix}assets/library/${e.file}',
              builtIn: const Value(true),
              level: Value(e.level),
              importedAt: DateTime.fromMillisecondsSinceEpoch(0),
            ),
          );
    }
  }

  /// Imports [bytes] named [name]; throws [ImportException] on unreadable files.
  Future<String> import(Uint8List bytes, String name) async {
    final score = _importers.read(bytes, name);
    final id = 'imp:${DateTime.now().microsecondsSinceEpoch}';
    final dir = Directory(p.join(storageDir.path, 'pieces', id.replaceAll(':', '_')))..createSync(recursive: true);
    final original = File(p.join(dir.path, p.basename(name)));
    await original.writeAsBytes(bytes);
    final cache = File(p.join(dir.path, 'score.json'));
    await cache.writeAsString(ScoreCodec.encodeString(score));
    final title = score.meta.title.isNotEmpty ? score.meta.title : p.basenameWithoutExtension(name);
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
          ),
        );
    await _writeDefaultMapping(id, score);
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
    if (row.cachePath != null && row.cacheSchema == Score.schemaVersion) {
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
      final dir = Directory(p.join(storageDir.path, 'pieces', pieceId.replaceAll(':', '_')))
        ..createSync(recursive: true);
      final cache = File(p.join(dir.path, 'score.json'));
      await cache.writeAsString(ScoreCodec.encodeString(score));
      await (db.update(db.pieces)..where((t) => t.id.equals(pieceId))).write(
        PiecesCompanion(cachePath: Value(cache.path), cacheSchema: const Value(Score.schemaVersion)),
      );
      final existing = await (db.select(db.pieceParts)..where((t) => t.pieceId.equals(pieceId))).get();
      if (existing.isEmpty) await _writeDefaultMapping(pieceId, score);
    }
    _memory[pieceId] = score;
    return score;
  }

  Future<List<PartMapping>> mapping(String pieceId) async {
    final rows = await (db.select(db.pieceParts)..where((t) => t.pieceId.equals(pieceId))).get();
    if (rows.isEmpty) {
      await load(pieceId);
      return mapping(pieceId);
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
