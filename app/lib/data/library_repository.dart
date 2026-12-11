import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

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

// Top-level so the isolate closures capture only their arguments, never the repository.
Future<(Score, double, String?)> _parse(ImportRegistry importers, Uint8List bytes, String name, {bool encode = true}) =>
    Isolate.run(() {
      final score = importers.read(bytes, name);
      return (score, Complexity.of(score).score, encode ? ScoreCodec.encodeString(score) : null);
    });

Future<Score> _decode(String text) => Isolate.run(() => ScoreCodec.decodeString(text));

Future<double> _complexity(Score score) => Isolate.run(() => Complexity.of(score).score);

const _memoryLimit = 4;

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
  final _loading = <String, Future<Score>>{};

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
      final imports = await (db.select(
        db.pieces,
      )..where((t) => t.builtIn.equals(false) & t.complexity.isNotNull())).get();
      await db.batch((b) {
        for (final r in imports) {
          b.update(db.pieces, PiecesCompanion(level: Value(levelOf(r.complexity!))), where: (t) => t.id.equals(r.id));
        }
      });
      await db.putSetting('libraryIndex', stamp);
    });
  }

  /// Rebases import paths left by an older app container, then fills in tempo and
  /// complexity for pieces imported before they were measured.
  Future<void> measureImports() async {
    final imports = await (db.select(db.pieces)..where((t) => t.builtIn.equals(false))).get();
    await db.batch((b) {
      for (final r in imports) {
        final original = _local(r.id, r.originalPath);
        if (original == r.originalPath) continue;
        b.update(
          db.pieces,
          PiecesCompanion(
            originalPath: Value(original),
            cachePath: Value(r.cachePath == null ? null : _local(r.id, r.cachePath!)),
          ),
          where: (t) => t.id.equals(r.id),
        );
      }
    });
    for (final r in imports.where((r) => r.complexity == null)) {
      try {
        await _saveStats(r.id, await _load(r.id, keep: false));
      } on Object {
        // An unreadable file keeps its blank stats; opening it reports the error.
      }
    }
  }

  Future<void> _saveStats(String pieceId, Score score) async {
    final c = await _complexity(score);
    await (db.update(db.pieces)..where((t) => t.id.equals(pieceId))).write(
      PiecesCompanion(bpm: Value(score.tempoMap.changes.first.bpm), complexity: Value(c), level: Value(levelOf(c))),
    );
  }

  /// Imports [bytes] named [name]; throws [ImportException] on unreadable files.
  Future<String> import(Uint8List bytes, String name) async {
    final (score, complexity, encoded) = await _parse(_importers, bytes, name);
    if (score.parts.isEmpty) throw ImportException('No parts to play in $name');
    final id = 'imp:${DateTime.now().microsecondsSinceEpoch}';
    final dir = Directory(p.join(storageDir.path, 'pieces', id.replaceAll(':', '_')))..createSync(recursive: true);
    try {
      // In its own folder so a file called score.json is not overwritten by the cache.
      final original = File(p.join(dir.path, 'original', p.basename(name)));
      await original.create(recursive: true);
      await original.writeAsBytes(bytes);
      final cache = File(p.join(dir.path, 'score.json'));
      await cache.writeAsString(encoded!);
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
    _remember(id, score);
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

  Future<Score> load(String pieceId) => _load(pieceId, keep: true);

  Future<Score> _load(String pieceId, {required bool keep}) async {
    final hit = _memory[pieceId];
    if (hit != null) {
      if (keep) _remember(pieceId, hit);
      return hit;
    }
    final pending = _loading.putIfAbsent(pieceId, () => _read(pieceId));
    try {
      final score = await pending;
      if (keep) _remember(pieceId, score);
      return score;
    } finally {
      if (identical(_loading[pieceId], pending)) unawaited(_loading.remove(pieceId));
    }
  }

  void _remember(String pieceId, Score score) {
    _memory.remove(pieceId);
    _memory[pieceId] = score;
    if (_memory.length > _memoryLimit) _memory.remove(_memory.keys.first);
  }

  /// iOS moves the app container on updates and restores, so stored absolute paths are rebased onto [storageDir].
  String _local(String pieceId, String path) {
    final parts = p.split(path);
    final i = parts.lastIndexOf(pieceId.replaceAll(':', '_'));
    return i < 0 ? path : p.joinAll([storageDir.path, 'pieces', ...parts.skip(i)]);
  }

  Future<Score> _read(String pieceId) async {
    final row = await (db.select(db.pieces)..where((t) => t.id.equals(pieceId))).getSingle();
    Score? score;
    // Built-ins are read from the bundle every run, so an app update always brings their new version.
    if (!row.builtIn && row.cachePath != null && row.cacheSchema == Score.schemaVersion) {
      final f = File(_local(pieceId, row.cachePath!));
      if (f.existsSync()) {
        try {
          score = await _decode(await f.readAsString());
        } on Object {
          // A damaged cache is rebuilt from the original.
          score = null;
        }
      }
    }
    if (score == null) {
      final bytes = row.originalPath.startsWith(_assetPrefix)
          ? (await _bundle.load(row.originalPath.substring(_assetPrefix.length))).buffer.asUint8List()
          : await File(_local(pieceId, row.originalPath)).readAsBytes();
      final String? encoded;
      (score, _, encoded) = await _parse(_importers, bytes, p.basename(row.originalPath), encode: !row.builtIn);
      final existing = await (db.select(db.pieceParts)..where((t) => t.pieceId.equals(pieceId))).get();
      final partIds = {for (final pt in score.parts) pt.id};
      if (existing.length != partIds.length || !existing.every((r) => partIds.contains(r.partId))) {
        final s = score;
        await db.transaction(() async {
          await (db.delete(db.pieceParts)..where((t) => t.pieceId.equals(pieceId))).go();
          await _writeDefaultMapping(pieceId, s);
        });
      }
      if (row.builtIn) return score;
      final dir = Directory(p.join(storageDir.path, 'pieces', pieceId.replaceAll(':', '_')))
        ..createSync(recursive: true);
      final cache = File(p.join(dir.path, 'score.json'));
      await cache.writeAsString(encoded!);
      await (db.update(db.pieces)..where((t) => t.id.equals(pieceId))).write(
        PiecesCompanion(cachePath: Value(cache.path), cacheSchema: const Value(Score.schemaVersion)),
      );
    }
    return score;
  }

  Future<List<PartMapping>> mapping(String pieceId) async {
    final query = db.select(db.pieceParts)..where((t) => t.pieceId.equals(pieceId));
    var rows = await query.get();
    if (rows.isEmpty) {
      // load() may answer from memory without writing a mapping.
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
    // A load already under way finishes first, so it cannot recreate the folder or cache entry afterwards.
    try {
      await _loading[pieceId];
    } on Object {
      // Its error is its caller's to report.
    }
    final dir = Directory(p.join(storageDir.path, 'pieces', pieceId.replaceAll(':', '_')));
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    _memory.remove(pieceId);
  }
}
