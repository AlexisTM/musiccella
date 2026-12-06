// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'db.dart';

// ignore_for_file: type=lint
class $PiecesTable extends Pieces with TableInfo<$PiecesTable, Piece> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PiecesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _composerMeta = const VerificationMeta(
    'composer',
  );
  @override
  late final GeneratedColumn<String> composer = GeneratedColumn<String>(
    'composer',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _sourceFormatMeta = const VerificationMeta(
    'sourceFormat',
  );
  @override
  late final GeneratedColumn<String> sourceFormat = GeneratedColumn<String>(
    'source_format',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originalPathMeta = const VerificationMeta(
    'originalPath',
  );
  @override
  late final GeneratedColumn<String> originalPath = GeneratedColumn<String>(
    'original_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _cachePathMeta = const VerificationMeta(
    'cachePath',
  );
  @override
  late final GeneratedColumn<String> cachePath = GeneratedColumn<String>(
    'cache_path',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _cacheSchemaMeta = const VerificationMeta(
    'cacheSchema',
  );
  @override
  late final GeneratedColumn<int> cacheSchema = GeneratedColumn<int>(
    'cache_schema',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _builtInMeta = const VerificationMeta(
    'builtIn',
  );
  @override
  late final GeneratedColumn<bool> builtIn = GeneratedColumn<bool>(
    'built_in',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("built_in" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _levelMeta = const VerificationMeta('level');
  @override
  late final GeneratedColumn<int> level = GeneratedColumn<int>(
    'level',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _importedAtMeta = const VerificationMeta(
    'importedAt',
  );
  @override
  late final GeneratedColumn<DateTime> importedAt = GeneratedColumn<DateTime>(
    'imported_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    title,
    composer,
    sourceFormat,
    originalPath,
    cachePath,
    cacheSchema,
    builtIn,
    level,
    importedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'pieces';
  @override
  VerificationContext validateIntegrity(
    Insertable<Piece> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('composer')) {
      context.handle(
        _composerMeta,
        composer.isAcceptableOrUnknown(data['composer']!, _composerMeta),
      );
    }
    if (data.containsKey('source_format')) {
      context.handle(
        _sourceFormatMeta,
        sourceFormat.isAcceptableOrUnknown(
          data['source_format']!,
          _sourceFormatMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_sourceFormatMeta);
    }
    if (data.containsKey('original_path')) {
      context.handle(
        _originalPathMeta,
        originalPath.isAcceptableOrUnknown(
          data['original_path']!,
          _originalPathMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originalPathMeta);
    }
    if (data.containsKey('cache_path')) {
      context.handle(
        _cachePathMeta,
        cachePath.isAcceptableOrUnknown(data['cache_path']!, _cachePathMeta),
      );
    }
    if (data.containsKey('cache_schema')) {
      context.handle(
        _cacheSchemaMeta,
        cacheSchema.isAcceptableOrUnknown(
          data['cache_schema']!,
          _cacheSchemaMeta,
        ),
      );
    }
    if (data.containsKey('built_in')) {
      context.handle(
        _builtInMeta,
        builtIn.isAcceptableOrUnknown(data['built_in']!, _builtInMeta),
      );
    }
    if (data.containsKey('level')) {
      context.handle(
        _levelMeta,
        level.isAcceptableOrUnknown(data['level']!, _levelMeta),
      );
    }
    if (data.containsKey('imported_at')) {
      context.handle(
        _importedAtMeta,
        importedAt.isAcceptableOrUnknown(data['imported_at']!, _importedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_importedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Piece map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Piece(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      composer: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}composer'],
      )!,
      sourceFormat: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_format'],
      )!,
      originalPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}original_path'],
      )!,
      cachePath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cache_path'],
      ),
      cacheSchema: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}cache_schema'],
      )!,
      builtIn: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}built_in'],
      )!,
      level: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}level'],
      ),
      importedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}imported_at'],
      )!,
    );
  }

  @override
  $PiecesTable createAlias(String alias) {
    return $PiecesTable(attachedDatabase, alias);
  }
}

class Piece extends DataClass implements Insertable<Piece> {
  final String id;
  final String title;
  final String composer;
  final String sourceFormat;

  /// Original file as imported, or an asset path for built-in pieces.
  final String originalPath;
  final String? cachePath;
  final int cacheSchema;
  final bool builtIn;
  final int? level;
  final DateTime importedAt;
  const Piece({
    required this.id,
    required this.title,
    required this.composer,
    required this.sourceFormat,
    required this.originalPath,
    this.cachePath,
    required this.cacheSchema,
    required this.builtIn,
    this.level,
    required this.importedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['title'] = Variable<String>(title);
    map['composer'] = Variable<String>(composer);
    map['source_format'] = Variable<String>(sourceFormat);
    map['original_path'] = Variable<String>(originalPath);
    if (!nullToAbsent || cachePath != null) {
      map['cache_path'] = Variable<String>(cachePath);
    }
    map['cache_schema'] = Variable<int>(cacheSchema);
    map['built_in'] = Variable<bool>(builtIn);
    if (!nullToAbsent || level != null) {
      map['level'] = Variable<int>(level);
    }
    map['imported_at'] = Variable<DateTime>(importedAt);
    return map;
  }

  PiecesCompanion toCompanion(bool nullToAbsent) {
    return PiecesCompanion(
      id: Value(id),
      title: Value(title),
      composer: Value(composer),
      sourceFormat: Value(sourceFormat),
      originalPath: Value(originalPath),
      cachePath: cachePath == null && nullToAbsent
          ? const Value.absent()
          : Value(cachePath),
      cacheSchema: Value(cacheSchema),
      builtIn: Value(builtIn),
      level: level == null && nullToAbsent
          ? const Value.absent()
          : Value(level),
      importedAt: Value(importedAt),
    );
  }

  factory Piece.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Piece(
      id: serializer.fromJson<String>(json['id']),
      title: serializer.fromJson<String>(json['title']),
      composer: serializer.fromJson<String>(json['composer']),
      sourceFormat: serializer.fromJson<String>(json['sourceFormat']),
      originalPath: serializer.fromJson<String>(json['originalPath']),
      cachePath: serializer.fromJson<String?>(json['cachePath']),
      cacheSchema: serializer.fromJson<int>(json['cacheSchema']),
      builtIn: serializer.fromJson<bool>(json['builtIn']),
      level: serializer.fromJson<int?>(json['level']),
      importedAt: serializer.fromJson<DateTime>(json['importedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'title': serializer.toJson<String>(title),
      'composer': serializer.toJson<String>(composer),
      'sourceFormat': serializer.toJson<String>(sourceFormat),
      'originalPath': serializer.toJson<String>(originalPath),
      'cachePath': serializer.toJson<String?>(cachePath),
      'cacheSchema': serializer.toJson<int>(cacheSchema),
      'builtIn': serializer.toJson<bool>(builtIn),
      'level': serializer.toJson<int?>(level),
      'importedAt': serializer.toJson<DateTime>(importedAt),
    };
  }

  Piece copyWith({
    String? id,
    String? title,
    String? composer,
    String? sourceFormat,
    String? originalPath,
    Value<String?> cachePath = const Value.absent(),
    int? cacheSchema,
    bool? builtIn,
    Value<int?> level = const Value.absent(),
    DateTime? importedAt,
  }) => Piece(
    id: id ?? this.id,
    title: title ?? this.title,
    composer: composer ?? this.composer,
    sourceFormat: sourceFormat ?? this.sourceFormat,
    originalPath: originalPath ?? this.originalPath,
    cachePath: cachePath.present ? cachePath.value : this.cachePath,
    cacheSchema: cacheSchema ?? this.cacheSchema,
    builtIn: builtIn ?? this.builtIn,
    level: level.present ? level.value : this.level,
    importedAt: importedAt ?? this.importedAt,
  );
  Piece copyWithCompanion(PiecesCompanion data) {
    return Piece(
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      composer: data.composer.present ? data.composer.value : this.composer,
      sourceFormat: data.sourceFormat.present
          ? data.sourceFormat.value
          : this.sourceFormat,
      originalPath: data.originalPath.present
          ? data.originalPath.value
          : this.originalPath,
      cachePath: data.cachePath.present ? data.cachePath.value : this.cachePath,
      cacheSchema: data.cacheSchema.present
          ? data.cacheSchema.value
          : this.cacheSchema,
      builtIn: data.builtIn.present ? data.builtIn.value : this.builtIn,
      level: data.level.present ? data.level.value : this.level,
      importedAt: data.importedAt.present
          ? data.importedAt.value
          : this.importedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Piece(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('composer: $composer, ')
          ..write('sourceFormat: $sourceFormat, ')
          ..write('originalPath: $originalPath, ')
          ..write('cachePath: $cachePath, ')
          ..write('cacheSchema: $cacheSchema, ')
          ..write('builtIn: $builtIn, ')
          ..write('level: $level, ')
          ..write('importedAt: $importedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    title,
    composer,
    sourceFormat,
    originalPath,
    cachePath,
    cacheSchema,
    builtIn,
    level,
    importedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Piece &&
          other.id == this.id &&
          other.title == this.title &&
          other.composer == this.composer &&
          other.sourceFormat == this.sourceFormat &&
          other.originalPath == this.originalPath &&
          other.cachePath == this.cachePath &&
          other.cacheSchema == this.cacheSchema &&
          other.builtIn == this.builtIn &&
          other.level == this.level &&
          other.importedAt == this.importedAt);
}

class PiecesCompanion extends UpdateCompanion<Piece> {
  final Value<String> id;
  final Value<String> title;
  final Value<String> composer;
  final Value<String> sourceFormat;
  final Value<String> originalPath;
  final Value<String?> cachePath;
  final Value<int> cacheSchema;
  final Value<bool> builtIn;
  final Value<int?> level;
  final Value<DateTime> importedAt;
  final Value<int> rowid;
  const PiecesCompanion({
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.composer = const Value.absent(),
    this.sourceFormat = const Value.absent(),
    this.originalPath = const Value.absent(),
    this.cachePath = const Value.absent(),
    this.cacheSchema = const Value.absent(),
    this.builtIn = const Value.absent(),
    this.level = const Value.absent(),
    this.importedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PiecesCompanion.insert({
    required String id,
    required String title,
    this.composer = const Value.absent(),
    required String sourceFormat,
    required String originalPath,
    this.cachePath = const Value.absent(),
    this.cacheSchema = const Value.absent(),
    this.builtIn = const Value.absent(),
    this.level = const Value.absent(),
    required DateTime importedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       title = Value(title),
       sourceFormat = Value(sourceFormat),
       originalPath = Value(originalPath),
       importedAt = Value(importedAt);
  static Insertable<Piece> custom({
    Expression<String>? id,
    Expression<String>? title,
    Expression<String>? composer,
    Expression<String>? sourceFormat,
    Expression<String>? originalPath,
    Expression<String>? cachePath,
    Expression<int>? cacheSchema,
    Expression<bool>? builtIn,
    Expression<int>? level,
    Expression<DateTime>? importedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (composer != null) 'composer': composer,
      if (sourceFormat != null) 'source_format': sourceFormat,
      if (originalPath != null) 'original_path': originalPath,
      if (cachePath != null) 'cache_path': cachePath,
      if (cacheSchema != null) 'cache_schema': cacheSchema,
      if (builtIn != null) 'built_in': builtIn,
      if (level != null) 'level': level,
      if (importedAt != null) 'imported_at': importedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PiecesCompanion copyWith({
    Value<String>? id,
    Value<String>? title,
    Value<String>? composer,
    Value<String>? sourceFormat,
    Value<String>? originalPath,
    Value<String?>? cachePath,
    Value<int>? cacheSchema,
    Value<bool>? builtIn,
    Value<int?>? level,
    Value<DateTime>? importedAt,
    Value<int>? rowid,
  }) {
    return PiecesCompanion(
      id: id ?? this.id,
      title: title ?? this.title,
      composer: composer ?? this.composer,
      sourceFormat: sourceFormat ?? this.sourceFormat,
      originalPath: originalPath ?? this.originalPath,
      cachePath: cachePath ?? this.cachePath,
      cacheSchema: cacheSchema ?? this.cacheSchema,
      builtIn: builtIn ?? this.builtIn,
      level: level ?? this.level,
      importedAt: importedAt ?? this.importedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (composer.present) {
      map['composer'] = Variable<String>(composer.value);
    }
    if (sourceFormat.present) {
      map['source_format'] = Variable<String>(sourceFormat.value);
    }
    if (originalPath.present) {
      map['original_path'] = Variable<String>(originalPath.value);
    }
    if (cachePath.present) {
      map['cache_path'] = Variable<String>(cachePath.value);
    }
    if (cacheSchema.present) {
      map['cache_schema'] = Variable<int>(cacheSchema.value);
    }
    if (builtIn.present) {
      map['built_in'] = Variable<bool>(builtIn.value);
    }
    if (level.present) {
      map['level'] = Variable<int>(level.value);
    }
    if (importedAt.present) {
      map['imported_at'] = Variable<DateTime>(importedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PiecesCompanion(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('composer: $composer, ')
          ..write('sourceFormat: $sourceFormat, ')
          ..write('originalPath: $originalPath, ')
          ..write('cachePath: $cachePath, ')
          ..write('cacheSchema: $cacheSchema, ')
          ..write('builtIn: $builtIn, ')
          ..write('level: $level, ')
          ..write('importedAt: $importedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PiecePartsTable extends PieceParts
    with TableInfo<$PiecePartsTable, PiecePart> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PiecePartsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _pieceIdMeta = const VerificationMeta(
    'pieceId',
  );
  @override
  late final GeneratedColumn<String> pieceId = GeneratedColumn<String>(
    'piece_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES pieces (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _partIdMeta = const VerificationMeta('partId');
  @override
  late final GeneratedColumn<String> partId = GeneratedColumn<String>(
    'part_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modeMeta = const VerificationMeta('mode');
  @override
  late final GeneratedColumn<String> mode = GeneratedColumn<String>(
    'mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _staffRolesMeta = const VerificationMeta(
    'staffRoles',
  );
  @override
  late final GeneratedColumn<String> staffRoles = GeneratedColumn<String>(
    'staff_roles',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    pieceId,
    partId,
    name,
    mode,
    staffRoles,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'piece_parts';
  @override
  VerificationContext validateIntegrity(
    Insertable<PiecePart> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('piece_id')) {
      context.handle(
        _pieceIdMeta,
        pieceId.isAcceptableOrUnknown(data['piece_id']!, _pieceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_pieceIdMeta);
    }
    if (data.containsKey('part_id')) {
      context.handle(
        _partIdMeta,
        partId.isAcceptableOrUnknown(data['part_id']!, _partIdMeta),
      );
    } else if (isInserting) {
      context.missing(_partIdMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('mode')) {
      context.handle(
        _modeMeta,
        mode.isAcceptableOrUnknown(data['mode']!, _modeMeta),
      );
    } else if (isInserting) {
      context.missing(_modeMeta);
    }
    if (data.containsKey('staff_roles')) {
      context.handle(
        _staffRolesMeta,
        staffRoles.isAcceptableOrUnknown(data['staff_roles']!, _staffRolesMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {pieceId, partId};
  @override
  PiecePart map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PiecePart(
      pieceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}piece_id'],
      )!,
      partId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}part_id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      mode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mode'],
      )!,
      staffRoles: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}staff_roles'],
      ),
    );
  }

  @override
  $PiecePartsTable createAlias(String alias) {
    return $PiecePartsTable(attachedDatabase, alias);
  }
}

class PiecePart extends DataClass implements Insertable<PiecePart> {
  final String pieceId;
  final String partId;
  final String name;

  /// play, accompany or mute.
  final String mode;

  /// JSON list of role ids, one per staff; null keeps automatic assignment.
  final String? staffRoles;
  const PiecePart({
    required this.pieceId,
    required this.partId,
    required this.name,
    required this.mode,
    this.staffRoles,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['piece_id'] = Variable<String>(pieceId);
    map['part_id'] = Variable<String>(partId);
    map['name'] = Variable<String>(name);
    map['mode'] = Variable<String>(mode);
    if (!nullToAbsent || staffRoles != null) {
      map['staff_roles'] = Variable<String>(staffRoles);
    }
    return map;
  }

  PiecePartsCompanion toCompanion(bool nullToAbsent) {
    return PiecePartsCompanion(
      pieceId: Value(pieceId),
      partId: Value(partId),
      name: Value(name),
      mode: Value(mode),
      staffRoles: staffRoles == null && nullToAbsent
          ? const Value.absent()
          : Value(staffRoles),
    );
  }

  factory PiecePart.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PiecePart(
      pieceId: serializer.fromJson<String>(json['pieceId']),
      partId: serializer.fromJson<String>(json['partId']),
      name: serializer.fromJson<String>(json['name']),
      mode: serializer.fromJson<String>(json['mode']),
      staffRoles: serializer.fromJson<String?>(json['staffRoles']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'pieceId': serializer.toJson<String>(pieceId),
      'partId': serializer.toJson<String>(partId),
      'name': serializer.toJson<String>(name),
      'mode': serializer.toJson<String>(mode),
      'staffRoles': serializer.toJson<String?>(staffRoles),
    };
  }

  PiecePart copyWith({
    String? pieceId,
    String? partId,
    String? name,
    String? mode,
    Value<String?> staffRoles = const Value.absent(),
  }) => PiecePart(
    pieceId: pieceId ?? this.pieceId,
    partId: partId ?? this.partId,
    name: name ?? this.name,
    mode: mode ?? this.mode,
    staffRoles: staffRoles.present ? staffRoles.value : this.staffRoles,
  );
  PiecePart copyWithCompanion(PiecePartsCompanion data) {
    return PiecePart(
      pieceId: data.pieceId.present ? data.pieceId.value : this.pieceId,
      partId: data.partId.present ? data.partId.value : this.partId,
      name: data.name.present ? data.name.value : this.name,
      mode: data.mode.present ? data.mode.value : this.mode,
      staffRoles: data.staffRoles.present
          ? data.staffRoles.value
          : this.staffRoles,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PiecePart(')
          ..write('pieceId: $pieceId, ')
          ..write('partId: $partId, ')
          ..write('name: $name, ')
          ..write('mode: $mode, ')
          ..write('staffRoles: $staffRoles')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(pieceId, partId, name, mode, staffRoles);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PiecePart &&
          other.pieceId == this.pieceId &&
          other.partId == this.partId &&
          other.name == this.name &&
          other.mode == this.mode &&
          other.staffRoles == this.staffRoles);
}

class PiecePartsCompanion extends UpdateCompanion<PiecePart> {
  final Value<String> pieceId;
  final Value<String> partId;
  final Value<String> name;
  final Value<String> mode;
  final Value<String?> staffRoles;
  final Value<int> rowid;
  const PiecePartsCompanion({
    this.pieceId = const Value.absent(),
    this.partId = const Value.absent(),
    this.name = const Value.absent(),
    this.mode = const Value.absent(),
    this.staffRoles = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PiecePartsCompanion.insert({
    required String pieceId,
    required String partId,
    required String name,
    required String mode,
    this.staffRoles = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : pieceId = Value(pieceId),
       partId = Value(partId),
       name = Value(name),
       mode = Value(mode);
  static Insertable<PiecePart> custom({
    Expression<String>? pieceId,
    Expression<String>? partId,
    Expression<String>? name,
    Expression<String>? mode,
    Expression<String>? staffRoles,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (pieceId != null) 'piece_id': pieceId,
      if (partId != null) 'part_id': partId,
      if (name != null) 'name': name,
      if (mode != null) 'mode': mode,
      if (staffRoles != null) 'staff_roles': staffRoles,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PiecePartsCompanion copyWith({
    Value<String>? pieceId,
    Value<String>? partId,
    Value<String>? name,
    Value<String>? mode,
    Value<String?>? staffRoles,
    Value<int>? rowid,
  }) {
    return PiecePartsCompanion(
      pieceId: pieceId ?? this.pieceId,
      partId: partId ?? this.partId,
      name: name ?? this.name,
      mode: mode ?? this.mode,
      staffRoles: staffRoles ?? this.staffRoles,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (pieceId.present) {
      map['piece_id'] = Variable<String>(pieceId.value);
    }
    if (partId.present) {
      map['part_id'] = Variable<String>(partId.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (mode.present) {
      map['mode'] = Variable<String>(mode.value);
    }
    if (staffRoles.present) {
      map['staff_roles'] = Variable<String>(staffRoles.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PiecePartsCompanion(')
          ..write('pieceId: $pieceId, ')
          ..write('partId: $partId, ')
          ..write('name: $name, ')
          ..write('mode: $mode, ')
          ..write('staffRoles: $staffRoles, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SessionConfigsTable extends SessionConfigs
    with TableInfo<$SessionConfigsTable, SessionConfigRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SessionConfigsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _pieceIdMeta = const VerificationMeta(
    'pieceId',
  );
  @override
  late final GeneratedColumn<String> pieceId = GeneratedColumn<String>(
    'piece_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _configJsonMeta = const VerificationMeta(
    'configJson',
  );
  @override
  late final GeneratedColumn<String> configJson = GeneratedColumn<String>(
    'config_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    pieceId,
    configJson,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'session_configs';
  @override
  VerificationContext validateIntegrity(
    Insertable<SessionConfigRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    }
    if (data.containsKey('piece_id')) {
      context.handle(
        _pieceIdMeta,
        pieceId.isAcceptableOrUnknown(data['piece_id']!, _pieceIdMeta),
      );
    }
    if (data.containsKey('config_json')) {
      context.handle(
        _configJsonMeta,
        configJson.isAcceptableOrUnknown(data['config_json']!, _configJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_configJsonMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SessionConfigRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SessionConfigRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      ),
      pieceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}piece_id'],
      ),
      configJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}config_json'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $SessionConfigsTable createAlias(String alias) {
    return $SessionConfigsTable(attachedDatabase, alias);
  }
}

class SessionConfigRow extends DataClass
    implements Insertable<SessionConfigRow> {
  final int id;

  /// Preset name, null for a piece's last-used config.
  final String? name;
  final String? pieceId;
  final String configJson;
  final DateTime updatedAt;
  const SessionConfigRow({
    required this.id,
    this.name,
    this.pieceId,
    required this.configJson,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    if (!nullToAbsent || name != null) {
      map['name'] = Variable<String>(name);
    }
    if (!nullToAbsent || pieceId != null) {
      map['piece_id'] = Variable<String>(pieceId);
    }
    map['config_json'] = Variable<String>(configJson);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  SessionConfigsCompanion toCompanion(bool nullToAbsent) {
    return SessionConfigsCompanion(
      id: Value(id),
      name: name == null && nullToAbsent ? const Value.absent() : Value(name),
      pieceId: pieceId == null && nullToAbsent
          ? const Value.absent()
          : Value(pieceId),
      configJson: Value(configJson),
      updatedAt: Value(updatedAt),
    );
  }

  factory SessionConfigRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SessionConfigRow(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String?>(json['name']),
      pieceId: serializer.fromJson<String?>(json['pieceId']),
      configJson: serializer.fromJson<String>(json['configJson']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String?>(name),
      'pieceId': serializer.toJson<String?>(pieceId),
      'configJson': serializer.toJson<String>(configJson),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  SessionConfigRow copyWith({
    int? id,
    Value<String?> name = const Value.absent(),
    Value<String?> pieceId = const Value.absent(),
    String? configJson,
    DateTime? updatedAt,
  }) => SessionConfigRow(
    id: id ?? this.id,
    name: name.present ? name.value : this.name,
    pieceId: pieceId.present ? pieceId.value : this.pieceId,
    configJson: configJson ?? this.configJson,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  SessionConfigRow copyWithCompanion(SessionConfigsCompanion data) {
    return SessionConfigRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      pieceId: data.pieceId.present ? data.pieceId.value : this.pieceId,
      configJson: data.configJson.present
          ? data.configJson.value
          : this.configJson,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SessionConfigRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('pieceId: $pieceId, ')
          ..write('configJson: $configJson, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name, pieceId, configJson, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SessionConfigRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.pieceId == this.pieceId &&
          other.configJson == this.configJson &&
          other.updatedAt == this.updatedAt);
}

class SessionConfigsCompanion extends UpdateCompanion<SessionConfigRow> {
  final Value<int> id;
  final Value<String?> name;
  final Value<String?> pieceId;
  final Value<String> configJson;
  final Value<DateTime> updatedAt;
  const SessionConfigsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.pieceId = const Value.absent(),
    this.configJson = const Value.absent(),
    this.updatedAt = const Value.absent(),
  });
  SessionConfigsCompanion.insert({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.pieceId = const Value.absent(),
    required String configJson,
    required DateTime updatedAt,
  }) : configJson = Value(configJson),
       updatedAt = Value(updatedAt);
  static Insertable<SessionConfigRow> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<String>? pieceId,
    Expression<String>? configJson,
    Expression<DateTime>? updatedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (pieceId != null) 'piece_id': pieceId,
      if (configJson != null) 'config_json': configJson,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  SessionConfigsCompanion copyWith({
    Value<int>? id,
    Value<String?>? name,
    Value<String?>? pieceId,
    Value<String>? configJson,
    Value<DateTime>? updatedAt,
  }) {
    return SessionConfigsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      pieceId: pieceId ?? this.pieceId,
      configJson: configJson ?? this.configJson,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (pieceId.present) {
      map['piece_id'] = Variable<String>(pieceId.value);
    }
    if (configJson.present) {
      map['config_json'] = Variable<String>(configJson.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SessionConfigsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('pieceId: $pieceId, ')
          ..write('configJson: $configJson, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}

class $InstrumentProfilesTable extends InstrumentProfiles
    with TableInfo<$InstrumentProfilesTable, InstrumentProfileRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $InstrumentProfilesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _deviceKeyMeta = const VerificationMeta(
    'deviceKey',
  );
  @override
  late final GeneratedColumn<String> deviceKey = GeneratedColumn<String>(
    'device_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _jsonMeta = const VerificationMeta('json');
  @override
  late final GeneratedColumn<String> json = GeneratedColumn<String>(
    'json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [deviceKey, json, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'instrument_profiles';
  @override
  VerificationContext validateIntegrity(
    Insertable<InstrumentProfileRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('device_key')) {
      context.handle(
        _deviceKeyMeta,
        deviceKey.isAcceptableOrUnknown(data['device_key']!, _deviceKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceKeyMeta);
    }
    if (data.containsKey('json')) {
      context.handle(
        _jsonMeta,
        json.isAcceptableOrUnknown(data['json']!, _jsonMeta),
      );
    } else if (isInserting) {
      context.missing(_jsonMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {deviceKey};
  @override
  InstrumentProfileRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return InstrumentProfileRow(
      deviceKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_key'],
      )!,
      json: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}json'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $InstrumentProfilesTable createAlias(String alias) {
    return $InstrumentProfilesTable(attachedDatabase, alias);
  }
}

class InstrumentProfileRow extends DataClass
    implements Insertable<InstrumentProfileRow> {
  /// Device key: MIDI device name, `mic`, or `none`.
  final String deviceKey;
  final String json;
  final DateTime updatedAt;
  const InstrumentProfileRow({
    required this.deviceKey,
    required this.json,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['device_key'] = Variable<String>(deviceKey);
    map['json'] = Variable<String>(json);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  InstrumentProfilesCompanion toCompanion(bool nullToAbsent) {
    return InstrumentProfilesCompanion(
      deviceKey: Value(deviceKey),
      json: Value(json),
      updatedAt: Value(updatedAt),
    );
  }

  factory InstrumentProfileRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return InstrumentProfileRow(
      deviceKey: serializer.fromJson<String>(json['deviceKey']),
      json: serializer.fromJson<String>(json['json']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'deviceKey': serializer.toJson<String>(deviceKey),
      'json': serializer.toJson<String>(json),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  InstrumentProfileRow copyWith({
    String? deviceKey,
    String? json,
    DateTime? updatedAt,
  }) => InstrumentProfileRow(
    deviceKey: deviceKey ?? this.deviceKey,
    json: json ?? this.json,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  InstrumentProfileRow copyWithCompanion(InstrumentProfilesCompanion data) {
    return InstrumentProfileRow(
      deviceKey: data.deviceKey.present ? data.deviceKey.value : this.deviceKey,
      json: data.json.present ? data.json.value : this.json,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('InstrumentProfileRow(')
          ..write('deviceKey: $deviceKey, ')
          ..write('json: $json, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(deviceKey, json, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is InstrumentProfileRow &&
          other.deviceKey == this.deviceKey &&
          other.json == this.json &&
          other.updatedAt == this.updatedAt);
}

class InstrumentProfilesCompanion
    extends UpdateCompanion<InstrumentProfileRow> {
  final Value<String> deviceKey;
  final Value<String> json;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const InstrumentProfilesCompanion({
    this.deviceKey = const Value.absent(),
    this.json = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  InstrumentProfilesCompanion.insert({
    required String deviceKey,
    required String json,
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : deviceKey = Value(deviceKey),
       json = Value(json),
       updatedAt = Value(updatedAt);
  static Insertable<InstrumentProfileRow> custom({
    Expression<String>? deviceKey,
    Expression<String>? json,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (deviceKey != null) 'device_key': deviceKey,
      if (json != null) 'json': json,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  InstrumentProfilesCompanion copyWith({
    Value<String>? deviceKey,
    Value<String>? json,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return InstrumentProfilesCompanion(
      deviceKey: deviceKey ?? this.deviceKey,
      json: json ?? this.json,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (deviceKey.present) {
      map['device_key'] = Variable<String>(deviceKey.value);
    }
    if (json.present) {
      map['json'] = Variable<String>(json.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('InstrumentProfilesCompanion(')
          ..write('deviceKey: $deviceKey, ')
          ..write('json: $json, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DeviceLatenciesTable extends DeviceLatencies
    with TableInfo<$DeviceLatenciesTable, DeviceLatency> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DeviceLatenciesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _deviceKeyMeta = const VerificationMeta(
    'deviceKey',
  );
  @override
  late final GeneratedColumn<String> deviceKey = GeneratedColumn<String>(
    'device_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _directionMeta = const VerificationMeta(
    'direction',
  );
  @override
  late final GeneratedColumn<String> direction = GeneratedColumn<String>(
    'direction',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _microsMeta = const VerificationMeta('micros');
  @override
  late final GeneratedColumn<int> micros = GeneratedColumn<int>(
    'micros',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [deviceKey, direction, micros];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'device_latencies';
  @override
  VerificationContext validateIntegrity(
    Insertable<DeviceLatency> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('device_key')) {
      context.handle(
        _deviceKeyMeta,
        deviceKey.isAcceptableOrUnknown(data['device_key']!, _deviceKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceKeyMeta);
    }
    if (data.containsKey('direction')) {
      context.handle(
        _directionMeta,
        direction.isAcceptableOrUnknown(data['direction']!, _directionMeta),
      );
    } else if (isInserting) {
      context.missing(_directionMeta);
    }
    if (data.containsKey('micros')) {
      context.handle(
        _microsMeta,
        micros.isAcceptableOrUnknown(data['micros']!, _microsMeta),
      );
    } else if (isInserting) {
      context.missing(_microsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {deviceKey, direction};
  @override
  DeviceLatency map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DeviceLatency(
      deviceKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_key'],
      )!,
      direction: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}direction'],
      )!,
      micros: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}micros'],
      )!,
    );
  }

  @override
  $DeviceLatenciesTable createAlias(String alias) {
    return $DeviceLatenciesTable(attachedDatabase, alias);
  }
}

class DeviceLatency extends DataClass implements Insertable<DeviceLatency> {
  final String deviceKey;

  /// output, input, midiIn, midiOut or correction.
  final String direction;
  final int micros;
  const DeviceLatency({
    required this.deviceKey,
    required this.direction,
    required this.micros,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['device_key'] = Variable<String>(deviceKey);
    map['direction'] = Variable<String>(direction);
    map['micros'] = Variable<int>(micros);
    return map;
  }

  DeviceLatenciesCompanion toCompanion(bool nullToAbsent) {
    return DeviceLatenciesCompanion(
      deviceKey: Value(deviceKey),
      direction: Value(direction),
      micros: Value(micros),
    );
  }

  factory DeviceLatency.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DeviceLatency(
      deviceKey: serializer.fromJson<String>(json['deviceKey']),
      direction: serializer.fromJson<String>(json['direction']),
      micros: serializer.fromJson<int>(json['micros']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'deviceKey': serializer.toJson<String>(deviceKey),
      'direction': serializer.toJson<String>(direction),
      'micros': serializer.toJson<int>(micros),
    };
  }

  DeviceLatency copyWith({String? deviceKey, String? direction, int? micros}) =>
      DeviceLatency(
        deviceKey: deviceKey ?? this.deviceKey,
        direction: direction ?? this.direction,
        micros: micros ?? this.micros,
      );
  DeviceLatency copyWithCompanion(DeviceLatenciesCompanion data) {
    return DeviceLatency(
      deviceKey: data.deviceKey.present ? data.deviceKey.value : this.deviceKey,
      direction: data.direction.present ? data.direction.value : this.direction,
      micros: data.micros.present ? data.micros.value : this.micros,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DeviceLatency(')
          ..write('deviceKey: $deviceKey, ')
          ..write('direction: $direction, ')
          ..write('micros: $micros')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(deviceKey, direction, micros);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DeviceLatency &&
          other.deviceKey == this.deviceKey &&
          other.direction == this.direction &&
          other.micros == this.micros);
}

class DeviceLatenciesCompanion extends UpdateCompanion<DeviceLatency> {
  final Value<String> deviceKey;
  final Value<String> direction;
  final Value<int> micros;
  final Value<int> rowid;
  const DeviceLatenciesCompanion({
    this.deviceKey = const Value.absent(),
    this.direction = const Value.absent(),
    this.micros = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DeviceLatenciesCompanion.insert({
    required String deviceKey,
    required String direction,
    required int micros,
    this.rowid = const Value.absent(),
  }) : deviceKey = Value(deviceKey),
       direction = Value(direction),
       micros = Value(micros);
  static Insertable<DeviceLatency> custom({
    Expression<String>? deviceKey,
    Expression<String>? direction,
    Expression<int>? micros,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (deviceKey != null) 'device_key': deviceKey,
      if (direction != null) 'direction': direction,
      if (micros != null) 'micros': micros,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DeviceLatenciesCompanion copyWith({
    Value<String>? deviceKey,
    Value<String>? direction,
    Value<int>? micros,
    Value<int>? rowid,
  }) {
    return DeviceLatenciesCompanion(
      deviceKey: deviceKey ?? this.deviceKey,
      direction: direction ?? this.direction,
      micros: micros ?? this.micros,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (deviceKey.present) {
      map['device_key'] = Variable<String>(deviceKey.value);
    }
    if (direction.present) {
      map['direction'] = Variable<String>(direction.value);
    }
    if (micros.present) {
      map['micros'] = Variable<int>(micros.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DeviceLatenciesCompanion(')
          ..write('deviceKey: $deviceKey, ')
          ..write('direction: $direction, ')
          ..write('micros: $micros, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SessionsTable extends Sessions with TableInfo<$SessionsTable, Session> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SessionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _pieceIdMeta = const VerificationMeta(
    'pieceId',
  );
  @override
  late final GeneratedColumn<String> pieceId = GeneratedColumn<String>(
    'piece_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lessonIdMeta = const VerificationMeta(
    'lessonId',
  );
  @override
  late final GeneratedColumn<String> lessonId = GeneratedColumn<String>(
    'lesson_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _stepIndexMeta = const VerificationMeta(
    'stepIndex',
  );
  @override
  late final GeneratedColumn<int> stepIndex = GeneratedColumn<int>(
    'step_index',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _modeMeta = const VerificationMeta('mode');
  @override
  late final GeneratedColumn<String> mode = GeneratedColumn<String>(
    'mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _tempoScaleMeta = const VerificationMeta(
    'tempoScale',
  );
  @override
  late final GeneratedColumn<double> tempoScale = GeneratedColumn<double>(
    'tempo_scale',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _startedAtMeta = const VerificationMeta(
    'startedAt',
  );
  @override
  late final GeneratedColumn<DateTime> startedAt = GeneratedColumn<DateTime>(
    'started_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _durationMsMeta = const VerificationMeta(
    'durationMs',
  );
  @override
  late final GeneratedColumn<int> durationMs = GeneratedColumn<int>(
    'duration_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _accuracyMeta = const VerificationMeta(
    'accuracy',
  );
  @override
  late final GeneratedColumn<double> accuracy = GeneratedColumn<double>(
    'accuracy',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _starsMeta = const VerificationMeta('stars');
  @override
  late final GeneratedColumn<int> stars = GeneratedColumn<int>(
    'stars',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _extrasMeta = const VerificationMeta('extras');
  @override
  late final GeneratedColumn<int> extras = GeneratedColumn<int>(
    'extras',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    pieceId,
    lessonId,
    stepIndex,
    mode,
    tempoScale,
    startedAt,
    durationMs,
    accuracy,
    stars,
    extras,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sessions';
  @override
  VerificationContext validateIntegrity(
    Insertable<Session> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('piece_id')) {
      context.handle(
        _pieceIdMeta,
        pieceId.isAcceptableOrUnknown(data['piece_id']!, _pieceIdMeta),
      );
    }
    if (data.containsKey('lesson_id')) {
      context.handle(
        _lessonIdMeta,
        lessonId.isAcceptableOrUnknown(data['lesson_id']!, _lessonIdMeta),
      );
    }
    if (data.containsKey('step_index')) {
      context.handle(
        _stepIndexMeta,
        stepIndex.isAcceptableOrUnknown(data['step_index']!, _stepIndexMeta),
      );
    }
    if (data.containsKey('mode')) {
      context.handle(
        _modeMeta,
        mode.isAcceptableOrUnknown(data['mode']!, _modeMeta),
      );
    } else if (isInserting) {
      context.missing(_modeMeta);
    }
    if (data.containsKey('tempo_scale')) {
      context.handle(
        _tempoScaleMeta,
        tempoScale.isAcceptableOrUnknown(data['tempo_scale']!, _tempoScaleMeta),
      );
    } else if (isInserting) {
      context.missing(_tempoScaleMeta);
    }
    if (data.containsKey('started_at')) {
      context.handle(
        _startedAtMeta,
        startedAt.isAcceptableOrUnknown(data['started_at']!, _startedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_startedAtMeta);
    }
    if (data.containsKey('duration_ms')) {
      context.handle(
        _durationMsMeta,
        durationMs.isAcceptableOrUnknown(data['duration_ms']!, _durationMsMeta),
      );
    } else if (isInserting) {
      context.missing(_durationMsMeta);
    }
    if (data.containsKey('accuracy')) {
      context.handle(
        _accuracyMeta,
        accuracy.isAcceptableOrUnknown(data['accuracy']!, _accuracyMeta),
      );
    } else if (isInserting) {
      context.missing(_accuracyMeta);
    }
    if (data.containsKey('stars')) {
      context.handle(
        _starsMeta,
        stars.isAcceptableOrUnknown(data['stars']!, _starsMeta),
      );
    } else if (isInserting) {
      context.missing(_starsMeta);
    }
    if (data.containsKey('extras')) {
      context.handle(
        _extrasMeta,
        extras.isAcceptableOrUnknown(data['extras']!, _extrasMeta),
      );
    } else if (isInserting) {
      context.missing(_extrasMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Session map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Session(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      pieceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}piece_id'],
      ),
      lessonId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}lesson_id'],
      ),
      stepIndex: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}step_index'],
      ),
      mode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mode'],
      )!,
      tempoScale: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}tempo_scale'],
      )!,
      startedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}started_at'],
      )!,
      durationMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration_ms'],
      )!,
      accuracy: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}accuracy'],
      )!,
      stars: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}stars'],
      )!,
      extras: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}extras'],
      )!,
    );
  }

  @override
  $SessionsTable createAlias(String alias) {
    return $SessionsTable(attachedDatabase, alias);
  }
}

class Session extends DataClass implements Insertable<Session> {
  final int id;
  final String? pieceId;
  final String? lessonId;
  final int? stepIndex;
  final String mode;
  final double tempoScale;
  final DateTime startedAt;
  final int durationMs;
  final double accuracy;
  final int stars;
  final int extras;
  const Session({
    required this.id,
    this.pieceId,
    this.lessonId,
    this.stepIndex,
    required this.mode,
    required this.tempoScale,
    required this.startedAt,
    required this.durationMs,
    required this.accuracy,
    required this.stars,
    required this.extras,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    if (!nullToAbsent || pieceId != null) {
      map['piece_id'] = Variable<String>(pieceId);
    }
    if (!nullToAbsent || lessonId != null) {
      map['lesson_id'] = Variable<String>(lessonId);
    }
    if (!nullToAbsent || stepIndex != null) {
      map['step_index'] = Variable<int>(stepIndex);
    }
    map['mode'] = Variable<String>(mode);
    map['tempo_scale'] = Variable<double>(tempoScale);
    map['started_at'] = Variable<DateTime>(startedAt);
    map['duration_ms'] = Variable<int>(durationMs);
    map['accuracy'] = Variable<double>(accuracy);
    map['stars'] = Variable<int>(stars);
    map['extras'] = Variable<int>(extras);
    return map;
  }

  SessionsCompanion toCompanion(bool nullToAbsent) {
    return SessionsCompanion(
      id: Value(id),
      pieceId: pieceId == null && nullToAbsent
          ? const Value.absent()
          : Value(pieceId),
      lessonId: lessonId == null && nullToAbsent
          ? const Value.absent()
          : Value(lessonId),
      stepIndex: stepIndex == null && nullToAbsent
          ? const Value.absent()
          : Value(stepIndex),
      mode: Value(mode),
      tempoScale: Value(tempoScale),
      startedAt: Value(startedAt),
      durationMs: Value(durationMs),
      accuracy: Value(accuracy),
      stars: Value(stars),
      extras: Value(extras),
    );
  }

  factory Session.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Session(
      id: serializer.fromJson<int>(json['id']),
      pieceId: serializer.fromJson<String?>(json['pieceId']),
      lessonId: serializer.fromJson<String?>(json['lessonId']),
      stepIndex: serializer.fromJson<int?>(json['stepIndex']),
      mode: serializer.fromJson<String>(json['mode']),
      tempoScale: serializer.fromJson<double>(json['tempoScale']),
      startedAt: serializer.fromJson<DateTime>(json['startedAt']),
      durationMs: serializer.fromJson<int>(json['durationMs']),
      accuracy: serializer.fromJson<double>(json['accuracy']),
      stars: serializer.fromJson<int>(json['stars']),
      extras: serializer.fromJson<int>(json['extras']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'pieceId': serializer.toJson<String?>(pieceId),
      'lessonId': serializer.toJson<String?>(lessonId),
      'stepIndex': serializer.toJson<int?>(stepIndex),
      'mode': serializer.toJson<String>(mode),
      'tempoScale': serializer.toJson<double>(tempoScale),
      'startedAt': serializer.toJson<DateTime>(startedAt),
      'durationMs': serializer.toJson<int>(durationMs),
      'accuracy': serializer.toJson<double>(accuracy),
      'stars': serializer.toJson<int>(stars),
      'extras': serializer.toJson<int>(extras),
    };
  }

  Session copyWith({
    int? id,
    Value<String?> pieceId = const Value.absent(),
    Value<String?> lessonId = const Value.absent(),
    Value<int?> stepIndex = const Value.absent(),
    String? mode,
    double? tempoScale,
    DateTime? startedAt,
    int? durationMs,
    double? accuracy,
    int? stars,
    int? extras,
  }) => Session(
    id: id ?? this.id,
    pieceId: pieceId.present ? pieceId.value : this.pieceId,
    lessonId: lessonId.present ? lessonId.value : this.lessonId,
    stepIndex: stepIndex.present ? stepIndex.value : this.stepIndex,
    mode: mode ?? this.mode,
    tempoScale: tempoScale ?? this.tempoScale,
    startedAt: startedAt ?? this.startedAt,
    durationMs: durationMs ?? this.durationMs,
    accuracy: accuracy ?? this.accuracy,
    stars: stars ?? this.stars,
    extras: extras ?? this.extras,
  );
  Session copyWithCompanion(SessionsCompanion data) {
    return Session(
      id: data.id.present ? data.id.value : this.id,
      pieceId: data.pieceId.present ? data.pieceId.value : this.pieceId,
      lessonId: data.lessonId.present ? data.lessonId.value : this.lessonId,
      stepIndex: data.stepIndex.present ? data.stepIndex.value : this.stepIndex,
      mode: data.mode.present ? data.mode.value : this.mode,
      tempoScale: data.tempoScale.present
          ? data.tempoScale.value
          : this.tempoScale,
      startedAt: data.startedAt.present ? data.startedAt.value : this.startedAt,
      durationMs: data.durationMs.present
          ? data.durationMs.value
          : this.durationMs,
      accuracy: data.accuracy.present ? data.accuracy.value : this.accuracy,
      stars: data.stars.present ? data.stars.value : this.stars,
      extras: data.extras.present ? data.extras.value : this.extras,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Session(')
          ..write('id: $id, ')
          ..write('pieceId: $pieceId, ')
          ..write('lessonId: $lessonId, ')
          ..write('stepIndex: $stepIndex, ')
          ..write('mode: $mode, ')
          ..write('tempoScale: $tempoScale, ')
          ..write('startedAt: $startedAt, ')
          ..write('durationMs: $durationMs, ')
          ..write('accuracy: $accuracy, ')
          ..write('stars: $stars, ')
          ..write('extras: $extras')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    pieceId,
    lessonId,
    stepIndex,
    mode,
    tempoScale,
    startedAt,
    durationMs,
    accuracy,
    stars,
    extras,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Session &&
          other.id == this.id &&
          other.pieceId == this.pieceId &&
          other.lessonId == this.lessonId &&
          other.stepIndex == this.stepIndex &&
          other.mode == this.mode &&
          other.tempoScale == this.tempoScale &&
          other.startedAt == this.startedAt &&
          other.durationMs == this.durationMs &&
          other.accuracy == this.accuracy &&
          other.stars == this.stars &&
          other.extras == this.extras);
}

class SessionsCompanion extends UpdateCompanion<Session> {
  final Value<int> id;
  final Value<String?> pieceId;
  final Value<String?> lessonId;
  final Value<int?> stepIndex;
  final Value<String> mode;
  final Value<double> tempoScale;
  final Value<DateTime> startedAt;
  final Value<int> durationMs;
  final Value<double> accuracy;
  final Value<int> stars;
  final Value<int> extras;
  const SessionsCompanion({
    this.id = const Value.absent(),
    this.pieceId = const Value.absent(),
    this.lessonId = const Value.absent(),
    this.stepIndex = const Value.absent(),
    this.mode = const Value.absent(),
    this.tempoScale = const Value.absent(),
    this.startedAt = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.accuracy = const Value.absent(),
    this.stars = const Value.absent(),
    this.extras = const Value.absent(),
  });
  SessionsCompanion.insert({
    this.id = const Value.absent(),
    this.pieceId = const Value.absent(),
    this.lessonId = const Value.absent(),
    this.stepIndex = const Value.absent(),
    required String mode,
    required double tempoScale,
    required DateTime startedAt,
    required int durationMs,
    required double accuracy,
    required int stars,
    required int extras,
  }) : mode = Value(mode),
       tempoScale = Value(tempoScale),
       startedAt = Value(startedAt),
       durationMs = Value(durationMs),
       accuracy = Value(accuracy),
       stars = Value(stars),
       extras = Value(extras);
  static Insertable<Session> custom({
    Expression<int>? id,
    Expression<String>? pieceId,
    Expression<String>? lessonId,
    Expression<int>? stepIndex,
    Expression<String>? mode,
    Expression<double>? tempoScale,
    Expression<DateTime>? startedAt,
    Expression<int>? durationMs,
    Expression<double>? accuracy,
    Expression<int>? stars,
    Expression<int>? extras,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (pieceId != null) 'piece_id': pieceId,
      if (lessonId != null) 'lesson_id': lessonId,
      if (stepIndex != null) 'step_index': stepIndex,
      if (mode != null) 'mode': mode,
      if (tempoScale != null) 'tempo_scale': tempoScale,
      if (startedAt != null) 'started_at': startedAt,
      if (durationMs != null) 'duration_ms': durationMs,
      if (accuracy != null) 'accuracy': accuracy,
      if (stars != null) 'stars': stars,
      if (extras != null) 'extras': extras,
    });
  }

  SessionsCompanion copyWith({
    Value<int>? id,
    Value<String?>? pieceId,
    Value<String?>? lessonId,
    Value<int?>? stepIndex,
    Value<String>? mode,
    Value<double>? tempoScale,
    Value<DateTime>? startedAt,
    Value<int>? durationMs,
    Value<double>? accuracy,
    Value<int>? stars,
    Value<int>? extras,
  }) {
    return SessionsCompanion(
      id: id ?? this.id,
      pieceId: pieceId ?? this.pieceId,
      lessonId: lessonId ?? this.lessonId,
      stepIndex: stepIndex ?? this.stepIndex,
      mode: mode ?? this.mode,
      tempoScale: tempoScale ?? this.tempoScale,
      startedAt: startedAt ?? this.startedAt,
      durationMs: durationMs ?? this.durationMs,
      accuracy: accuracy ?? this.accuracy,
      stars: stars ?? this.stars,
      extras: extras ?? this.extras,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (pieceId.present) {
      map['piece_id'] = Variable<String>(pieceId.value);
    }
    if (lessonId.present) {
      map['lesson_id'] = Variable<String>(lessonId.value);
    }
    if (stepIndex.present) {
      map['step_index'] = Variable<int>(stepIndex.value);
    }
    if (mode.present) {
      map['mode'] = Variable<String>(mode.value);
    }
    if (tempoScale.present) {
      map['tempo_scale'] = Variable<double>(tempoScale.value);
    }
    if (startedAt.present) {
      map['started_at'] = Variable<DateTime>(startedAt.value);
    }
    if (durationMs.present) {
      map['duration_ms'] = Variable<int>(durationMs.value);
    }
    if (accuracy.present) {
      map['accuracy'] = Variable<double>(accuracy.value);
    }
    if (stars.present) {
      map['stars'] = Variable<int>(stars.value);
    }
    if (extras.present) {
      map['extras'] = Variable<int>(extras.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SessionsCompanion(')
          ..write('id: $id, ')
          ..write('pieceId: $pieceId, ')
          ..write('lessonId: $lessonId, ')
          ..write('stepIndex: $stepIndex, ')
          ..write('mode: $mode, ')
          ..write('tempoScale: $tempoScale, ')
          ..write('startedAt: $startedAt, ')
          ..write('durationMs: $durationMs, ')
          ..write('accuracy: $accuracy, ')
          ..write('stars: $stars, ')
          ..write('extras: $extras')
          ..write(')'))
        .toString();
  }
}

class $SessionNotesTable extends SessionNotes
    with TableInfo<$SessionNotesTable, SessionNote> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SessionNotesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _sessionIdMeta = const VerificationMeta(
    'sessionId',
  );
  @override
  late final GeneratedColumn<int> sessionId = GeneratedColumn<int>(
    'session_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES sessions (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _noteIdMeta = const VerificationMeta('noteId');
  @override
  late final GeneratedColumn<int> noteId = GeneratedColumn<int>(
    'note_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originalPitchMeta = const VerificationMeta(
    'originalPitch',
  );
  @override
  late final GeneratedColumn<int> originalPitch = GeneratedColumn<int>(
    'original_pitch',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _presentedPitchMeta = const VerificationMeta(
    'presentedPitch',
  );
  @override
  late final GeneratedColumn<int> presentedPitch = GeneratedColumn<int>(
    'presented_pitch',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _playedPitchMeta = const VerificationMeta(
    'playedPitch',
  );
  @override
  late final GeneratedColumn<int> playedPitch = GeneratedColumn<int>(
    'played_pitch',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _pitchVerdictMeta = const VerificationMeta(
    'pitchVerdict',
  );
  @override
  late final GeneratedColumn<String> pitchVerdict = GeneratedColumn<String>(
    'pitch_verdict',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _onsetVerdictMeta = const VerificationMeta(
    'onsetVerdict',
  );
  @override
  late final GeneratedColumn<String> onsetVerdict = GeneratedColumn<String>(
    'onset_verdict',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _holdVerdictMeta = const VerificationMeta(
    'holdVerdict',
  );
  @override
  late final GeneratedColumn<String> holdVerdict = GeneratedColumn<String>(
    'hold_verdict',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _offsetMicrosMeta = const VerificationMeta(
    'offsetMicros',
  );
  @override
  late final GeneratedColumn<int> offsetMicros = GeneratedColumn<int>(
    'offset_micros',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    sessionId,
    noteId,
    originalPitch,
    presentedPitch,
    playedPitch,
    pitchVerdict,
    onsetVerdict,
    holdVerdict,
    offsetMicros,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'session_notes';
  @override
  VerificationContext validateIntegrity(
    Insertable<SessionNote> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('session_id')) {
      context.handle(
        _sessionIdMeta,
        sessionId.isAcceptableOrUnknown(data['session_id']!, _sessionIdMeta),
      );
    } else if (isInserting) {
      context.missing(_sessionIdMeta);
    }
    if (data.containsKey('note_id')) {
      context.handle(
        _noteIdMeta,
        noteId.isAcceptableOrUnknown(data['note_id']!, _noteIdMeta),
      );
    } else if (isInserting) {
      context.missing(_noteIdMeta);
    }
    if (data.containsKey('original_pitch')) {
      context.handle(
        _originalPitchMeta,
        originalPitch.isAcceptableOrUnknown(
          data['original_pitch']!,
          _originalPitchMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originalPitchMeta);
    }
    if (data.containsKey('presented_pitch')) {
      context.handle(
        _presentedPitchMeta,
        presentedPitch.isAcceptableOrUnknown(
          data['presented_pitch']!,
          _presentedPitchMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_presentedPitchMeta);
    }
    if (data.containsKey('played_pitch')) {
      context.handle(
        _playedPitchMeta,
        playedPitch.isAcceptableOrUnknown(
          data['played_pitch']!,
          _playedPitchMeta,
        ),
      );
    }
    if (data.containsKey('pitch_verdict')) {
      context.handle(
        _pitchVerdictMeta,
        pitchVerdict.isAcceptableOrUnknown(
          data['pitch_verdict']!,
          _pitchVerdictMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_pitchVerdictMeta);
    }
    if (data.containsKey('onset_verdict')) {
      context.handle(
        _onsetVerdictMeta,
        onsetVerdict.isAcceptableOrUnknown(
          data['onset_verdict']!,
          _onsetVerdictMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_onsetVerdictMeta);
    }
    if (data.containsKey('hold_verdict')) {
      context.handle(
        _holdVerdictMeta,
        holdVerdict.isAcceptableOrUnknown(
          data['hold_verdict']!,
          _holdVerdictMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_holdVerdictMeta);
    }
    if (data.containsKey('offset_micros')) {
      context.handle(
        _offsetMicrosMeta,
        offsetMicros.isAcceptableOrUnknown(
          data['offset_micros']!,
          _offsetMicrosMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => const {};
  @override
  SessionNote map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SessionNote(
      sessionId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}session_id'],
      )!,
      noteId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}note_id'],
      )!,
      originalPitch: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}original_pitch'],
      )!,
      presentedPitch: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}presented_pitch'],
      )!,
      playedPitch: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}played_pitch'],
      ),
      pitchVerdict: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}pitch_verdict'],
      )!,
      onsetVerdict: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}onset_verdict'],
      )!,
      holdVerdict: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hold_verdict'],
      )!,
      offsetMicros: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}offset_micros'],
      ),
    );
  }

  @override
  $SessionNotesTable createAlias(String alias) {
    return $SessionNotesTable(attachedDatabase, alias);
  }
}

class SessionNote extends DataClass implements Insertable<SessionNote> {
  final int sessionId;
  final int noteId;
  final int originalPitch;
  final int presentedPitch;
  final int? playedPitch;
  final String pitchVerdict;
  final String onsetVerdict;
  final String holdVerdict;
  final int? offsetMicros;
  const SessionNote({
    required this.sessionId,
    required this.noteId,
    required this.originalPitch,
    required this.presentedPitch,
    this.playedPitch,
    required this.pitchVerdict,
    required this.onsetVerdict,
    required this.holdVerdict,
    this.offsetMicros,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['session_id'] = Variable<int>(sessionId);
    map['note_id'] = Variable<int>(noteId);
    map['original_pitch'] = Variable<int>(originalPitch);
    map['presented_pitch'] = Variable<int>(presentedPitch);
    if (!nullToAbsent || playedPitch != null) {
      map['played_pitch'] = Variable<int>(playedPitch);
    }
    map['pitch_verdict'] = Variable<String>(pitchVerdict);
    map['onset_verdict'] = Variable<String>(onsetVerdict);
    map['hold_verdict'] = Variable<String>(holdVerdict);
    if (!nullToAbsent || offsetMicros != null) {
      map['offset_micros'] = Variable<int>(offsetMicros);
    }
    return map;
  }

  SessionNotesCompanion toCompanion(bool nullToAbsent) {
    return SessionNotesCompanion(
      sessionId: Value(sessionId),
      noteId: Value(noteId),
      originalPitch: Value(originalPitch),
      presentedPitch: Value(presentedPitch),
      playedPitch: playedPitch == null && nullToAbsent
          ? const Value.absent()
          : Value(playedPitch),
      pitchVerdict: Value(pitchVerdict),
      onsetVerdict: Value(onsetVerdict),
      holdVerdict: Value(holdVerdict),
      offsetMicros: offsetMicros == null && nullToAbsent
          ? const Value.absent()
          : Value(offsetMicros),
    );
  }

  factory SessionNote.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SessionNote(
      sessionId: serializer.fromJson<int>(json['sessionId']),
      noteId: serializer.fromJson<int>(json['noteId']),
      originalPitch: serializer.fromJson<int>(json['originalPitch']),
      presentedPitch: serializer.fromJson<int>(json['presentedPitch']),
      playedPitch: serializer.fromJson<int?>(json['playedPitch']),
      pitchVerdict: serializer.fromJson<String>(json['pitchVerdict']),
      onsetVerdict: serializer.fromJson<String>(json['onsetVerdict']),
      holdVerdict: serializer.fromJson<String>(json['holdVerdict']),
      offsetMicros: serializer.fromJson<int?>(json['offsetMicros']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'sessionId': serializer.toJson<int>(sessionId),
      'noteId': serializer.toJson<int>(noteId),
      'originalPitch': serializer.toJson<int>(originalPitch),
      'presentedPitch': serializer.toJson<int>(presentedPitch),
      'playedPitch': serializer.toJson<int?>(playedPitch),
      'pitchVerdict': serializer.toJson<String>(pitchVerdict),
      'onsetVerdict': serializer.toJson<String>(onsetVerdict),
      'holdVerdict': serializer.toJson<String>(holdVerdict),
      'offsetMicros': serializer.toJson<int?>(offsetMicros),
    };
  }

  SessionNote copyWith({
    int? sessionId,
    int? noteId,
    int? originalPitch,
    int? presentedPitch,
    Value<int?> playedPitch = const Value.absent(),
    String? pitchVerdict,
    String? onsetVerdict,
    String? holdVerdict,
    Value<int?> offsetMicros = const Value.absent(),
  }) => SessionNote(
    sessionId: sessionId ?? this.sessionId,
    noteId: noteId ?? this.noteId,
    originalPitch: originalPitch ?? this.originalPitch,
    presentedPitch: presentedPitch ?? this.presentedPitch,
    playedPitch: playedPitch.present ? playedPitch.value : this.playedPitch,
    pitchVerdict: pitchVerdict ?? this.pitchVerdict,
    onsetVerdict: onsetVerdict ?? this.onsetVerdict,
    holdVerdict: holdVerdict ?? this.holdVerdict,
    offsetMicros: offsetMicros.present ? offsetMicros.value : this.offsetMicros,
  );
  SessionNote copyWithCompanion(SessionNotesCompanion data) {
    return SessionNote(
      sessionId: data.sessionId.present ? data.sessionId.value : this.sessionId,
      noteId: data.noteId.present ? data.noteId.value : this.noteId,
      originalPitch: data.originalPitch.present
          ? data.originalPitch.value
          : this.originalPitch,
      presentedPitch: data.presentedPitch.present
          ? data.presentedPitch.value
          : this.presentedPitch,
      playedPitch: data.playedPitch.present
          ? data.playedPitch.value
          : this.playedPitch,
      pitchVerdict: data.pitchVerdict.present
          ? data.pitchVerdict.value
          : this.pitchVerdict,
      onsetVerdict: data.onsetVerdict.present
          ? data.onsetVerdict.value
          : this.onsetVerdict,
      holdVerdict: data.holdVerdict.present
          ? data.holdVerdict.value
          : this.holdVerdict,
      offsetMicros: data.offsetMicros.present
          ? data.offsetMicros.value
          : this.offsetMicros,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SessionNote(')
          ..write('sessionId: $sessionId, ')
          ..write('noteId: $noteId, ')
          ..write('originalPitch: $originalPitch, ')
          ..write('presentedPitch: $presentedPitch, ')
          ..write('playedPitch: $playedPitch, ')
          ..write('pitchVerdict: $pitchVerdict, ')
          ..write('onsetVerdict: $onsetVerdict, ')
          ..write('holdVerdict: $holdVerdict, ')
          ..write('offsetMicros: $offsetMicros')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    sessionId,
    noteId,
    originalPitch,
    presentedPitch,
    playedPitch,
    pitchVerdict,
    onsetVerdict,
    holdVerdict,
    offsetMicros,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SessionNote &&
          other.sessionId == this.sessionId &&
          other.noteId == this.noteId &&
          other.originalPitch == this.originalPitch &&
          other.presentedPitch == this.presentedPitch &&
          other.playedPitch == this.playedPitch &&
          other.pitchVerdict == this.pitchVerdict &&
          other.onsetVerdict == this.onsetVerdict &&
          other.holdVerdict == this.holdVerdict &&
          other.offsetMicros == this.offsetMicros);
}

class SessionNotesCompanion extends UpdateCompanion<SessionNote> {
  final Value<int> sessionId;
  final Value<int> noteId;
  final Value<int> originalPitch;
  final Value<int> presentedPitch;
  final Value<int?> playedPitch;
  final Value<String> pitchVerdict;
  final Value<String> onsetVerdict;
  final Value<String> holdVerdict;
  final Value<int?> offsetMicros;
  final Value<int> rowid;
  const SessionNotesCompanion({
    this.sessionId = const Value.absent(),
    this.noteId = const Value.absent(),
    this.originalPitch = const Value.absent(),
    this.presentedPitch = const Value.absent(),
    this.playedPitch = const Value.absent(),
    this.pitchVerdict = const Value.absent(),
    this.onsetVerdict = const Value.absent(),
    this.holdVerdict = const Value.absent(),
    this.offsetMicros = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SessionNotesCompanion.insert({
    required int sessionId,
    required int noteId,
    required int originalPitch,
    required int presentedPitch,
    this.playedPitch = const Value.absent(),
    required String pitchVerdict,
    required String onsetVerdict,
    required String holdVerdict,
    this.offsetMicros = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : sessionId = Value(sessionId),
       noteId = Value(noteId),
       originalPitch = Value(originalPitch),
       presentedPitch = Value(presentedPitch),
       pitchVerdict = Value(pitchVerdict),
       onsetVerdict = Value(onsetVerdict),
       holdVerdict = Value(holdVerdict);
  static Insertable<SessionNote> custom({
    Expression<int>? sessionId,
    Expression<int>? noteId,
    Expression<int>? originalPitch,
    Expression<int>? presentedPitch,
    Expression<int>? playedPitch,
    Expression<String>? pitchVerdict,
    Expression<String>? onsetVerdict,
    Expression<String>? holdVerdict,
    Expression<int>? offsetMicros,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (sessionId != null) 'session_id': sessionId,
      if (noteId != null) 'note_id': noteId,
      if (originalPitch != null) 'original_pitch': originalPitch,
      if (presentedPitch != null) 'presented_pitch': presentedPitch,
      if (playedPitch != null) 'played_pitch': playedPitch,
      if (pitchVerdict != null) 'pitch_verdict': pitchVerdict,
      if (onsetVerdict != null) 'onset_verdict': onsetVerdict,
      if (holdVerdict != null) 'hold_verdict': holdVerdict,
      if (offsetMicros != null) 'offset_micros': offsetMicros,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SessionNotesCompanion copyWith({
    Value<int>? sessionId,
    Value<int>? noteId,
    Value<int>? originalPitch,
    Value<int>? presentedPitch,
    Value<int?>? playedPitch,
    Value<String>? pitchVerdict,
    Value<String>? onsetVerdict,
    Value<String>? holdVerdict,
    Value<int?>? offsetMicros,
    Value<int>? rowid,
  }) {
    return SessionNotesCompanion(
      sessionId: sessionId ?? this.sessionId,
      noteId: noteId ?? this.noteId,
      originalPitch: originalPitch ?? this.originalPitch,
      presentedPitch: presentedPitch ?? this.presentedPitch,
      playedPitch: playedPitch ?? this.playedPitch,
      pitchVerdict: pitchVerdict ?? this.pitchVerdict,
      onsetVerdict: onsetVerdict ?? this.onsetVerdict,
      holdVerdict: holdVerdict ?? this.holdVerdict,
      offsetMicros: offsetMicros ?? this.offsetMicros,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (sessionId.present) {
      map['session_id'] = Variable<int>(sessionId.value);
    }
    if (noteId.present) {
      map['note_id'] = Variable<int>(noteId.value);
    }
    if (originalPitch.present) {
      map['original_pitch'] = Variable<int>(originalPitch.value);
    }
    if (presentedPitch.present) {
      map['presented_pitch'] = Variable<int>(presentedPitch.value);
    }
    if (playedPitch.present) {
      map['played_pitch'] = Variable<int>(playedPitch.value);
    }
    if (pitchVerdict.present) {
      map['pitch_verdict'] = Variable<String>(pitchVerdict.value);
    }
    if (onsetVerdict.present) {
      map['onset_verdict'] = Variable<String>(onsetVerdict.value);
    }
    if (holdVerdict.present) {
      map['hold_verdict'] = Variable<String>(holdVerdict.value);
    }
    if (offsetMicros.present) {
      map['offset_micros'] = Variable<int>(offsetMicros.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SessionNotesCompanion(')
          ..write('sessionId: $sessionId, ')
          ..write('noteId: $noteId, ')
          ..write('originalPitch: $originalPitch, ')
          ..write('presentedPitch: $presentedPitch, ')
          ..write('playedPitch: $playedPitch, ')
          ..write('pitchVerdict: $pitchVerdict, ')
          ..write('onsetVerdict: $onsetVerdict, ')
          ..write('holdVerdict: $holdVerdict, ')
          ..write('offsetMicros: $offsetMicros, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SkillMasteryRowsTable extends SkillMasteryRows
    with TableInfo<$SkillMasteryRowsTable, SkillMasteryRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SkillMasteryRowsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _skillMeta = const VerificationMeta('skill');
  @override
  late final GeneratedColumn<String> skill = GeneratedColumn<String>(
    'skill',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _scoreMeta = const VerificationMeta('score');
  @override
  late final GeneratedColumn<double> score = GeneratedColumn<double>(
    'score',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [skill, score, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'skill_mastery';
  @override
  VerificationContext validateIntegrity(
    Insertable<SkillMasteryRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('skill')) {
      context.handle(
        _skillMeta,
        skill.isAcceptableOrUnknown(data['skill']!, _skillMeta),
      );
    } else if (isInserting) {
      context.missing(_skillMeta);
    }
    if (data.containsKey('score')) {
      context.handle(
        _scoreMeta,
        score.isAcceptableOrUnknown(data['score']!, _scoreMeta),
      );
    } else if (isInserting) {
      context.missing(_scoreMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {skill};
  @override
  SkillMasteryRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SkillMasteryRow(
      skill: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}skill'],
      )!,
      score: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}score'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $SkillMasteryRowsTable createAlias(String alias) {
    return $SkillMasteryRowsTable(attachedDatabase, alias);
  }
}

class SkillMasteryRow extends DataClass implements Insertable<SkillMasteryRow> {
  final String skill;
  final double score;
  final DateTime updatedAt;
  const SkillMasteryRow({
    required this.skill,
    required this.score,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['skill'] = Variable<String>(skill);
    map['score'] = Variable<double>(score);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  SkillMasteryRowsCompanion toCompanion(bool nullToAbsent) {
    return SkillMasteryRowsCompanion(
      skill: Value(skill),
      score: Value(score),
      updatedAt: Value(updatedAt),
    );
  }

  factory SkillMasteryRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SkillMasteryRow(
      skill: serializer.fromJson<String>(json['skill']),
      score: serializer.fromJson<double>(json['score']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'skill': serializer.toJson<String>(skill),
      'score': serializer.toJson<double>(score),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  SkillMasteryRow copyWith({
    String? skill,
    double? score,
    DateTime? updatedAt,
  }) => SkillMasteryRow(
    skill: skill ?? this.skill,
    score: score ?? this.score,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  SkillMasteryRow copyWithCompanion(SkillMasteryRowsCompanion data) {
    return SkillMasteryRow(
      skill: data.skill.present ? data.skill.value : this.skill,
      score: data.score.present ? data.score.value : this.score,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SkillMasteryRow(')
          ..write('skill: $skill, ')
          ..write('score: $score, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(skill, score, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SkillMasteryRow &&
          other.skill == this.skill &&
          other.score == this.score &&
          other.updatedAt == this.updatedAt);
}

class SkillMasteryRowsCompanion extends UpdateCompanion<SkillMasteryRow> {
  final Value<String> skill;
  final Value<double> score;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const SkillMasteryRowsCompanion({
    this.skill = const Value.absent(),
    this.score = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SkillMasteryRowsCompanion.insert({
    required String skill,
    required double score,
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : skill = Value(skill),
       score = Value(score),
       updatedAt = Value(updatedAt);
  static Insertable<SkillMasteryRow> custom({
    Expression<String>? skill,
    Expression<double>? score,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (skill != null) 'skill': skill,
      if (score != null) 'score': score,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SkillMasteryRowsCompanion copyWith({
    Value<String>? skill,
    Value<double>? score,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return SkillMasteryRowsCompanion(
      skill: skill ?? this.skill,
      score: score ?? this.score,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (skill.present) {
      map['skill'] = Variable<String>(skill.value);
    }
    if (score.present) {
      map['score'] = Variable<double>(score.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SkillMasteryRowsCompanion(')
          ..write('skill: $skill, ')
          ..write('score: $score, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SoundSourcesTable extends SoundSources
    with TableInfo<$SoundSourcesTable, SoundSourceRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SoundSourcesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pathMeta = const VerificationMeta('path');
  @override
  late final GeneratedColumn<String> path = GeneratedColumn<String>(
    'path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _selectedMeta = const VerificationMeta(
    'selected',
  );
  @override
  late final GeneratedColumn<bool> selected = GeneratedColumn<bool>(
    'selected',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("selected" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _importedAtMeta = const VerificationMeta(
    'importedAt',
  );
  @override
  late final GeneratedColumn<DateTime> importedAt = GeneratedColumn<DateTime>(
    'imported_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    kind,
    path,
    selected,
    importedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sound_sources';
  @override
  VerificationContext validateIntegrity(
    Insertable<SoundSourceRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('path')) {
      context.handle(
        _pathMeta,
        path.isAcceptableOrUnknown(data['path']!, _pathMeta),
      );
    } else if (isInserting) {
      context.missing(_pathMeta);
    }
    if (data.containsKey('selected')) {
      context.handle(
        _selectedMeta,
        selected.isAcceptableOrUnknown(data['selected']!, _selectedMeta),
      );
    }
    if (data.containsKey('imported_at')) {
      context.handle(
        _importedAtMeta,
        importedAt.isAcceptableOrUnknown(data['imported_at']!, _importedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_importedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SoundSourceRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SoundSourceRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      path: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}path'],
      )!,
      selected: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}selected'],
      )!,
      importedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}imported_at'],
      )!,
    );
  }

  @override
  $SoundSourcesTable createAlias(String alias) {
    return $SoundSourcesTable(attachedDatabase, alias);
  }
}

class SoundSourceRow extends DataClass implements Insertable<SoundSourceRow> {
  final String id;
  final String name;
  final String kind;
  final String path;
  final bool selected;
  final DateTime importedAt;
  const SoundSourceRow({
    required this.id,
    required this.name,
    required this.kind,
    required this.path,
    required this.selected,
    required this.importedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    map['kind'] = Variable<String>(kind);
    map['path'] = Variable<String>(path);
    map['selected'] = Variable<bool>(selected);
    map['imported_at'] = Variable<DateTime>(importedAt);
    return map;
  }

  SoundSourcesCompanion toCompanion(bool nullToAbsent) {
    return SoundSourcesCompanion(
      id: Value(id),
      name: Value(name),
      kind: Value(kind),
      path: Value(path),
      selected: Value(selected),
      importedAt: Value(importedAt),
    );
  }

  factory SoundSourceRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SoundSourceRow(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      kind: serializer.fromJson<String>(json['kind']),
      path: serializer.fromJson<String>(json['path']),
      selected: serializer.fromJson<bool>(json['selected']),
      importedAt: serializer.fromJson<DateTime>(json['importedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'kind': serializer.toJson<String>(kind),
      'path': serializer.toJson<String>(path),
      'selected': serializer.toJson<bool>(selected),
      'importedAt': serializer.toJson<DateTime>(importedAt),
    };
  }

  SoundSourceRow copyWith({
    String? id,
    String? name,
    String? kind,
    String? path,
    bool? selected,
    DateTime? importedAt,
  }) => SoundSourceRow(
    id: id ?? this.id,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    path: path ?? this.path,
    selected: selected ?? this.selected,
    importedAt: importedAt ?? this.importedAt,
  );
  SoundSourceRow copyWithCompanion(SoundSourcesCompanion data) {
    return SoundSourceRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      kind: data.kind.present ? data.kind.value : this.kind,
      path: data.path.present ? data.path.value : this.path,
      selected: data.selected.present ? data.selected.value : this.selected,
      importedAt: data.importedAt.present
          ? data.importedAt.value
          : this.importedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SoundSourceRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('kind: $kind, ')
          ..write('path: $path, ')
          ..write('selected: $selected, ')
          ..write('importedAt: $importedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name, kind, path, selected, importedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SoundSourceRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.kind == this.kind &&
          other.path == this.path &&
          other.selected == this.selected &&
          other.importedAt == this.importedAt);
}

class SoundSourcesCompanion extends UpdateCompanion<SoundSourceRow> {
  final Value<String> id;
  final Value<String> name;
  final Value<String> kind;
  final Value<String> path;
  final Value<bool> selected;
  final Value<DateTime> importedAt;
  final Value<int> rowid;
  const SoundSourcesCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.kind = const Value.absent(),
    this.path = const Value.absent(),
    this.selected = const Value.absent(),
    this.importedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SoundSourcesCompanion.insert({
    required String id,
    required String name,
    required String kind,
    required String path,
    this.selected = const Value.absent(),
    required DateTime importedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       kind = Value(kind),
       path = Value(path),
       importedAt = Value(importedAt);
  static Insertable<SoundSourceRow> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? kind,
    Expression<String>? path,
    Expression<bool>? selected,
    Expression<DateTime>? importedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (kind != null) 'kind': kind,
      if (path != null) 'path': path,
      if (selected != null) 'selected': selected,
      if (importedAt != null) 'imported_at': importedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SoundSourcesCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String>? kind,
    Value<String>? path,
    Value<bool>? selected,
    Value<DateTime>? importedAt,
    Value<int>? rowid,
  }) {
    return SoundSourcesCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      kind: kind ?? this.kind,
      path: path ?? this.path,
      selected: selected ?? this.selected,
      importedAt: importedAt ?? this.importedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (path.present) {
      map['path'] = Variable<String>(path.value);
    }
    if (selected.present) {
      map['selected'] = Variable<bool>(selected.value);
    }
    if (importedAt.present) {
      map['imported_at'] = Variable<DateTime>(importedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SoundSourcesCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('kind: $kind, ')
          ..write('path: $path, ')
          ..write('selected: $selected, ')
          ..write('importedAt: $importedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $KeyLightProfileRowsTable extends KeyLightProfileRows
    with TableInfo<$KeyLightProfileRowsTable, KeyLightProfileRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $KeyLightProfileRowsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _jsonMeta = const VerificationMeta('json');
  @override
  late final GeneratedColumn<String> json = GeneratedColumn<String>(
    'json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, json];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'key_light_profiles';
  @override
  VerificationContext validateIntegrity(
    Insertable<KeyLightProfileRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('json')) {
      context.handle(
        _jsonMeta,
        json.isAcceptableOrUnknown(data['json']!, _jsonMeta),
      );
    } else if (isInserting) {
      context.missing(_jsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  KeyLightProfileRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return KeyLightProfileRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      json: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}json'],
      )!,
    );
  }

  @override
  $KeyLightProfileRowsTable createAlias(String alias) {
    return $KeyLightProfileRowsTable(attachedDatabase, alias);
  }
}

class KeyLightProfileRow extends DataClass
    implements Insertable<KeyLightProfileRow> {
  final int id;
  final String json;
  const KeyLightProfileRow({required this.id, required this.json});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['json'] = Variable<String>(json);
    return map;
  }

  KeyLightProfileRowsCompanion toCompanion(bool nullToAbsent) {
    return KeyLightProfileRowsCompanion(id: Value(id), json: Value(json));
  }

  factory KeyLightProfileRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return KeyLightProfileRow(
      id: serializer.fromJson<int>(json['id']),
      json: serializer.fromJson<String>(json['json']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'json': serializer.toJson<String>(json),
    };
  }

  KeyLightProfileRow copyWith({int? id, String? json}) =>
      KeyLightProfileRow(id: id ?? this.id, json: json ?? this.json);
  KeyLightProfileRow copyWithCompanion(KeyLightProfileRowsCompanion data) {
    return KeyLightProfileRow(
      id: data.id.present ? data.id.value : this.id,
      json: data.json.present ? data.json.value : this.json,
    );
  }

  @override
  String toString() {
    return (StringBuffer('KeyLightProfileRow(')
          ..write('id: $id, ')
          ..write('json: $json')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, json);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is KeyLightProfileRow &&
          other.id == this.id &&
          other.json == this.json);
}

class KeyLightProfileRowsCompanion extends UpdateCompanion<KeyLightProfileRow> {
  final Value<int> id;
  final Value<String> json;
  const KeyLightProfileRowsCompanion({
    this.id = const Value.absent(),
    this.json = const Value.absent(),
  });
  KeyLightProfileRowsCompanion.insert({
    this.id = const Value.absent(),
    required String json,
  }) : json = Value(json);
  static Insertable<KeyLightProfileRow> custom({
    Expression<int>? id,
    Expression<String>? json,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (json != null) 'json': json,
    });
  }

  KeyLightProfileRowsCompanion copyWith({Value<int>? id, Value<String>? json}) {
    return KeyLightProfileRowsCompanion(
      id: id ?? this.id,
      json: json ?? this.json,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (json.present) {
      map['json'] = Variable<String>(json.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('KeyLightProfileRowsCompanion(')
          ..write('id: $id, ')
          ..write('json: $json')
          ..write(')'))
        .toString();
  }
}

class $SettingsTable extends Settings with TableInfo<$SettingsTable, Setting> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SettingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'settings';
  @override
  VerificationContext validateIntegrity(
    Insertable<Setting> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  Setting map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Setting(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
    );
  }

  @override
  $SettingsTable createAlias(String alias) {
    return $SettingsTable(attachedDatabase, alias);
  }
}

class Setting extends DataClass implements Insertable<Setting> {
  final String key;
  final String value;
  const Setting({required this.key, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    return map;
  }

  SettingsCompanion toCompanion(bool nullToAbsent) {
    return SettingsCompanion(key: Value(key), value: Value(value));
  }

  factory Setting.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Setting(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
    };
  }

  Setting copyWith({String? key, String? value}) =>
      Setting(key: key ?? this.key, value: value ?? this.value);
  Setting copyWithCompanion(SettingsCompanion data) {
    return Setting(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Setting(')
          ..write('key: $key, ')
          ..write('value: $value')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Setting && other.key == this.key && other.value == this.value);
}

class SettingsCompanion extends UpdateCompanion<Setting> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> rowid;
  const SettingsCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SettingsCompanion.insert({
    required String key,
    required String value,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value);
  static Insertable<Setting> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SettingsCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? rowid,
  }) {
    return SettingsCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SettingsCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $PiecesTable pieces = $PiecesTable(this);
  late final $PiecePartsTable pieceParts = $PiecePartsTable(this);
  late final $SessionConfigsTable sessionConfigs = $SessionConfigsTable(this);
  late final $InstrumentProfilesTable instrumentProfiles =
      $InstrumentProfilesTable(this);
  late final $DeviceLatenciesTable deviceLatencies = $DeviceLatenciesTable(
    this,
  );
  late final $SessionsTable sessions = $SessionsTable(this);
  late final $SessionNotesTable sessionNotes = $SessionNotesTable(this);
  late final $SkillMasteryRowsTable skillMasteryRows = $SkillMasteryRowsTable(
    this,
  );
  late final $SoundSourcesTable soundSources = $SoundSourcesTable(this);
  late final $KeyLightProfileRowsTable keyLightProfileRows =
      $KeyLightProfileRowsTable(this);
  late final $SettingsTable settings = $SettingsTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    pieces,
    pieceParts,
    sessionConfigs,
    instrumentProfiles,
    deviceLatencies,
    sessions,
    sessionNotes,
    skillMasteryRows,
    soundSources,
    keyLightProfileRows,
    settings,
  ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules([
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'pieces',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('piece_parts', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'sessions',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('session_notes', kind: UpdateKind.delete)],
    ),
  ]);
}

typedef $$PiecesTableCreateCompanionBuilder = PiecesCompanion Function({
  required String id,
  required String title,
  Value<String> composer,
  required String sourceFormat,
  required String originalPath,
  Value<String?> cachePath,
  Value<int> cacheSchema,
  Value<bool> builtIn,
  Value<int?> level,
  required DateTime importedAt,
  Value<int> rowid,
});
typedef $$PiecesTableUpdateCompanionBuilder = PiecesCompanion Function({
  Value<String> id,
  Value<String> title,
  Value<String> composer,
  Value<String> sourceFormat,
  Value<String> originalPath,
  Value<String?> cachePath,
  Value<int> cacheSchema,
  Value<bool> builtIn,
  Value<int?> level,
  Value<DateTime> importedAt,
  Value<int> rowid,
});

final class $$PiecesTableReferences
    extends BaseReferences<_$AppDatabase, $PiecesTable, Piece> {
  $$PiecesTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$PiecePartsTable, List<PiecePart>>
  _piecePartsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.pieceParts,
    aliasName: 'pieces__id__piece_parts__piece_id',
  );

  $$PiecePartsTableProcessedTableManager get piecePartsRefs {
    final manager = $$PiecePartsTableTableManager(
      $_db,
      $_db.pieceParts,
    ).filter((f) => f.pieceId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_piecePartsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$PiecesTableFilterComposer
    extends Composer<_$AppDatabase, $PiecesTable> {
  $$PiecesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get composer => $composableBuilder(
    column: $table.composer,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceFormat => $composableBuilder(
    column: $table.sourceFormat,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originalPath => $composableBuilder(
    column: $table.originalPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get cachePath => $composableBuilder(
    column: $table.cachePath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get cacheSchema => $composableBuilder(
    column: $table.cacheSchema,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get builtIn => $composableBuilder(
    column: $table.builtIn,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get level => $composableBuilder(
    column: $table.level,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get importedAt => $composableBuilder(
    column: $table.importedAt,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> piecePartsRefs(
    Expression<bool> Function($$PiecePartsTableFilterComposer f) f,
  ) {
    final $$PiecePartsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.pieceParts,
      getReferencedColumn: (t) => t.pieceId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PiecePartsTableFilterComposer(
            $db: $db,
            $table: $db.pieceParts,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$PiecesTableOrderingComposer
    extends Composer<_$AppDatabase, $PiecesTable> {
  $$PiecesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get composer => $composableBuilder(
    column: $table.composer,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceFormat => $composableBuilder(
    column: $table.sourceFormat,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originalPath => $composableBuilder(
    column: $table.originalPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get cachePath => $composableBuilder(
    column: $table.cachePath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get cacheSchema => $composableBuilder(
    column: $table.cacheSchema,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get builtIn => $composableBuilder(
    column: $table.builtIn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get level => $composableBuilder(
    column: $table.level,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get importedAt => $composableBuilder(
    column: $table.importedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PiecesTableAnnotationComposer
    extends Composer<_$AppDatabase, $PiecesTable> {
  $$PiecesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get composer =>
      $composableBuilder(column: $table.composer, builder: (column) => column);

  GeneratedColumn<String> get sourceFormat => $composableBuilder(
    column: $table.sourceFormat,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originalPath => $composableBuilder(
    column: $table.originalPath,
    builder: (column) => column,
  );

  GeneratedColumn<String> get cachePath =>
      $composableBuilder(column: $table.cachePath, builder: (column) => column);

  GeneratedColumn<int> get cacheSchema => $composableBuilder(
    column: $table.cacheSchema,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get builtIn =>
      $composableBuilder(column: $table.builtIn, builder: (column) => column);

  GeneratedColumn<int> get level =>
      $composableBuilder(column: $table.level, builder: (column) => column);

  GeneratedColumn<DateTime> get importedAt => $composableBuilder(
    column: $table.importedAt,
    builder: (column) => column,
  );

  Expression<T> piecePartsRefs<T extends Object>(
    Expression<T> Function($$PiecePartsTableAnnotationComposer a) f,
  ) {
    final $$PiecePartsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.pieceParts,
      getReferencedColumn: (t) => t.pieceId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PiecePartsTableAnnotationComposer(
            $db: $db,
            $table: $db.pieceParts,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$PiecesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PiecesTable,
          Piece,
          $$PiecesTableFilterComposer,
          $$PiecesTableOrderingComposer,
          $$PiecesTableAnnotationComposer,
          $$PiecesTableCreateCompanionBuilder,
          $$PiecesTableUpdateCompanionBuilder,
          (Piece, $$PiecesTableReferences),
          Piece,
          PrefetchHooks Function({bool piecePartsRefs})
        > {
  $$PiecesTableTableManager(_$AppDatabase db, $PiecesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PiecesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PiecesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PiecesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> composer = const Value.absent(),
                Value<String> sourceFormat = const Value.absent(),
                Value<String> originalPath = const Value.absent(),
                Value<String?> cachePath = const Value.absent(),
                Value<int> cacheSchema = const Value.absent(),
                Value<bool> builtIn = const Value.absent(),
                Value<int?> level = const Value.absent(),
                Value<DateTime> importedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PiecesCompanion(
                id: id,
                title: title,
                composer: composer,
                sourceFormat: sourceFormat,
                originalPath: originalPath,
                cachePath: cachePath,
                cacheSchema: cacheSchema,
                builtIn: builtIn,
                level: level,
                importedAt: importedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String title,
                Value<String> composer = const Value.absent(),
                required String sourceFormat,
                required String originalPath,
                Value<String?> cachePath = const Value.absent(),
                Value<int> cacheSchema = const Value.absent(),
                Value<bool> builtIn = const Value.absent(),
                Value<int?> level = const Value.absent(),
                required DateTime importedAt,
                Value<int> rowid = const Value.absent(),
              }) => PiecesCompanion.insert(
                id: id,
                title: title,
                composer: composer,
                sourceFormat: sourceFormat,
                originalPath: originalPath,
                cachePath: cachePath,
                cacheSchema: cacheSchema,
                builtIn: builtIn,
                level: level,
                importedAt: importedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PiecesTable, Piece>(table),
                  $$PiecesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({piecePartsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [if (piecePartsRefs) db.pieceParts],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (piecePartsRefs)
                    await $_getPrefetchedDataByColumns<
                      Piece,
                      $PiecesTable,
                      PiecePart,
                      $PiecePartsTable
                    >(
                      currentTable: table,
                      referencedTable: $$PiecesTableReferences
                          ._piecePartsRefsTable(db),
                      managerFromTypedResult: (p0) =>
                          $$PiecesTableReferences(db, table, p0).piecePartsRefs,
                      currentColumn: 'id',
                      referencedColumn: 'piece_id',
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$PiecesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PiecesTable,
      Piece,
      $$PiecesTableFilterComposer,
      $$PiecesTableOrderingComposer,
      $$PiecesTableAnnotationComposer,
      $$PiecesTableCreateCompanionBuilder,
      $$PiecesTableUpdateCompanionBuilder,
      (Piece, $$PiecesTableReferences),
      Piece,
      PrefetchHooks Function({bool piecePartsRefs})
    >;
typedef $$PiecePartsTableCreateCompanionBuilder = PiecePartsCompanion Function({
  required String pieceId,
  required String partId,
  required String name,
  required String mode,
  Value<String?> staffRoles,
  Value<int> rowid,
});
typedef $$PiecePartsTableUpdateCompanionBuilder = PiecePartsCompanion Function({
  Value<String> pieceId,
  Value<String> partId,
  Value<String> name,
  Value<String> mode,
  Value<String?> staffRoles,
  Value<int> rowid,
});

final class $$PiecePartsTableReferences
    extends BaseReferences<_$AppDatabase, $PiecePartsTable, PiecePart> {
  $$PiecePartsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $PiecesTable _pieceIdTable(_$AppDatabase db) =>
      db.pieces.createAlias('piece_parts__piece_id__pieces__id');

  $$PiecesTableProcessedTableManager get pieceId {
    final $_column = $_itemColumn<String>('piece_id')!;

    final manager = $$PiecesTableTableManager(
      $_db,
      $_db.pieces,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_pieceIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$PiecePartsTableFilterComposer
    extends Composer<_$AppDatabase, $PiecePartsTable> {
  $$PiecePartsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get partId => $composableBuilder(
    column: $table.partId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get staffRoles => $composableBuilder(
    column: $table.staffRoles,
    builder: (column) => ColumnFilters(column),
  );

  $$PiecesTableFilterComposer get pieceId {
    final $$PiecesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.pieceId,
      referencedTable: $db.pieces,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PiecesTableFilterComposer(
            $db: $db,
            $table: $db.pieces,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PiecePartsTableOrderingComposer
    extends Composer<_$AppDatabase, $PiecePartsTable> {
  $$PiecePartsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get partId => $composableBuilder(
    column: $table.partId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get staffRoles => $composableBuilder(
    column: $table.staffRoles,
    builder: (column) => ColumnOrderings(column),
  );

  $$PiecesTableOrderingComposer get pieceId {
    final $$PiecesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.pieceId,
      referencedTable: $db.pieces,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PiecesTableOrderingComposer(
            $db: $db,
            $table: $db.pieces,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PiecePartsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PiecePartsTable> {
  $$PiecePartsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get partId =>
      $composableBuilder(column: $table.partId, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get mode =>
      $composableBuilder(column: $table.mode, builder: (column) => column);

  GeneratedColumn<String> get staffRoles => $composableBuilder(
    column: $table.staffRoles,
    builder: (column) => column,
  );

  $$PiecesTableAnnotationComposer get pieceId {
    final $$PiecesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.pieceId,
      referencedTable: $db.pieces,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PiecesTableAnnotationComposer(
            $db: $db,
            $table: $db.pieces,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PiecePartsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PiecePartsTable,
          PiecePart,
          $$PiecePartsTableFilterComposer,
          $$PiecePartsTableOrderingComposer,
          $$PiecePartsTableAnnotationComposer,
          $$PiecePartsTableCreateCompanionBuilder,
          $$PiecePartsTableUpdateCompanionBuilder,
          (PiecePart, $$PiecePartsTableReferences),
          PiecePart,
          PrefetchHooks Function({bool pieceId})
        > {
  $$PiecePartsTableTableManager(_$AppDatabase db, $PiecePartsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PiecePartsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PiecePartsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PiecePartsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> pieceId = const Value.absent(),
                Value<String> partId = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> mode = const Value.absent(),
                Value<String?> staffRoles = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PiecePartsCompanion(
                pieceId: pieceId,
                partId: partId,
                name: name,
                mode: mode,
                staffRoles: staffRoles,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String pieceId,
                required String partId,
                required String name,
                required String mode,
                Value<String?> staffRoles = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PiecePartsCompanion.insert(
                pieceId: pieceId,
                partId: partId,
                name: name,
                mode: mode,
                staffRoles: staffRoles,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PiecePartsTable, PiecePart>(table),
                  $$PiecePartsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({pieceId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (pieceId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.pieceId,
                        referencedTable: $$PiecePartsTableReferences
                            ._pieceIdTable(db),
                        referencedColumn: $$PiecePartsTableReferences
                            ._pieceIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$PiecePartsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PiecePartsTable,
      PiecePart,
      $$PiecePartsTableFilterComposer,
      $$PiecePartsTableOrderingComposer,
      $$PiecePartsTableAnnotationComposer,
      $$PiecePartsTableCreateCompanionBuilder,
      $$PiecePartsTableUpdateCompanionBuilder,
      (PiecePart, $$PiecePartsTableReferences),
      PiecePart,
      PrefetchHooks Function({bool pieceId})
    >;
typedef $$SessionConfigsTableCreateCompanionBuilder =
    SessionConfigsCompanion Function({
      Value<int> id,
      Value<String?> name,
      Value<String?> pieceId,
      required String configJson,
      required DateTime updatedAt,
    });
typedef $$SessionConfigsTableUpdateCompanionBuilder =
    SessionConfigsCompanion Function({
      Value<int> id,
      Value<String?> name,
      Value<String?> pieceId,
      Value<String> configJson,
      Value<DateTime> updatedAt,
    });

class $$SessionConfigsTableFilterComposer
    extends Composer<_$AppDatabase, $SessionConfigsTable> {
  $$SessionConfigsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pieceId => $composableBuilder(
    column: $table.pieceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get configJson => $composableBuilder(
    column: $table.configJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SessionConfigsTableOrderingComposer
    extends Composer<_$AppDatabase, $SessionConfigsTable> {
  $$SessionConfigsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pieceId => $composableBuilder(
    column: $table.pieceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get configJson => $composableBuilder(
    column: $table.configJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SessionConfigsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SessionConfigsTable> {
  $$SessionConfigsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get pieceId =>
      $composableBuilder(column: $table.pieceId, builder: (column) => column);

  GeneratedColumn<String> get configJson => $composableBuilder(
    column: $table.configJson,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$SessionConfigsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SessionConfigsTable,
          SessionConfigRow,
          $$SessionConfigsTableFilterComposer,
          $$SessionConfigsTableOrderingComposer,
          $$SessionConfigsTableAnnotationComposer,
          $$SessionConfigsTableCreateCompanionBuilder,
          $$SessionConfigsTableUpdateCompanionBuilder,
          (
            SessionConfigRow,
            BaseReferences<
              _$AppDatabase,
              $SessionConfigsTable,
              SessionConfigRow
            >,
          ),
          SessionConfigRow,
          PrefetchHooks Function()
        > {
  $$SessionConfigsTableTableManager(
    _$AppDatabase db,
    $SessionConfigsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SessionConfigsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SessionConfigsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SessionConfigsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String?> name = const Value.absent(),
                Value<String?> pieceId = const Value.absent(),
                Value<String> configJson = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
              }) => SessionConfigsCompanion(
                id: id,
                name: name,
                pieceId: pieceId,
                configJson: configJson,
                updatedAt: updatedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String?> name = const Value.absent(),
                Value<String?> pieceId = const Value.absent(),
                required String configJson,
                required DateTime updatedAt,
              }) => SessionConfigsCompanion.insert(
                id: id,
                name: name,
                pieceId: pieceId,
                configJson: configJson,
                updatedAt: updatedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SessionConfigsTable, SessionConfigRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $SessionConfigsTable,
                    SessionConfigRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SessionConfigsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SessionConfigsTable,
      SessionConfigRow,
      $$SessionConfigsTableFilterComposer,
      $$SessionConfigsTableOrderingComposer,
      $$SessionConfigsTableAnnotationComposer,
      $$SessionConfigsTableCreateCompanionBuilder,
      $$SessionConfigsTableUpdateCompanionBuilder,
      (
        SessionConfigRow,
        BaseReferences<_$AppDatabase, $SessionConfigsTable, SessionConfigRow>,
      ),
      SessionConfigRow,
      PrefetchHooks Function()
    >;
typedef $$InstrumentProfilesTableCreateCompanionBuilder =
    InstrumentProfilesCompanion Function({
      required String deviceKey,
      required String json,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$InstrumentProfilesTableUpdateCompanionBuilder =
    InstrumentProfilesCompanion Function({
      Value<String> deviceKey,
      Value<String> json,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$InstrumentProfilesTableFilterComposer
    extends Composer<_$AppDatabase, $InstrumentProfilesTable> {
  $$InstrumentProfilesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get deviceKey => $composableBuilder(
    column: $table.deviceKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$InstrumentProfilesTableOrderingComposer
    extends Composer<_$AppDatabase, $InstrumentProfilesTable> {
  $$InstrumentProfilesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get deviceKey => $composableBuilder(
    column: $table.deviceKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$InstrumentProfilesTableAnnotationComposer
    extends Composer<_$AppDatabase, $InstrumentProfilesTable> {
  $$InstrumentProfilesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get deviceKey =>
      $composableBuilder(column: $table.deviceKey, builder: (column) => column);

  GeneratedColumn<String> get json =>
      $composableBuilder(column: $table.json, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$InstrumentProfilesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $InstrumentProfilesTable,
          InstrumentProfileRow,
          $$InstrumentProfilesTableFilterComposer,
          $$InstrumentProfilesTableOrderingComposer,
          $$InstrumentProfilesTableAnnotationComposer,
          $$InstrumentProfilesTableCreateCompanionBuilder,
          $$InstrumentProfilesTableUpdateCompanionBuilder,
          (
            InstrumentProfileRow,
            BaseReferences<
              _$AppDatabase,
              $InstrumentProfilesTable,
              InstrumentProfileRow
            >,
          ),
          InstrumentProfileRow,
          PrefetchHooks Function()
        > {
  $$InstrumentProfilesTableTableManager(
    _$AppDatabase db,
    $InstrumentProfilesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$InstrumentProfilesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$InstrumentProfilesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$InstrumentProfilesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> deviceKey = const Value.absent(),
                Value<String> json = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => InstrumentProfilesCompanion(
                deviceKey: deviceKey,
                json: json,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String deviceKey,
                required String json,
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => InstrumentProfilesCompanion.insert(
                deviceKey: deviceKey,
                json: json,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$InstrumentProfilesTable, InstrumentProfileRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $InstrumentProfilesTable,
                    InstrumentProfileRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$InstrumentProfilesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $InstrumentProfilesTable,
      InstrumentProfileRow,
      $$InstrumentProfilesTableFilterComposer,
      $$InstrumentProfilesTableOrderingComposer,
      $$InstrumentProfilesTableAnnotationComposer,
      $$InstrumentProfilesTableCreateCompanionBuilder,
      $$InstrumentProfilesTableUpdateCompanionBuilder,
      (
        InstrumentProfileRow,
        BaseReferences<
          _$AppDatabase,
          $InstrumentProfilesTable,
          InstrumentProfileRow
        >,
      ),
      InstrumentProfileRow,
      PrefetchHooks Function()
    >;
typedef $$DeviceLatenciesTableCreateCompanionBuilder =
    DeviceLatenciesCompanion Function({
      required String deviceKey,
      required String direction,
      required int micros,
      Value<int> rowid,
    });
typedef $$DeviceLatenciesTableUpdateCompanionBuilder =
    DeviceLatenciesCompanion Function({
      Value<String> deviceKey,
      Value<String> direction,
      Value<int> micros,
      Value<int> rowid,
    });

class $$DeviceLatenciesTableFilterComposer
    extends Composer<_$AppDatabase, $DeviceLatenciesTable> {
  $$DeviceLatenciesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get deviceKey => $composableBuilder(
    column: $table.deviceKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get micros => $composableBuilder(
    column: $table.micros,
    builder: (column) => ColumnFilters(column),
  );
}

class $$DeviceLatenciesTableOrderingComposer
    extends Composer<_$AppDatabase, $DeviceLatenciesTable> {
  $$DeviceLatenciesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get deviceKey => $composableBuilder(
    column: $table.deviceKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get micros => $composableBuilder(
    column: $table.micros,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$DeviceLatenciesTableAnnotationComposer
    extends Composer<_$AppDatabase, $DeviceLatenciesTable> {
  $$DeviceLatenciesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get deviceKey =>
      $composableBuilder(column: $table.deviceKey, builder: (column) => column);

  GeneratedColumn<String> get direction =>
      $composableBuilder(column: $table.direction, builder: (column) => column);

  GeneratedColumn<int> get micros =>
      $composableBuilder(column: $table.micros, builder: (column) => column);
}

class $$DeviceLatenciesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $DeviceLatenciesTable,
          DeviceLatency,
          $$DeviceLatenciesTableFilterComposer,
          $$DeviceLatenciesTableOrderingComposer,
          $$DeviceLatenciesTableAnnotationComposer,
          $$DeviceLatenciesTableCreateCompanionBuilder,
          $$DeviceLatenciesTableUpdateCompanionBuilder,
          (
            DeviceLatency,
            BaseReferences<_$AppDatabase, $DeviceLatenciesTable, DeviceLatency>,
          ),
          DeviceLatency,
          PrefetchHooks Function()
        > {
  $$DeviceLatenciesTableTableManager(
    _$AppDatabase db,
    $DeviceLatenciesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DeviceLatenciesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DeviceLatenciesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DeviceLatenciesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> deviceKey = const Value.absent(),
                Value<String> direction = const Value.absent(),
                Value<int> micros = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DeviceLatenciesCompanion(
                deviceKey: deviceKey,
                direction: direction,
                micros: micros,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String deviceKey,
                required String direction,
                required int micros,
                Value<int> rowid = const Value.absent(),
              }) => DeviceLatenciesCompanion.insert(
                deviceKey: deviceKey,
                direction: direction,
                micros: micros,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DeviceLatenciesTable, DeviceLatency>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $DeviceLatenciesTable,
                    DeviceLatency
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$DeviceLatenciesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $DeviceLatenciesTable,
      DeviceLatency,
      $$DeviceLatenciesTableFilterComposer,
      $$DeviceLatenciesTableOrderingComposer,
      $$DeviceLatenciesTableAnnotationComposer,
      $$DeviceLatenciesTableCreateCompanionBuilder,
      $$DeviceLatenciesTableUpdateCompanionBuilder,
      (
        DeviceLatency,
        BaseReferences<_$AppDatabase, $DeviceLatenciesTable, DeviceLatency>,
      ),
      DeviceLatency,
      PrefetchHooks Function()
    >;
typedef $$SessionsTableCreateCompanionBuilder = SessionsCompanion Function({
  Value<int> id,
  Value<String?> pieceId,
  Value<String?> lessonId,
  Value<int?> stepIndex,
  required String mode,
  required double tempoScale,
  required DateTime startedAt,
  required int durationMs,
  required double accuracy,
  required int stars,
  required int extras,
});
typedef $$SessionsTableUpdateCompanionBuilder = SessionsCompanion Function({
  Value<int> id,
  Value<String?> pieceId,
  Value<String?> lessonId,
  Value<int?> stepIndex,
  Value<String> mode,
  Value<double> tempoScale,
  Value<DateTime> startedAt,
  Value<int> durationMs,
  Value<double> accuracy,
  Value<int> stars,
  Value<int> extras,
});

final class $$SessionsTableReferences
    extends BaseReferences<_$AppDatabase, $SessionsTable, Session> {
  $$SessionsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$SessionNotesTable, List<SessionNote>>
  _sessionNotesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.sessionNotes,
    aliasName: 'sessions__id__session_notes__session_id',
  );

  $$SessionNotesTableProcessedTableManager get sessionNotesRefs {
    final manager = $$SessionNotesTableTableManager(
      $_db,
      $_db.sessionNotes,
    ).filter((f) => f.sessionId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_sessionNotesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$SessionsTableFilterComposer
    extends Composer<_$AppDatabase, $SessionsTable> {
  $$SessionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pieceId => $composableBuilder(
    column: $table.pieceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lessonId => $composableBuilder(
    column: $table.lessonId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get stepIndex => $composableBuilder(
    column: $table.stepIndex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get tempoScale => $composableBuilder(
    column: $table.tempoScale,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get startedAt => $composableBuilder(
    column: $table.startedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get accuracy => $composableBuilder(
    column: $table.accuracy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get stars => $composableBuilder(
    column: $table.stars,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get extras => $composableBuilder(
    column: $table.extras,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> sessionNotesRefs(
    Expression<bool> Function($$SessionNotesTableFilterComposer f) f,
  ) {
    final $$SessionNotesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.sessionNotes,
      getReferencedColumn: (t) => t.sessionId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SessionNotesTableFilterComposer(
            $db: $db,
            $table: $db.sessionNotes,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$SessionsTableOrderingComposer
    extends Composer<_$AppDatabase, $SessionsTable> {
  $$SessionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pieceId => $composableBuilder(
    column: $table.pieceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lessonId => $composableBuilder(
    column: $table.lessonId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get stepIndex => $composableBuilder(
    column: $table.stepIndex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get tempoScale => $composableBuilder(
    column: $table.tempoScale,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get startedAt => $composableBuilder(
    column: $table.startedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get accuracy => $composableBuilder(
    column: $table.accuracy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get stars => $composableBuilder(
    column: $table.stars,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get extras => $composableBuilder(
    column: $table.extras,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SessionsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SessionsTable> {
  $$SessionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get pieceId =>
      $composableBuilder(column: $table.pieceId, builder: (column) => column);

  GeneratedColumn<String> get lessonId =>
      $composableBuilder(column: $table.lessonId, builder: (column) => column);

  GeneratedColumn<int> get stepIndex =>
      $composableBuilder(column: $table.stepIndex, builder: (column) => column);

  GeneratedColumn<String> get mode =>
      $composableBuilder(column: $table.mode, builder: (column) => column);

  GeneratedColumn<double> get tempoScale => $composableBuilder(
    column: $table.tempoScale,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get startedAt =>
      $composableBuilder(column: $table.startedAt, builder: (column) => column);

  GeneratedColumn<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => column,
  );

  GeneratedColumn<double> get accuracy =>
      $composableBuilder(column: $table.accuracy, builder: (column) => column);

  GeneratedColumn<int> get stars =>
      $composableBuilder(column: $table.stars, builder: (column) => column);

  GeneratedColumn<int> get extras =>
      $composableBuilder(column: $table.extras, builder: (column) => column);

  Expression<T> sessionNotesRefs<T extends Object>(
    Expression<T> Function($$SessionNotesTableAnnotationComposer a) f,
  ) {
    final $$SessionNotesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.sessionNotes,
      getReferencedColumn: (t) => t.sessionId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SessionNotesTableAnnotationComposer(
            $db: $db,
            $table: $db.sessionNotes,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$SessionsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SessionsTable,
          Session,
          $$SessionsTableFilterComposer,
          $$SessionsTableOrderingComposer,
          $$SessionsTableAnnotationComposer,
          $$SessionsTableCreateCompanionBuilder,
          $$SessionsTableUpdateCompanionBuilder,
          (Session, $$SessionsTableReferences),
          Session,
          PrefetchHooks Function({bool sessionNotesRefs})
        > {
  $$SessionsTableTableManager(_$AppDatabase db, $SessionsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SessionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SessionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SessionsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String?> pieceId = const Value.absent(),
                Value<String?> lessonId = const Value.absent(),
                Value<int?> stepIndex = const Value.absent(),
                Value<String> mode = const Value.absent(),
                Value<double> tempoScale = const Value.absent(),
                Value<DateTime> startedAt = const Value.absent(),
                Value<int> durationMs = const Value.absent(),
                Value<double> accuracy = const Value.absent(),
                Value<int> stars = const Value.absent(),
                Value<int> extras = const Value.absent(),
              }) => SessionsCompanion(
                id: id,
                pieceId: pieceId,
                lessonId: lessonId,
                stepIndex: stepIndex,
                mode: mode,
                tempoScale: tempoScale,
                startedAt: startedAt,
                durationMs: durationMs,
                accuracy: accuracy,
                stars: stars,
                extras: extras,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String?> pieceId = const Value.absent(),
                Value<String?> lessonId = const Value.absent(),
                Value<int?> stepIndex = const Value.absent(),
                required String mode,
                required double tempoScale,
                required DateTime startedAt,
                required int durationMs,
                required double accuracy,
                required int stars,
                required int extras,
              }) => SessionsCompanion.insert(
                id: id,
                pieceId: pieceId,
                lessonId: lessonId,
                stepIndex: stepIndex,
                mode: mode,
                tempoScale: tempoScale,
                startedAt: startedAt,
                durationMs: durationMs,
                accuracy: accuracy,
                stars: stars,
                extras: extras,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SessionsTable, Session>(table),
                  $$SessionsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({sessionNotesRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [if (sessionNotesRefs) db.sessionNotes],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (sessionNotesRefs)
                    await $_getPrefetchedDataByColumns<
                      Session,
                      $SessionsTable,
                      SessionNote,
                      $SessionNotesTable
                    >(
                      currentTable: table,
                      referencedTable: $$SessionsTableReferences
                          ._sessionNotesRefsTable(db),
                      managerFromTypedResult: (p0) => $$SessionsTableReferences(
                        db,
                        table,
                        p0,
                      ).sessionNotesRefs,
                      currentColumn: 'id',
                      referencedColumn: 'session_id',
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$SessionsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SessionsTable,
      Session,
      $$SessionsTableFilterComposer,
      $$SessionsTableOrderingComposer,
      $$SessionsTableAnnotationComposer,
      $$SessionsTableCreateCompanionBuilder,
      $$SessionsTableUpdateCompanionBuilder,
      (Session, $$SessionsTableReferences),
      Session,
      PrefetchHooks Function({bool sessionNotesRefs})
    >;
typedef $$SessionNotesTableCreateCompanionBuilder =
    SessionNotesCompanion Function({
      required int sessionId,
      required int noteId,
      required int originalPitch,
      required int presentedPitch,
      Value<int?> playedPitch,
      required String pitchVerdict,
      required String onsetVerdict,
      required String holdVerdict,
      Value<int?> offsetMicros,
      Value<int> rowid,
    });
typedef $$SessionNotesTableUpdateCompanionBuilder =
    SessionNotesCompanion Function({
      Value<int> sessionId,
      Value<int> noteId,
      Value<int> originalPitch,
      Value<int> presentedPitch,
      Value<int?> playedPitch,
      Value<String> pitchVerdict,
      Value<String> onsetVerdict,
      Value<String> holdVerdict,
      Value<int?> offsetMicros,
      Value<int> rowid,
    });

final class $$SessionNotesTableReferences
    extends BaseReferences<_$AppDatabase, $SessionNotesTable, SessionNote> {
  $$SessionNotesTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $SessionsTable _sessionIdTable(_$AppDatabase db) =>
      db.sessions.createAlias('session_notes__session_id__sessions__id');

  $$SessionsTableProcessedTableManager get sessionId {
    final $_column = $_itemColumn<int>('session_id')!;

    final manager = $$SessionsTableTableManager(
      $_db,
      $_db.sessions,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_sessionIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$SessionNotesTableFilterComposer
    extends Composer<_$AppDatabase, $SessionNotesTable> {
  $$SessionNotesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get noteId => $composableBuilder(
    column: $table.noteId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get originalPitch => $composableBuilder(
    column: $table.originalPitch,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get presentedPitch => $composableBuilder(
    column: $table.presentedPitch,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get playedPitch => $composableBuilder(
    column: $table.playedPitch,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pitchVerdict => $composableBuilder(
    column: $table.pitchVerdict,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get onsetVerdict => $composableBuilder(
    column: $table.onsetVerdict,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get holdVerdict => $composableBuilder(
    column: $table.holdVerdict,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get offsetMicros => $composableBuilder(
    column: $table.offsetMicros,
    builder: (column) => ColumnFilters(column),
  );

  $$SessionsTableFilterComposer get sessionId {
    final $$SessionsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sessionId,
      referencedTable: $db.sessions,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SessionsTableFilterComposer(
            $db: $db,
            $table: $db.sessions,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$SessionNotesTableOrderingComposer
    extends Composer<_$AppDatabase, $SessionNotesTable> {
  $$SessionNotesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get noteId => $composableBuilder(
    column: $table.noteId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get originalPitch => $composableBuilder(
    column: $table.originalPitch,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get presentedPitch => $composableBuilder(
    column: $table.presentedPitch,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get playedPitch => $composableBuilder(
    column: $table.playedPitch,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pitchVerdict => $composableBuilder(
    column: $table.pitchVerdict,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get onsetVerdict => $composableBuilder(
    column: $table.onsetVerdict,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get holdVerdict => $composableBuilder(
    column: $table.holdVerdict,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get offsetMicros => $composableBuilder(
    column: $table.offsetMicros,
    builder: (column) => ColumnOrderings(column),
  );

  $$SessionsTableOrderingComposer get sessionId {
    final $$SessionsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sessionId,
      referencedTable: $db.sessions,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SessionsTableOrderingComposer(
            $db: $db,
            $table: $db.sessions,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$SessionNotesTableAnnotationComposer
    extends Composer<_$AppDatabase, $SessionNotesTable> {
  $$SessionNotesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get noteId =>
      $composableBuilder(column: $table.noteId, builder: (column) => column);

  GeneratedColumn<int> get originalPitch => $composableBuilder(
    column: $table.originalPitch,
    builder: (column) => column,
  );

  GeneratedColumn<int> get presentedPitch => $composableBuilder(
    column: $table.presentedPitch,
    builder: (column) => column,
  );

  GeneratedColumn<int> get playedPitch => $composableBuilder(
    column: $table.playedPitch,
    builder: (column) => column,
  );

  GeneratedColumn<String> get pitchVerdict => $composableBuilder(
    column: $table.pitchVerdict,
    builder: (column) => column,
  );

  GeneratedColumn<String> get onsetVerdict => $composableBuilder(
    column: $table.onsetVerdict,
    builder: (column) => column,
  );

  GeneratedColumn<String> get holdVerdict => $composableBuilder(
    column: $table.holdVerdict,
    builder: (column) => column,
  );

  GeneratedColumn<int> get offsetMicros => $composableBuilder(
    column: $table.offsetMicros,
    builder: (column) => column,
  );

  $$SessionsTableAnnotationComposer get sessionId {
    final $$SessionsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sessionId,
      referencedTable: $db.sessions,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SessionsTableAnnotationComposer(
            $db: $db,
            $table: $db.sessions,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$SessionNotesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SessionNotesTable,
          SessionNote,
          $$SessionNotesTableFilterComposer,
          $$SessionNotesTableOrderingComposer,
          $$SessionNotesTableAnnotationComposer,
          $$SessionNotesTableCreateCompanionBuilder,
          $$SessionNotesTableUpdateCompanionBuilder,
          (SessionNote, $$SessionNotesTableReferences),
          SessionNote,
          PrefetchHooks Function({bool sessionId})
        > {
  $$SessionNotesTableTableManager(_$AppDatabase db, $SessionNotesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SessionNotesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SessionNotesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SessionNotesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> sessionId = const Value.absent(),
                Value<int> noteId = const Value.absent(),
                Value<int> originalPitch = const Value.absent(),
                Value<int> presentedPitch = const Value.absent(),
                Value<int?> playedPitch = const Value.absent(),
                Value<String> pitchVerdict = const Value.absent(),
                Value<String> onsetVerdict = const Value.absent(),
                Value<String> holdVerdict = const Value.absent(),
                Value<int?> offsetMicros = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SessionNotesCompanion(
                sessionId: sessionId,
                noteId: noteId,
                originalPitch: originalPitch,
                presentedPitch: presentedPitch,
                playedPitch: playedPitch,
                pitchVerdict: pitchVerdict,
                onsetVerdict: onsetVerdict,
                holdVerdict: holdVerdict,
                offsetMicros: offsetMicros,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required int sessionId,
                required int noteId,
                required int originalPitch,
                required int presentedPitch,
                Value<int?> playedPitch = const Value.absent(),
                required String pitchVerdict,
                required String onsetVerdict,
                required String holdVerdict,
                Value<int?> offsetMicros = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SessionNotesCompanion.insert(
                sessionId: sessionId,
                noteId: noteId,
                originalPitch: originalPitch,
                presentedPitch: presentedPitch,
                playedPitch: playedPitch,
                pitchVerdict: pitchVerdict,
                onsetVerdict: onsetVerdict,
                holdVerdict: holdVerdict,
                offsetMicros: offsetMicros,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SessionNotesTable, SessionNote>(table),
                  $$SessionNotesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({sessionId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (sessionId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.sessionId,
                        referencedTable: $$SessionNotesTableReferences
                            ._sessionIdTable(db),
                        referencedColumn: $$SessionNotesTableReferences
                            ._sessionIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$SessionNotesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SessionNotesTable,
      SessionNote,
      $$SessionNotesTableFilterComposer,
      $$SessionNotesTableOrderingComposer,
      $$SessionNotesTableAnnotationComposer,
      $$SessionNotesTableCreateCompanionBuilder,
      $$SessionNotesTableUpdateCompanionBuilder,
      (SessionNote, $$SessionNotesTableReferences),
      SessionNote,
      PrefetchHooks Function({bool sessionId})
    >;
typedef $$SkillMasteryRowsTableCreateCompanionBuilder =
    SkillMasteryRowsCompanion Function({
      required String skill,
      required double score,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$SkillMasteryRowsTableUpdateCompanionBuilder =
    SkillMasteryRowsCompanion Function({
      Value<String> skill,
      Value<double> score,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$SkillMasteryRowsTableFilterComposer
    extends Composer<_$AppDatabase, $SkillMasteryRowsTable> {
  $$SkillMasteryRowsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get skill => $composableBuilder(
    column: $table.skill,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get score => $composableBuilder(
    column: $table.score,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SkillMasteryRowsTableOrderingComposer
    extends Composer<_$AppDatabase, $SkillMasteryRowsTable> {
  $$SkillMasteryRowsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get skill => $composableBuilder(
    column: $table.skill,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get score => $composableBuilder(
    column: $table.score,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SkillMasteryRowsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SkillMasteryRowsTable> {
  $$SkillMasteryRowsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get skill =>
      $composableBuilder(column: $table.skill, builder: (column) => column);

  GeneratedColumn<double> get score =>
      $composableBuilder(column: $table.score, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$SkillMasteryRowsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SkillMasteryRowsTable,
          SkillMasteryRow,
          $$SkillMasteryRowsTableFilterComposer,
          $$SkillMasteryRowsTableOrderingComposer,
          $$SkillMasteryRowsTableAnnotationComposer,
          $$SkillMasteryRowsTableCreateCompanionBuilder,
          $$SkillMasteryRowsTableUpdateCompanionBuilder,
          (
            SkillMasteryRow,
            BaseReferences<
              _$AppDatabase,
              $SkillMasteryRowsTable,
              SkillMasteryRow
            >,
          ),
          SkillMasteryRow,
          PrefetchHooks Function()
        > {
  $$SkillMasteryRowsTableTableManager(
    _$AppDatabase db,
    $SkillMasteryRowsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SkillMasteryRowsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SkillMasteryRowsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SkillMasteryRowsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> skill = const Value.absent(),
                Value<double> score = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SkillMasteryRowsCompanion(
                skill: skill,
                score: score,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String skill,
                required double score,
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => SkillMasteryRowsCompanion.insert(
                skill: skill,
                score: score,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SkillMasteryRowsTable, SkillMasteryRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $SkillMasteryRowsTable,
                    SkillMasteryRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SkillMasteryRowsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SkillMasteryRowsTable,
      SkillMasteryRow,
      $$SkillMasteryRowsTableFilterComposer,
      $$SkillMasteryRowsTableOrderingComposer,
      $$SkillMasteryRowsTableAnnotationComposer,
      $$SkillMasteryRowsTableCreateCompanionBuilder,
      $$SkillMasteryRowsTableUpdateCompanionBuilder,
      (
        SkillMasteryRow,
        BaseReferences<_$AppDatabase, $SkillMasteryRowsTable, SkillMasteryRow>,
      ),
      SkillMasteryRow,
      PrefetchHooks Function()
    >;
typedef $$SoundSourcesTableCreateCompanionBuilder =
    SoundSourcesCompanion Function({
      required String id,
      required String name,
      required String kind,
      required String path,
      Value<bool> selected,
      required DateTime importedAt,
      Value<int> rowid,
    });
typedef $$SoundSourcesTableUpdateCompanionBuilder =
    SoundSourcesCompanion Function({
      Value<String> id,
      Value<String> name,
      Value<String> kind,
      Value<String> path,
      Value<bool> selected,
      Value<DateTime> importedAt,
      Value<int> rowid,
    });

class $$SoundSourcesTableFilterComposer
    extends Composer<_$AppDatabase, $SoundSourcesTable> {
  $$SoundSourcesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get path => $composableBuilder(
    column: $table.path,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get selected => $composableBuilder(
    column: $table.selected,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get importedAt => $composableBuilder(
    column: $table.importedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SoundSourcesTableOrderingComposer
    extends Composer<_$AppDatabase, $SoundSourcesTable> {
  $$SoundSourcesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get path => $composableBuilder(
    column: $table.path,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get selected => $composableBuilder(
    column: $table.selected,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get importedAt => $composableBuilder(
    column: $table.importedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SoundSourcesTableAnnotationComposer
    extends Composer<_$AppDatabase, $SoundSourcesTable> {
  $$SoundSourcesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get path =>
      $composableBuilder(column: $table.path, builder: (column) => column);

  GeneratedColumn<bool> get selected =>
      $composableBuilder(column: $table.selected, builder: (column) => column);

  GeneratedColumn<DateTime> get importedAt => $composableBuilder(
    column: $table.importedAt,
    builder: (column) => column,
  );
}

class $$SoundSourcesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SoundSourcesTable,
          SoundSourceRow,
          $$SoundSourcesTableFilterComposer,
          $$SoundSourcesTableOrderingComposer,
          $$SoundSourcesTableAnnotationComposer,
          $$SoundSourcesTableCreateCompanionBuilder,
          $$SoundSourcesTableUpdateCompanionBuilder,
          (
            SoundSourceRow,
            BaseReferences<_$AppDatabase, $SoundSourcesTable, SoundSourceRow>,
          ),
          SoundSourceRow,
          PrefetchHooks Function()
        > {
  $$SoundSourcesTableTableManager(_$AppDatabase db, $SoundSourcesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SoundSourcesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SoundSourcesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SoundSourcesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> path = const Value.absent(),
                Value<bool> selected = const Value.absent(),
                Value<DateTime> importedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SoundSourcesCompanion(
                id: id,
                name: name,
                kind: kind,
                path: path,
                selected: selected,
                importedAt: importedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                required String kind,
                required String path,
                Value<bool> selected = const Value.absent(),
                required DateTime importedAt,
                Value<int> rowid = const Value.absent(),
              }) => SoundSourcesCompanion.insert(
                id: id,
                name: name,
                kind: kind,
                path: path,
                selected: selected,
                importedAt: importedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SoundSourcesTable, SoundSourceRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $SoundSourcesTable,
                    SoundSourceRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SoundSourcesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SoundSourcesTable,
      SoundSourceRow,
      $$SoundSourcesTableFilterComposer,
      $$SoundSourcesTableOrderingComposer,
      $$SoundSourcesTableAnnotationComposer,
      $$SoundSourcesTableCreateCompanionBuilder,
      $$SoundSourcesTableUpdateCompanionBuilder,
      (
        SoundSourceRow,
        BaseReferences<_$AppDatabase, $SoundSourcesTable, SoundSourceRow>,
      ),
      SoundSourceRow,
      PrefetchHooks Function()
    >;
typedef $$KeyLightProfileRowsTableCreateCompanionBuilder =
    KeyLightProfileRowsCompanion Function({
      Value<int> id,
      required String json,
    });
typedef $$KeyLightProfileRowsTableUpdateCompanionBuilder =
    KeyLightProfileRowsCompanion Function({Value<int> id, Value<String> json});

class $$KeyLightProfileRowsTableFilterComposer
    extends Composer<_$AppDatabase, $KeyLightProfileRowsTable> {
  $$KeyLightProfileRowsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnFilters(column),
  );
}

class $$KeyLightProfileRowsTableOrderingComposer
    extends Composer<_$AppDatabase, $KeyLightProfileRowsTable> {
  $$KeyLightProfileRowsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$KeyLightProfileRowsTableAnnotationComposer
    extends Composer<_$AppDatabase, $KeyLightProfileRowsTable> {
  $$KeyLightProfileRowsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get json =>
      $composableBuilder(column: $table.json, builder: (column) => column);
}

class $$KeyLightProfileRowsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $KeyLightProfileRowsTable,
          KeyLightProfileRow,
          $$KeyLightProfileRowsTableFilterComposer,
          $$KeyLightProfileRowsTableOrderingComposer,
          $$KeyLightProfileRowsTableAnnotationComposer,
          $$KeyLightProfileRowsTableCreateCompanionBuilder,
          $$KeyLightProfileRowsTableUpdateCompanionBuilder,
          (
            KeyLightProfileRow,
            BaseReferences<
              _$AppDatabase,
              $KeyLightProfileRowsTable,
              KeyLightProfileRow
            >,
          ),
          KeyLightProfileRow,
          PrefetchHooks Function()
        > {
  $$KeyLightProfileRowsTableTableManager(
    _$AppDatabase db,
    $KeyLightProfileRowsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$KeyLightProfileRowsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$KeyLightProfileRowsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$KeyLightProfileRowsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback: ({
            Value<int> id = const Value.absent(),
            Value<String> json = const Value.absent(),
          }) => KeyLightProfileRowsCompanion(id: id, json: json),
          createCompanionCallback: ({
            Value<int> id = const Value.absent(),
            required String json,
          }) => KeyLightProfileRowsCompanion.insert(id: id, json: json),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$KeyLightProfileRowsTable, KeyLightProfileRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $KeyLightProfileRowsTable,
                    KeyLightProfileRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$KeyLightProfileRowsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $KeyLightProfileRowsTable,
      KeyLightProfileRow,
      $$KeyLightProfileRowsTableFilterComposer,
      $$KeyLightProfileRowsTableOrderingComposer,
      $$KeyLightProfileRowsTableAnnotationComposer,
      $$KeyLightProfileRowsTableCreateCompanionBuilder,
      $$KeyLightProfileRowsTableUpdateCompanionBuilder,
      (
        KeyLightProfileRow,
        BaseReferences<
          _$AppDatabase,
          $KeyLightProfileRowsTable,
          KeyLightProfileRow
        >,
      ),
      KeyLightProfileRow,
      PrefetchHooks Function()
    >;
typedef $$SettingsTableCreateCompanionBuilder = SettingsCompanion Function({
  required String key,
  required String value,
  Value<int> rowid,
});
typedef $$SettingsTableUpdateCompanionBuilder = SettingsCompanion Function({
  Value<String> key,
  Value<String> value,
  Value<int> rowid,
});

class $$SettingsTableFilterComposer
    extends Composer<_$AppDatabase, $SettingsTable> {
  $$SettingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SettingsTableOrderingComposer
    extends Composer<_$AppDatabase, $SettingsTable> {
  $$SettingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SettingsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SettingsTable> {
  $$SettingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);
}

class $$SettingsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SettingsTable,
          Setting,
          $$SettingsTableFilterComposer,
          $$SettingsTableOrderingComposer,
          $$SettingsTableAnnotationComposer,
          $$SettingsTableCreateCompanionBuilder,
          $$SettingsTableUpdateCompanionBuilder,
          (Setting, BaseReferences<_$AppDatabase, $SettingsTable, Setting>),
          Setting,
          PrefetchHooks Function()
        > {
  $$SettingsTableTableManager(_$AppDatabase db, $SettingsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SettingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SettingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SettingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> key = const Value.absent(),
            Value<String> value = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => SettingsCompanion(key: key, value: value, rowid: rowid),
          createCompanionCallback: ({
            required String key,
            required String value,
            Value<int> rowid = const Value.absent(),
          }) => SettingsCompanion.insert(key: key, value: value, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SettingsTable, Setting>(table),
                  BaseReferences<_$AppDatabase, $SettingsTable, Setting>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SettingsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SettingsTable,
      Setting,
      $$SettingsTableFilterComposer,
      $$SettingsTableOrderingComposer,
      $$SettingsTableAnnotationComposer,
      $$SettingsTableCreateCompanionBuilder,
      $$SettingsTableUpdateCompanionBuilder,
      (Setting, BaseReferences<_$AppDatabase, $SettingsTable, Setting>),
      Setting,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$PiecesTableTableManager get pieces =>
      $$PiecesTableTableManager(_db, _db.pieces);
  $$PiecePartsTableTableManager get pieceParts =>
      $$PiecePartsTableTableManager(_db, _db.pieceParts);
  $$SessionConfigsTableTableManager get sessionConfigs =>
      $$SessionConfigsTableTableManager(_db, _db.sessionConfigs);
  $$InstrumentProfilesTableTableManager get instrumentProfiles =>
      $$InstrumentProfilesTableTableManager(_db, _db.instrumentProfiles);
  $$DeviceLatenciesTableTableManager get deviceLatencies =>
      $$DeviceLatenciesTableTableManager(_db, _db.deviceLatencies);
  $$SessionsTableTableManager get sessions =>
      $$SessionsTableTableManager(_db, _db.sessions);
  $$SessionNotesTableTableManager get sessionNotes =>
      $$SessionNotesTableTableManager(_db, _db.sessionNotes);
  $$SkillMasteryRowsTableTableManager get skillMasteryRows =>
      $$SkillMasteryRowsTableTableManager(_db, _db.skillMasteryRows);
  $$SoundSourcesTableTableManager get soundSources =>
      $$SoundSourcesTableTableManager(_db, _db.soundSources);
  $$KeyLightProfileRowsTableTableManager get keyLightProfileRows =>
      $$KeyLightProfileRowsTableTableManager(_db, _db.keyLightProfileRows);
  $$SettingsTableTableManager get settings =>
      $$SettingsTableTableManager(_db, _db.settings);
}
