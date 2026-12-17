// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'songbook_database.dart';

// ignore_for_file: type=lint
class $CatalogSongsTable extends CatalogSongs
    with TableInfo<$CatalogSongsTable, CatalogSong> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CatalogSongsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _legacyIdMeta = const VerificationMeta(
    'legacyId',
  );
  @override
  late final GeneratedColumn<int> legacyId = GeneratedColumn<int>(
    'legacy_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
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
  static const VerificationMeta _rankMeta = const VerificationMeta('rank');
  @override
  late final GeneratedColumn<double> rank = GeneratedColumn<double>(
    'rank',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _defaultVersionIdMeta = const VerificationMeta(
    'defaultVersionId',
  );
  @override
  late final GeneratedColumn<String> defaultVersionId = GeneratedColumn<String>(
    'default_version_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _artistsJsonMeta = const VerificationMeta(
    'artistsJson',
  );
  @override
  late final GeneratedColumn<String> artistsJson = GeneratedColumn<String>(
    'artists_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _metadataJsonMeta = const VerificationMeta(
    'metadataJson',
  );
  @override
  late final GeneratedColumn<String> metadataJson = GeneratedColumn<String>(
    'metadata_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _versionsJsonMeta = const VerificationMeta(
    'versionsJson',
  );
  @override
  late final GeneratedColumn<String> versionsJson = GeneratedColumn<String>(
    'versions_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtIsoMeta = const VerificationMeta(
    'createdAtIso',
  );
  @override
  late final GeneratedColumn<String> createdAtIso = GeneratedColumn<String>(
    'created_at_iso',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _updatedAtIsoMeta = const VerificationMeta(
    'updatedAtIso',
  );
  @override
  late final GeneratedColumn<String> updatedAtIso = GeneratedColumn<String>(
    'updated_at_iso',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    legacyId,
    title,
    rank,
    defaultVersionId,
    artistsJson,
    metadataJson,
    versionsJson,
    createdAtIso,
    updatedAtIso,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'catalog_songs';
  @override
  VerificationContext validateIntegrity(
    Insertable<CatalogSong> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('legacy_id')) {
      context.handle(
        _legacyIdMeta,
        legacyId.isAcceptableOrUnknown(data['legacy_id']!, _legacyIdMeta),
      );
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('rank')) {
      context.handle(
        _rankMeta,
        rank.isAcceptableOrUnknown(data['rank']!, _rankMeta),
      );
    }
    if (data.containsKey('default_version_id')) {
      context.handle(
        _defaultVersionIdMeta,
        defaultVersionId.isAcceptableOrUnknown(
          data['default_version_id']!,
          _defaultVersionIdMeta,
        ),
      );
    }
    if (data.containsKey('artists_json')) {
      context.handle(
        _artistsJsonMeta,
        artistsJson.isAcceptableOrUnknown(
          data['artists_json']!,
          _artistsJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_artistsJsonMeta);
    }
    if (data.containsKey('metadata_json')) {
      context.handle(
        _metadataJsonMeta,
        metadataJson.isAcceptableOrUnknown(
          data['metadata_json']!,
          _metadataJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_metadataJsonMeta);
    }
    if (data.containsKey('versions_json')) {
      context.handle(
        _versionsJsonMeta,
        versionsJson.isAcceptableOrUnknown(
          data['versions_json']!,
          _versionsJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_versionsJsonMeta);
    }
    if (data.containsKey('created_at_iso')) {
      context.handle(
        _createdAtIsoMeta,
        createdAtIso.isAcceptableOrUnknown(
          data['created_at_iso']!,
          _createdAtIsoMeta,
        ),
      );
    }
    if (data.containsKey('updated_at_iso')) {
      context.handle(
        _updatedAtIsoMeta,
        updatedAtIso.isAcceptableOrUnknown(
          data['updated_at_iso']!,
          _updatedAtIsoMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CatalogSong map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CatalogSong(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      legacyId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}legacy_id'],
      ),
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      rank: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}rank'],
      ),
      defaultVersionId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}default_version_id'],
      ),
      artistsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}artists_json'],
      )!,
      metadataJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}metadata_json'],
      )!,
      versionsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}versions_json'],
      )!,
      createdAtIso: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_at_iso'],
      ),
      updatedAtIso: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}updated_at_iso'],
      ),
    );
  }

  @override
  $CatalogSongsTable createAlias(String alias) {
    return $CatalogSongsTable(attachedDatabase, alias);
  }
}

class CatalogSong extends DataClass implements Insertable<CatalogSong> {
  final String id;
  final int? legacyId;
  final String title;
  final double? rank;
  final String? defaultVersionId;
  final String artistsJson;
  final String metadataJson;
  final String versionsJson;
  final String? createdAtIso;
  final String? updatedAtIso;
  const CatalogSong({
    required this.id,
    this.legacyId,
    required this.title,
    this.rank,
    this.defaultVersionId,
    required this.artistsJson,
    required this.metadataJson,
    required this.versionsJson,
    this.createdAtIso,
    this.updatedAtIso,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    if (!nullToAbsent || legacyId != null) {
      map['legacy_id'] = Variable<int>(legacyId);
    }
    map['title'] = Variable<String>(title);
    if (!nullToAbsent || rank != null) {
      map['rank'] = Variable<double>(rank);
    }
    if (!nullToAbsent || defaultVersionId != null) {
      map['default_version_id'] = Variable<String>(defaultVersionId);
    }
    map['artists_json'] = Variable<String>(artistsJson);
    map['metadata_json'] = Variable<String>(metadataJson);
    map['versions_json'] = Variable<String>(versionsJson);
    if (!nullToAbsent || createdAtIso != null) {
      map['created_at_iso'] = Variable<String>(createdAtIso);
    }
    if (!nullToAbsent || updatedAtIso != null) {
      map['updated_at_iso'] = Variable<String>(updatedAtIso);
    }
    return map;
  }

  CatalogSongsCompanion toCompanion(bool nullToAbsent) {
    return CatalogSongsCompanion(
      id: Value(id),
      legacyId: legacyId == null && nullToAbsent
          ? const Value.absent()
          : Value(legacyId),
      title: Value(title),
      rank: rank == null && nullToAbsent ? const Value.absent() : Value(rank),
      defaultVersionId: defaultVersionId == null && nullToAbsent
          ? const Value.absent()
          : Value(defaultVersionId),
      artistsJson: Value(artistsJson),
      metadataJson: Value(metadataJson),
      versionsJson: Value(versionsJson),
      createdAtIso: createdAtIso == null && nullToAbsent
          ? const Value.absent()
          : Value(createdAtIso),
      updatedAtIso: updatedAtIso == null && nullToAbsent
          ? const Value.absent()
          : Value(updatedAtIso),
    );
  }

  factory CatalogSong.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CatalogSong(
      id: serializer.fromJson<String>(json['id']),
      legacyId: serializer.fromJson<int?>(json['legacyId']),
      title: serializer.fromJson<String>(json['title']),
      rank: serializer.fromJson<double?>(json['rank']),
      defaultVersionId: serializer.fromJson<String?>(json['defaultVersionId']),
      artistsJson: serializer.fromJson<String>(json['artistsJson']),
      metadataJson: serializer.fromJson<String>(json['metadataJson']),
      versionsJson: serializer.fromJson<String>(json['versionsJson']),
      createdAtIso: serializer.fromJson<String?>(json['createdAtIso']),
      updatedAtIso: serializer.fromJson<String?>(json['updatedAtIso']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'legacyId': serializer.toJson<int?>(legacyId),
      'title': serializer.toJson<String>(title),
      'rank': serializer.toJson<double?>(rank),
      'defaultVersionId': serializer.toJson<String?>(defaultVersionId),
      'artistsJson': serializer.toJson<String>(artistsJson),
      'metadataJson': serializer.toJson<String>(metadataJson),
      'versionsJson': serializer.toJson<String>(versionsJson),
      'createdAtIso': serializer.toJson<String?>(createdAtIso),
      'updatedAtIso': serializer.toJson<String?>(updatedAtIso),
    };
  }

  CatalogSong copyWith({
    String? id,
    Value<int?> legacyId = const Value.absent(),
    String? title,
    Value<double?> rank = const Value.absent(),
    Value<String?> defaultVersionId = const Value.absent(),
    String? artistsJson,
    String? metadataJson,
    String? versionsJson,
    Value<String?> createdAtIso = const Value.absent(),
    Value<String?> updatedAtIso = const Value.absent(),
  }) => CatalogSong(
    id: id ?? this.id,
    legacyId: legacyId.present ? legacyId.value : this.legacyId,
    title: title ?? this.title,
    rank: rank.present ? rank.value : this.rank,
    defaultVersionId: defaultVersionId.present
        ? defaultVersionId.value
        : this.defaultVersionId,
    artistsJson: artistsJson ?? this.artistsJson,
    metadataJson: metadataJson ?? this.metadataJson,
    versionsJson: versionsJson ?? this.versionsJson,
    createdAtIso: createdAtIso.present ? createdAtIso.value : this.createdAtIso,
    updatedAtIso: updatedAtIso.present ? updatedAtIso.value : this.updatedAtIso,
  );
  CatalogSong copyWithCompanion(CatalogSongsCompanion data) {
    return CatalogSong(
      id: data.id.present ? data.id.value : this.id,
      legacyId: data.legacyId.present ? data.legacyId.value : this.legacyId,
      title: data.title.present ? data.title.value : this.title,
      rank: data.rank.present ? data.rank.value : this.rank,
      defaultVersionId: data.defaultVersionId.present
          ? data.defaultVersionId.value
          : this.defaultVersionId,
      artistsJson: data.artistsJson.present
          ? data.artistsJson.value
          : this.artistsJson,
      metadataJson: data.metadataJson.present
          ? data.metadataJson.value
          : this.metadataJson,
      versionsJson: data.versionsJson.present
          ? data.versionsJson.value
          : this.versionsJson,
      createdAtIso: data.createdAtIso.present
          ? data.createdAtIso.value
          : this.createdAtIso,
      updatedAtIso: data.updatedAtIso.present
          ? data.updatedAtIso.value
          : this.updatedAtIso,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CatalogSong(')
          ..write('id: $id, ')
          ..write('legacyId: $legacyId, ')
          ..write('title: $title, ')
          ..write('rank: $rank, ')
          ..write('defaultVersionId: $defaultVersionId, ')
          ..write('artistsJson: $artistsJson, ')
          ..write('metadataJson: $metadataJson, ')
          ..write('versionsJson: $versionsJson, ')
          ..write('createdAtIso: $createdAtIso, ')
          ..write('updatedAtIso: $updatedAtIso')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    legacyId,
    title,
    rank,
    defaultVersionId,
    artistsJson,
    metadataJson,
    versionsJson,
    createdAtIso,
    updatedAtIso,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CatalogSong &&
          other.id == this.id &&
          other.legacyId == this.legacyId &&
          other.title == this.title &&
          other.rank == this.rank &&
          other.defaultVersionId == this.defaultVersionId &&
          other.artistsJson == this.artistsJson &&
          other.metadataJson == this.metadataJson &&
          other.versionsJson == this.versionsJson &&
          other.createdAtIso == this.createdAtIso &&
          other.updatedAtIso == this.updatedAtIso);
}

class CatalogSongsCompanion extends UpdateCompanion<CatalogSong> {
  final Value<String> id;
  final Value<int?> legacyId;
  final Value<String> title;
  final Value<double?> rank;
  final Value<String?> defaultVersionId;
  final Value<String> artistsJson;
  final Value<String> metadataJson;
  final Value<String> versionsJson;
  final Value<String?> createdAtIso;
  final Value<String?> updatedAtIso;
  final Value<int> rowid;
  const CatalogSongsCompanion({
    this.id = const Value.absent(),
    this.legacyId = const Value.absent(),
    this.title = const Value.absent(),
    this.rank = const Value.absent(),
    this.defaultVersionId = const Value.absent(),
    this.artistsJson = const Value.absent(),
    this.metadataJson = const Value.absent(),
    this.versionsJson = const Value.absent(),
    this.createdAtIso = const Value.absent(),
    this.updatedAtIso = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CatalogSongsCompanion.insert({
    required String id,
    this.legacyId = const Value.absent(),
    required String title,
    this.rank = const Value.absent(),
    this.defaultVersionId = const Value.absent(),
    required String artistsJson,
    required String metadataJson,
    required String versionsJson,
    this.createdAtIso = const Value.absent(),
    this.updatedAtIso = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       title = Value(title),
       artistsJson = Value(artistsJson),
       metadataJson = Value(metadataJson),
       versionsJson = Value(versionsJson);
  static Insertable<CatalogSong> custom({
    Expression<String>? id,
    Expression<int>? legacyId,
    Expression<String>? title,
    Expression<double>? rank,
    Expression<String>? defaultVersionId,
    Expression<String>? artistsJson,
    Expression<String>? metadataJson,
    Expression<String>? versionsJson,
    Expression<String>? createdAtIso,
    Expression<String>? updatedAtIso,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (legacyId != null) 'legacy_id': legacyId,
      if (title != null) 'title': title,
      if (rank != null) 'rank': rank,
      if (defaultVersionId != null) 'default_version_id': defaultVersionId,
      if (artistsJson != null) 'artists_json': artistsJson,
      if (metadataJson != null) 'metadata_json': metadataJson,
      if (versionsJson != null) 'versions_json': versionsJson,
      if (createdAtIso != null) 'created_at_iso': createdAtIso,
      if (updatedAtIso != null) 'updated_at_iso': updatedAtIso,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CatalogSongsCompanion copyWith({
    Value<String>? id,
    Value<int?>? legacyId,
    Value<String>? title,
    Value<double?>? rank,
    Value<String?>? defaultVersionId,
    Value<String>? artistsJson,
    Value<String>? metadataJson,
    Value<String>? versionsJson,
    Value<String?>? createdAtIso,
    Value<String?>? updatedAtIso,
    Value<int>? rowid,
  }) {
    return CatalogSongsCompanion(
      id: id ?? this.id,
      legacyId: legacyId ?? this.legacyId,
      title: title ?? this.title,
      rank: rank ?? this.rank,
      defaultVersionId: defaultVersionId ?? this.defaultVersionId,
      artistsJson: artistsJson ?? this.artistsJson,
      metadataJson: metadataJson ?? this.metadataJson,
      versionsJson: versionsJson ?? this.versionsJson,
      createdAtIso: createdAtIso ?? this.createdAtIso,
      updatedAtIso: updatedAtIso ?? this.updatedAtIso,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (legacyId.present) {
      map['legacy_id'] = Variable<int>(legacyId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (rank.present) {
      map['rank'] = Variable<double>(rank.value);
    }
    if (defaultVersionId.present) {
      map['default_version_id'] = Variable<String>(defaultVersionId.value);
    }
    if (artistsJson.present) {
      map['artists_json'] = Variable<String>(artistsJson.value);
    }
    if (metadataJson.present) {
      map['metadata_json'] = Variable<String>(metadataJson.value);
    }
    if (versionsJson.present) {
      map['versions_json'] = Variable<String>(versionsJson.value);
    }
    if (createdAtIso.present) {
      map['created_at_iso'] = Variable<String>(createdAtIso.value);
    }
    if (updatedAtIso.present) {
      map['updated_at_iso'] = Variable<String>(updatedAtIso.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CatalogSongsCompanion(')
          ..write('id: $id, ')
          ..write('legacyId: $legacyId, ')
          ..write('title: $title, ')
          ..write('rank: $rank, ')
          ..write('defaultVersionId: $defaultVersionId, ')
          ..write('artistsJson: $artistsJson, ')
          ..write('metadataJson: $metadataJson, ')
          ..write('versionsJson: $versionsJson, ')
          ..write('createdAtIso: $createdAtIso, ')
          ..write('updatedAtIso: $updatedAtIso, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CatalogArtistsTable extends CatalogArtists
    with TableInfo<$CatalogArtistsTable, CatalogArtist> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CatalogArtistsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _legacyIdMeta = const VerificationMeta(
    'legacyId',
  );
  @override
  late final GeneratedColumn<int> legacyId = GeneratedColumn<int>(
    'legacy_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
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
  @override
  List<GeneratedColumn> get $columns => [id, legacyId, name];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'catalog_artists';
  @override
  VerificationContext validateIntegrity(
    Insertable<CatalogArtist> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('legacy_id')) {
      context.handle(
        _legacyIdMeta,
        legacyId.isAcceptableOrUnknown(data['legacy_id']!, _legacyIdMeta),
      );
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CatalogArtist map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CatalogArtist(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      legacyId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}legacy_id'],
      ),
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
    );
  }

  @override
  $CatalogArtistsTable createAlias(String alias) {
    return $CatalogArtistsTable(attachedDatabase, alias);
  }
}

class CatalogArtist extends DataClass implements Insertable<CatalogArtist> {
  final String id;
  final int? legacyId;
  final String name;
  const CatalogArtist({required this.id, this.legacyId, required this.name});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    if (!nullToAbsent || legacyId != null) {
      map['legacy_id'] = Variable<int>(legacyId);
    }
    map['name'] = Variable<String>(name);
    return map;
  }

  CatalogArtistsCompanion toCompanion(bool nullToAbsent) {
    return CatalogArtistsCompanion(
      id: Value(id),
      legacyId: legacyId == null && nullToAbsent
          ? const Value.absent()
          : Value(legacyId),
      name: Value(name),
    );
  }

  factory CatalogArtist.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CatalogArtist(
      id: serializer.fromJson<String>(json['id']),
      legacyId: serializer.fromJson<int?>(json['legacyId']),
      name: serializer.fromJson<String>(json['name']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'legacyId': serializer.toJson<int?>(legacyId),
      'name': serializer.toJson<String>(name),
    };
  }

  CatalogArtist copyWith({
    String? id,
    Value<int?> legacyId = const Value.absent(),
    String? name,
  }) => CatalogArtist(
    id: id ?? this.id,
    legacyId: legacyId.present ? legacyId.value : this.legacyId,
    name: name ?? this.name,
  );
  CatalogArtist copyWithCompanion(CatalogArtistsCompanion data) {
    return CatalogArtist(
      id: data.id.present ? data.id.value : this.id,
      legacyId: data.legacyId.present ? data.legacyId.value : this.legacyId,
      name: data.name.present ? data.name.value : this.name,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CatalogArtist(')
          ..write('id: $id, ')
          ..write('legacyId: $legacyId, ')
          ..write('name: $name')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, legacyId, name);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CatalogArtist &&
          other.id == this.id &&
          other.legacyId == this.legacyId &&
          other.name == this.name);
}

class CatalogArtistsCompanion extends UpdateCompanion<CatalogArtist> {
  final Value<String> id;
  final Value<int?> legacyId;
  final Value<String> name;
  final Value<int> rowid;
  const CatalogArtistsCompanion({
    this.id = const Value.absent(),
    this.legacyId = const Value.absent(),
    this.name = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CatalogArtistsCompanion.insert({
    required String id,
    this.legacyId = const Value.absent(),
    required String name,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name);
  static Insertable<CatalogArtist> custom({
    Expression<String>? id,
    Expression<int>? legacyId,
    Expression<String>? name,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (legacyId != null) 'legacy_id': legacyId,
      if (name != null) 'name': name,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CatalogArtistsCompanion copyWith({
    Value<String>? id,
    Value<int?>? legacyId,
    Value<String>? name,
    Value<int>? rowid,
  }) {
    return CatalogArtistsCompanion(
      id: id ?? this.id,
      legacyId: legacyId ?? this.legacyId,
      name: name ?? this.name,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (legacyId.present) {
      map['legacy_id'] = Variable<int>(legacyId.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CatalogArtistsCompanion(')
          ..write('id: $id, ')
          ..write('legacyId: $legacyId, ')
          ..write('name: $name, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CustomSongsTableTable extends CustomSongsTable
    with TableInfo<$CustomSongsTableTable, CustomSongsTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CustomSongsTableTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _artistMeta = const VerificationMeta('artist');
  @override
  late final GeneratedColumn<String> artist = GeneratedColumn<String>(
    'artist',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _folderMeta = const VerificationMeta('folder');
  @override
  late final GeneratedColumn<String> folder = GeneratedColumn<String>(
    'folder',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _updateTimeMsMeta = const VerificationMeta(
    'updateTimeMs',
  );
  @override
  late final GeneratedColumn<int> updateTimeMs = GeneratedColumn<int>(
    'update_time_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _payloadJsonMeta = const VerificationMeta(
    'payloadJson',
  );
  @override
  late final GeneratedColumn<String> payloadJson = GeneratedColumn<String>(
    'payload_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    title,
    artist,
    folder,
    updateTimeMs,
    payloadJson,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'custom_songs_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<CustomSongsTableData> instance, {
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
    if (data.containsKey('artist')) {
      context.handle(
        _artistMeta,
        artist.isAcceptableOrUnknown(data['artist']!, _artistMeta),
      );
    }
    if (data.containsKey('folder')) {
      context.handle(
        _folderMeta,
        folder.isAcceptableOrUnknown(data['folder']!, _folderMeta),
      );
    }
    if (data.containsKey('update_time_ms')) {
      context.handle(
        _updateTimeMsMeta,
        updateTimeMs.isAcceptableOrUnknown(
          data['update_time_ms']!,
          _updateTimeMsMeta,
        ),
      );
    }
    if (data.containsKey('payload_json')) {
      context.handle(
        _payloadJsonMeta,
        payloadJson.isAcceptableOrUnknown(
          data['payload_json']!,
          _payloadJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_payloadJsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CustomSongsTableData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CustomSongsTableData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      artist: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}artist'],
      ),
      folder: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}folder'],
      ),
      updateTimeMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}update_time_ms'],
      )!,
      payloadJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_json'],
      )!,
    );
  }

  @override
  $CustomSongsTableTable createAlias(String alias) {
    return $CustomSongsTableTable(attachedDatabase, alias);
  }
}

class CustomSongsTableData extends DataClass
    implements Insertable<CustomSongsTableData> {
  final String id;
  final String title;
  final String? artist;
  final String? folder;
  final int updateTimeMs;
  final String payloadJson;
  const CustomSongsTableData({
    required this.id,
    required this.title,
    this.artist,
    this.folder,
    required this.updateTimeMs,
    required this.payloadJson,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['title'] = Variable<String>(title);
    if (!nullToAbsent || artist != null) {
      map['artist'] = Variable<String>(artist);
    }
    if (!nullToAbsent || folder != null) {
      map['folder'] = Variable<String>(folder);
    }
    map['update_time_ms'] = Variable<int>(updateTimeMs);
    map['payload_json'] = Variable<String>(payloadJson);
    return map;
  }

  CustomSongsTableCompanion toCompanion(bool nullToAbsent) {
    return CustomSongsTableCompanion(
      id: Value(id),
      title: Value(title),
      artist: artist == null && nullToAbsent
          ? const Value.absent()
          : Value(artist),
      folder: folder == null && nullToAbsent
          ? const Value.absent()
          : Value(folder),
      updateTimeMs: Value(updateTimeMs),
      payloadJson: Value(payloadJson),
    );
  }

  factory CustomSongsTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CustomSongsTableData(
      id: serializer.fromJson<String>(json['id']),
      title: serializer.fromJson<String>(json['title']),
      artist: serializer.fromJson<String?>(json['artist']),
      folder: serializer.fromJson<String?>(json['folder']),
      updateTimeMs: serializer.fromJson<int>(json['updateTimeMs']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'title': serializer.toJson<String>(title),
      'artist': serializer.toJson<String?>(artist),
      'folder': serializer.toJson<String?>(folder),
      'updateTimeMs': serializer.toJson<int>(updateTimeMs),
      'payloadJson': serializer.toJson<String>(payloadJson),
    };
  }

  CustomSongsTableData copyWith({
    String? id,
    String? title,
    Value<String?> artist = const Value.absent(),
    Value<String?> folder = const Value.absent(),
    int? updateTimeMs,
    String? payloadJson,
  }) => CustomSongsTableData(
    id: id ?? this.id,
    title: title ?? this.title,
    artist: artist.present ? artist.value : this.artist,
    folder: folder.present ? folder.value : this.folder,
    updateTimeMs: updateTimeMs ?? this.updateTimeMs,
    payloadJson: payloadJson ?? this.payloadJson,
  );
  CustomSongsTableData copyWithCompanion(CustomSongsTableCompanion data) {
    return CustomSongsTableData(
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      artist: data.artist.present ? data.artist.value : this.artist,
      folder: data.folder.present ? data.folder.value : this.folder,
      updateTimeMs: data.updateTimeMs.present
          ? data.updateTimeMs.value
          : this.updateTimeMs,
      payloadJson: data.payloadJson.present
          ? data.payloadJson.value
          : this.payloadJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CustomSongsTableData(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('artist: $artist, ')
          ..write('folder: $folder, ')
          ..write('updateTimeMs: $updateTimeMs, ')
          ..write('payloadJson: $payloadJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, title, artist, folder, updateTimeMs, payloadJson);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CustomSongsTableData &&
          other.id == this.id &&
          other.title == this.title &&
          other.artist == this.artist &&
          other.folder == this.folder &&
          other.updateTimeMs == this.updateTimeMs &&
          other.payloadJson == this.payloadJson);
}

class CustomSongsTableCompanion extends UpdateCompanion<CustomSongsTableData> {
  final Value<String> id;
  final Value<String> title;
  final Value<String?> artist;
  final Value<String?> folder;
  final Value<int> updateTimeMs;
  final Value<String> payloadJson;
  final Value<int> rowid;
  const CustomSongsTableCompanion({
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.artist = const Value.absent(),
    this.folder = const Value.absent(),
    this.updateTimeMs = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CustomSongsTableCompanion.insert({
    required String id,
    required String title,
    this.artist = const Value.absent(),
    this.folder = const Value.absent(),
    this.updateTimeMs = const Value.absent(),
    required String payloadJson,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       title = Value(title),
       payloadJson = Value(payloadJson);
  static Insertable<CustomSongsTableData> custom({
    Expression<String>? id,
    Expression<String>? title,
    Expression<String>? artist,
    Expression<String>? folder,
    Expression<int>? updateTimeMs,
    Expression<String>? payloadJson,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (artist != null) 'artist': artist,
      if (folder != null) 'folder': folder,
      if (updateTimeMs != null) 'update_time_ms': updateTimeMs,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CustomSongsTableCompanion copyWith({
    Value<String>? id,
    Value<String>? title,
    Value<String?>? artist,
    Value<String?>? folder,
    Value<int>? updateTimeMs,
    Value<String>? payloadJson,
    Value<int>? rowid,
  }) {
    return CustomSongsTableCompanion(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      folder: folder ?? this.folder,
      updateTimeMs: updateTimeMs ?? this.updateTimeMs,
      payloadJson: payloadJson ?? this.payloadJson,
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
    if (artist.present) {
      map['artist'] = Variable<String>(artist.value);
    }
    if (folder.present) {
      map['folder'] = Variable<String>(folder.value);
    }
    if (updateTimeMs.present) {
      map['update_time_ms'] = Variable<int>(updateTimeMs.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(payloadJson.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CustomSongsTableCompanion(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('artist: $artist, ')
          ..write('folder: $folder, ')
          ..write('updateTimeMs: $updateTimeMs, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FavouritesTableTable extends FavouritesTable
    with TableInfo<$FavouritesTableTable, FavouritesTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FavouritesTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _storageKeyMeta = const VerificationMeta(
    'storageKey',
  );
  @override
  late final GeneratedColumn<String> storageKey = GeneratedColumn<String>(
    'storage_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _songIdMeta = const VerificationMeta('songId');
  @override
  late final GeneratedColumn<String> songId = GeneratedColumn<String>(
    'song_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _isCustomMeta = const VerificationMeta(
    'isCustom',
  );
  @override
  late final GeneratedColumn<bool> isCustom = GeneratedColumn<bool>(
    'is_custom',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_custom" IN (0, 1))',
    ),
  );
  static const VerificationMeta _legacyPublicIdMeta = const VerificationMeta(
    'legacyPublicId',
  );
  @override
  late final GeneratedColumn<int> legacyPublicId = GeneratedColumn<int>(
    'legacy_public_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [
    storageKey,
    songId,
    isCustom,
    legacyPublicId,
    sortOrder,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'favourites_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<FavouritesTableData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('storage_key')) {
      context.handle(
        _storageKeyMeta,
        storageKey.isAcceptableOrUnknown(data['storage_key']!, _storageKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_storageKeyMeta);
    }
    if (data.containsKey('song_id')) {
      context.handle(
        _songIdMeta,
        songId.isAcceptableOrUnknown(data['song_id']!, _songIdMeta),
      );
    } else if (isInserting) {
      context.missing(_songIdMeta);
    }
    if (data.containsKey('is_custom')) {
      context.handle(
        _isCustomMeta,
        isCustom.isAcceptableOrUnknown(data['is_custom']!, _isCustomMeta),
      );
    } else if (isInserting) {
      context.missing(_isCustomMeta);
    }
    if (data.containsKey('legacy_public_id')) {
      context.handle(
        _legacyPublicIdMeta,
        legacyPublicId.isAcceptableOrUnknown(
          data['legacy_public_id']!,
          _legacyPublicIdMeta,
        ),
      );
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {storageKey};
  @override
  FavouritesTableData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FavouritesTableData(
      storageKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}storage_key'],
      )!,
      songId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}song_id'],
      )!,
      isCustom: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_custom'],
      )!,
      legacyPublicId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}legacy_public_id'],
      ),
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
    );
  }

  @override
  $FavouritesTableTable createAlias(String alias) {
    return $FavouritesTableTable(attachedDatabase, alias);
  }
}

class FavouritesTableData extends DataClass
    implements Insertable<FavouritesTableData> {
  final String storageKey;
  final String songId;
  final bool isCustom;
  final int? legacyPublicId;
  final int sortOrder;
  const FavouritesTableData({
    required this.storageKey,
    required this.songId,
    required this.isCustom,
    this.legacyPublicId,
    required this.sortOrder,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['storage_key'] = Variable<String>(storageKey);
    map['song_id'] = Variable<String>(songId);
    map['is_custom'] = Variable<bool>(isCustom);
    if (!nullToAbsent || legacyPublicId != null) {
      map['legacy_public_id'] = Variable<int>(legacyPublicId);
    }
    map['sort_order'] = Variable<int>(sortOrder);
    return map;
  }

  FavouritesTableCompanion toCompanion(bool nullToAbsent) {
    return FavouritesTableCompanion(
      storageKey: Value(storageKey),
      songId: Value(songId),
      isCustom: Value(isCustom),
      legacyPublicId: legacyPublicId == null && nullToAbsent
          ? const Value.absent()
          : Value(legacyPublicId),
      sortOrder: Value(sortOrder),
    );
  }

  factory FavouritesTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FavouritesTableData(
      storageKey: serializer.fromJson<String>(json['storageKey']),
      songId: serializer.fromJson<String>(json['songId']),
      isCustom: serializer.fromJson<bool>(json['isCustom']),
      legacyPublicId: serializer.fromJson<int?>(json['legacyPublicId']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'storageKey': serializer.toJson<String>(storageKey),
      'songId': serializer.toJson<String>(songId),
      'isCustom': serializer.toJson<bool>(isCustom),
      'legacyPublicId': serializer.toJson<int?>(legacyPublicId),
      'sortOrder': serializer.toJson<int>(sortOrder),
    };
  }

  FavouritesTableData copyWith({
    String? storageKey,
    String? songId,
    bool? isCustom,
    Value<int?> legacyPublicId = const Value.absent(),
    int? sortOrder,
  }) => FavouritesTableData(
    storageKey: storageKey ?? this.storageKey,
    songId: songId ?? this.songId,
    isCustom: isCustom ?? this.isCustom,
    legacyPublicId: legacyPublicId.present
        ? legacyPublicId.value
        : this.legacyPublicId,
    sortOrder: sortOrder ?? this.sortOrder,
  );
  FavouritesTableData copyWithCompanion(FavouritesTableCompanion data) {
    return FavouritesTableData(
      storageKey: data.storageKey.present
          ? data.storageKey.value
          : this.storageKey,
      songId: data.songId.present ? data.songId.value : this.songId,
      isCustom: data.isCustom.present ? data.isCustom.value : this.isCustom,
      legacyPublicId: data.legacyPublicId.present
          ? data.legacyPublicId.value
          : this.legacyPublicId,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FavouritesTableData(')
          ..write('storageKey: $storageKey, ')
          ..write('songId: $songId, ')
          ..write('isCustom: $isCustom, ')
          ..write('legacyPublicId: $legacyPublicId, ')
          ..write('sortOrder: $sortOrder')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(storageKey, songId, isCustom, legacyPublicId, sortOrder);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FavouritesTableData &&
          other.storageKey == this.storageKey &&
          other.songId == this.songId &&
          other.isCustom == this.isCustom &&
          other.legacyPublicId == this.legacyPublicId &&
          other.sortOrder == this.sortOrder);
}

class FavouritesTableCompanion extends UpdateCompanion<FavouritesTableData> {
  final Value<String> storageKey;
  final Value<String> songId;
  final Value<bool> isCustom;
  final Value<int?> legacyPublicId;
  final Value<int> sortOrder;
  final Value<int> rowid;
  const FavouritesTableCompanion({
    this.storageKey = const Value.absent(),
    this.songId = const Value.absent(),
    this.isCustom = const Value.absent(),
    this.legacyPublicId = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FavouritesTableCompanion.insert({
    required String storageKey,
    required String songId,
    required bool isCustom,
    this.legacyPublicId = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : storageKey = Value(storageKey),
       songId = Value(songId),
       isCustom = Value(isCustom);
  static Insertable<FavouritesTableData> custom({
    Expression<String>? storageKey,
    Expression<String>? songId,
    Expression<bool>? isCustom,
    Expression<int>? legacyPublicId,
    Expression<int>? sortOrder,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (storageKey != null) 'storage_key': storageKey,
      if (songId != null) 'song_id': songId,
      if (isCustom != null) 'is_custom': isCustom,
      if (legacyPublicId != null) 'legacy_public_id': legacyPublicId,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FavouritesTableCompanion copyWith({
    Value<String>? storageKey,
    Value<String>? songId,
    Value<bool>? isCustom,
    Value<int?>? legacyPublicId,
    Value<int>? sortOrder,
    Value<int>? rowid,
  }) {
    return FavouritesTableCompanion(
      storageKey: storageKey ?? this.storageKey,
      songId: songId ?? this.songId,
      isCustom: isCustom ?? this.isCustom,
      legacyPublicId: legacyPublicId ?? this.legacyPublicId,
      sortOrder: sortOrder ?? this.sortOrder,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (storageKey.present) {
      map['storage_key'] = Variable<String>(storageKey.value);
    }
    if (songId.present) {
      map['song_id'] = Variable<String>(songId.value);
    }
    if (isCustom.present) {
      map['is_custom'] = Variable<bool>(isCustom.value);
    }
    if (legacyPublicId.present) {
      map['legacy_public_id'] = Variable<int>(legacyPublicId.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FavouritesTableCompanion(')
          ..write('storageKey: $storageKey, ')
          ..write('songId: $songId, ')
          ..write('isCustom: $isCustom, ')
          ..write('legacyPublicId: $legacyPublicId, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PlaylistsTableTable extends PlaylistsTable
    with TableInfo<$PlaylistsTableTable, PlaylistsTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PlaylistsTableTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _songsJsonMeta = const VerificationMeta(
    'songsJson',
  );
  @override
  late final GeneratedColumn<String> songsJson = GeneratedColumn<String>(
    'songs_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [id, name, songsJson, sortOrder];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'playlists_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<PlaylistsTableData> instance, {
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
    if (data.containsKey('songs_json')) {
      context.handle(
        _songsJsonMeta,
        songsJson.isAcceptableOrUnknown(data['songs_json']!, _songsJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_songsJsonMeta);
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PlaylistsTableData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PlaylistsTableData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      songsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}songs_json'],
      )!,
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
    );
  }

  @override
  $PlaylistsTableTable createAlias(String alias) {
    return $PlaylistsTableTable(attachedDatabase, alias);
  }
}

class PlaylistsTableData extends DataClass
    implements Insertable<PlaylistsTableData> {
  final String id;
  final String name;
  final String songsJson;
  final int sortOrder;
  const PlaylistsTableData({
    required this.id,
    required this.name,
    required this.songsJson,
    required this.sortOrder,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    map['songs_json'] = Variable<String>(songsJson);
    map['sort_order'] = Variable<int>(sortOrder);
    return map;
  }

  PlaylistsTableCompanion toCompanion(bool nullToAbsent) {
    return PlaylistsTableCompanion(
      id: Value(id),
      name: Value(name),
      songsJson: Value(songsJson),
      sortOrder: Value(sortOrder),
    );
  }

  factory PlaylistsTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PlaylistsTableData(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      songsJson: serializer.fromJson<String>(json['songsJson']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'songsJson': serializer.toJson<String>(songsJson),
      'sortOrder': serializer.toJson<int>(sortOrder),
    };
  }

  PlaylistsTableData copyWith({
    String? id,
    String? name,
    String? songsJson,
    int? sortOrder,
  }) => PlaylistsTableData(
    id: id ?? this.id,
    name: name ?? this.name,
    songsJson: songsJson ?? this.songsJson,
    sortOrder: sortOrder ?? this.sortOrder,
  );
  PlaylistsTableData copyWithCompanion(PlaylistsTableCompanion data) {
    return PlaylistsTableData(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      songsJson: data.songsJson.present ? data.songsJson.value : this.songsJson,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PlaylistsTableData(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('songsJson: $songsJson, ')
          ..write('sortOrder: $sortOrder')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name, songsJson, sortOrder);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PlaylistsTableData &&
          other.id == this.id &&
          other.name == this.name &&
          other.songsJson == this.songsJson &&
          other.sortOrder == this.sortOrder);
}

class PlaylistsTableCompanion extends UpdateCompanion<PlaylistsTableData> {
  final Value<String> id;
  final Value<String> name;
  final Value<String> songsJson;
  final Value<int> sortOrder;
  final Value<int> rowid;
  const PlaylistsTableCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.songsJson = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PlaylistsTableCompanion.insert({
    required String id,
    required String name,
    required String songsJson,
    this.sortOrder = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       songsJson = Value(songsJson);
  static Insertable<PlaylistsTableData> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? songsJson,
    Expression<int>? sortOrder,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (songsJson != null) 'songs_json': songsJson,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PlaylistsTableCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String>? songsJson,
    Value<int>? sortOrder,
    Value<int>? rowid,
  }) {
    return PlaylistsTableCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      songsJson: songsJson ?? this.songsJson,
      sortOrder: sortOrder ?? this.sortOrder,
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
    if (songsJson.present) {
      map['songs_json'] = Variable<String>(songsJson.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PlaylistsTableCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('songsJson: $songsJson, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $HistoryTableTable extends HistoryTable
    with TableInfo<$HistoryTableTable, HistoryTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $HistoryTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _storageKeyMeta = const VerificationMeta(
    'storageKey',
  );
  @override
  late final GeneratedColumn<String> storageKey = GeneratedColumn<String>(
    'storage_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _songIdMeta = const VerificationMeta('songId');
  @override
  late final GeneratedColumn<String> songId = GeneratedColumn<String>(
    'song_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _isCustomMeta = const VerificationMeta(
    'isCustom',
  );
  @override
  late final GeneratedColumn<bool> isCustom = GeneratedColumn<bool>(
    'is_custom',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_custom" IN (0, 1))',
    ),
  );
  static const VerificationMeta _legacyPublicIdMeta = const VerificationMeta(
    'legacyPublicId',
  );
  @override
  late final GeneratedColumn<int> legacyPublicId = GeneratedColumn<int>(
    'legacy_public_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _timestampMsMeta = const VerificationMeta(
    'timestampMs',
  );
  @override
  late final GeneratedColumn<int> timestampMs = GeneratedColumn<int>(
    'timestamp_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    storageKey,
    songId,
    isCustom,
    legacyPublicId,
    timestampMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'history_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<HistoryTableData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('storage_key')) {
      context.handle(
        _storageKeyMeta,
        storageKey.isAcceptableOrUnknown(data['storage_key']!, _storageKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_storageKeyMeta);
    }
    if (data.containsKey('song_id')) {
      context.handle(
        _songIdMeta,
        songId.isAcceptableOrUnknown(data['song_id']!, _songIdMeta),
      );
    } else if (isInserting) {
      context.missing(_songIdMeta);
    }
    if (data.containsKey('is_custom')) {
      context.handle(
        _isCustomMeta,
        isCustom.isAcceptableOrUnknown(data['is_custom']!, _isCustomMeta),
      );
    } else if (isInserting) {
      context.missing(_isCustomMeta);
    }
    if (data.containsKey('legacy_public_id')) {
      context.handle(
        _legacyPublicIdMeta,
        legacyPublicId.isAcceptableOrUnknown(
          data['legacy_public_id']!,
          _legacyPublicIdMeta,
        ),
      );
    }
    if (data.containsKey('timestamp_ms')) {
      context.handle(
        _timestampMsMeta,
        timestampMs.isAcceptableOrUnknown(
          data['timestamp_ms']!,
          _timestampMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_timestampMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {storageKey};
  @override
  HistoryTableData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return HistoryTableData(
      storageKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}storage_key'],
      )!,
      songId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}song_id'],
      )!,
      isCustom: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_custom'],
      )!,
      legacyPublicId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}legacy_public_id'],
      ),
      timestampMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}timestamp_ms'],
      )!,
    );
  }

  @override
  $HistoryTableTable createAlias(String alias) {
    return $HistoryTableTable(attachedDatabase, alias);
  }
}

class HistoryTableData extends DataClass
    implements Insertable<HistoryTableData> {
  final String storageKey;
  final String songId;
  final bool isCustom;
  final int? legacyPublicId;
  final int timestampMs;
  const HistoryTableData({
    required this.storageKey,
    required this.songId,
    required this.isCustom,
    this.legacyPublicId,
    required this.timestampMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['storage_key'] = Variable<String>(storageKey);
    map['song_id'] = Variable<String>(songId);
    map['is_custom'] = Variable<bool>(isCustom);
    if (!nullToAbsent || legacyPublicId != null) {
      map['legacy_public_id'] = Variable<int>(legacyPublicId);
    }
    map['timestamp_ms'] = Variable<int>(timestampMs);
    return map;
  }

  HistoryTableCompanion toCompanion(bool nullToAbsent) {
    return HistoryTableCompanion(
      storageKey: Value(storageKey),
      songId: Value(songId),
      isCustom: Value(isCustom),
      legacyPublicId: legacyPublicId == null && nullToAbsent
          ? const Value.absent()
          : Value(legacyPublicId),
      timestampMs: Value(timestampMs),
    );
  }

  factory HistoryTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return HistoryTableData(
      storageKey: serializer.fromJson<String>(json['storageKey']),
      songId: serializer.fromJson<String>(json['songId']),
      isCustom: serializer.fromJson<bool>(json['isCustom']),
      legacyPublicId: serializer.fromJson<int?>(json['legacyPublicId']),
      timestampMs: serializer.fromJson<int>(json['timestampMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'storageKey': serializer.toJson<String>(storageKey),
      'songId': serializer.toJson<String>(songId),
      'isCustom': serializer.toJson<bool>(isCustom),
      'legacyPublicId': serializer.toJson<int?>(legacyPublicId),
      'timestampMs': serializer.toJson<int>(timestampMs),
    };
  }

  HistoryTableData copyWith({
    String? storageKey,
    String? songId,
    bool? isCustom,
    Value<int?> legacyPublicId = const Value.absent(),
    int? timestampMs,
  }) => HistoryTableData(
    storageKey: storageKey ?? this.storageKey,
    songId: songId ?? this.songId,
    isCustom: isCustom ?? this.isCustom,
    legacyPublicId: legacyPublicId.present
        ? legacyPublicId.value
        : this.legacyPublicId,
    timestampMs: timestampMs ?? this.timestampMs,
  );
  HistoryTableData copyWithCompanion(HistoryTableCompanion data) {
    return HistoryTableData(
      storageKey: data.storageKey.present
          ? data.storageKey.value
          : this.storageKey,
      songId: data.songId.present ? data.songId.value : this.songId,
      isCustom: data.isCustom.present ? data.isCustom.value : this.isCustom,
      legacyPublicId: data.legacyPublicId.present
          ? data.legacyPublicId.value
          : this.legacyPublicId,
      timestampMs: data.timestampMs.present
          ? data.timestampMs.value
          : this.timestampMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('HistoryTableData(')
          ..write('storageKey: $storageKey, ')
          ..write('songId: $songId, ')
          ..write('isCustom: $isCustom, ')
          ..write('legacyPublicId: $legacyPublicId, ')
          ..write('timestampMs: $timestampMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(storageKey, songId, isCustom, legacyPublicId, timestampMs);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is HistoryTableData &&
          other.storageKey == this.storageKey &&
          other.songId == this.songId &&
          other.isCustom == this.isCustom &&
          other.legacyPublicId == this.legacyPublicId &&
          other.timestampMs == this.timestampMs);
}

class HistoryTableCompanion extends UpdateCompanion<HistoryTableData> {
  final Value<String> storageKey;
  final Value<String> songId;
  final Value<bool> isCustom;
  final Value<int?> legacyPublicId;
  final Value<int> timestampMs;
  final Value<int> rowid;
  const HistoryTableCompanion({
    this.storageKey = const Value.absent(),
    this.songId = const Value.absent(),
    this.isCustom = const Value.absent(),
    this.legacyPublicId = const Value.absent(),
    this.timestampMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  HistoryTableCompanion.insert({
    required String storageKey,
    required String songId,
    required bool isCustom,
    this.legacyPublicId = const Value.absent(),
    required int timestampMs,
    this.rowid = const Value.absent(),
  }) : storageKey = Value(storageKey),
       songId = Value(songId),
       isCustom = Value(isCustom),
       timestampMs = Value(timestampMs);
  static Insertable<HistoryTableData> custom({
    Expression<String>? storageKey,
    Expression<String>? songId,
    Expression<bool>? isCustom,
    Expression<int>? legacyPublicId,
    Expression<int>? timestampMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (storageKey != null) 'storage_key': storageKey,
      if (songId != null) 'song_id': songId,
      if (isCustom != null) 'is_custom': isCustom,
      if (legacyPublicId != null) 'legacy_public_id': legacyPublicId,
      if (timestampMs != null) 'timestamp_ms': timestampMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  HistoryTableCompanion copyWith({
    Value<String>? storageKey,
    Value<String>? songId,
    Value<bool>? isCustom,
    Value<int?>? legacyPublicId,
    Value<int>? timestampMs,
    Value<int>? rowid,
  }) {
    return HistoryTableCompanion(
      storageKey: storageKey ?? this.storageKey,
      songId: songId ?? this.songId,
      isCustom: isCustom ?? this.isCustom,
      legacyPublicId: legacyPublicId ?? this.legacyPublicId,
      timestampMs: timestampMs ?? this.timestampMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (storageKey.present) {
      map['storage_key'] = Variable<String>(storageKey.value);
    }
    if (songId.present) {
      map['song_id'] = Variable<String>(songId.value);
    }
    if (isCustom.present) {
      map['is_custom'] = Variable<bool>(isCustom.value);
    }
    if (legacyPublicId.present) {
      map['legacy_public_id'] = Variable<int>(legacyPublicId.value);
    }
    if (timestampMs.present) {
      map['timestamp_ms'] = Variable<int>(timestampMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('HistoryTableCompanion(')
          ..write('storageKey: $storageKey, ')
          ..write('songId: $songId, ')
          ..write('isCustom: $isCustom, ')
          ..write('legacyPublicId: $legacyPublicId, ')
          ..write('timestampMs: $timestampMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SongTweaksTableTable extends SongTweaksTable
    with TableInfo<$SongTweaksTableTable, SongTweaksTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SongTweaksTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _storageKeyMeta = const VerificationMeta(
    'storageKey',
  );
  @override
  late final GeneratedColumn<String> storageKey = GeneratedColumn<String>(
    'storage_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _songIdMeta = const VerificationMeta('songId');
  @override
  late final GeneratedColumn<String> songId = GeneratedColumn<String>(
    'song_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _isCustomMeta = const VerificationMeta(
    'isCustom',
  );
  @override
  late final GeneratedColumn<bool> isCustom = GeneratedColumn<bool>(
    'is_custom',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_custom" IN (0, 1))',
    ),
  );
  static const VerificationMeta _legacyPublicIdMeta = const VerificationMeta(
    'legacyPublicId',
  );
  @override
  late final GeneratedColumn<int> legacyPublicId = GeneratedColumn<int>(
    'legacy_public_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _transpositionMeta = const VerificationMeta(
    'transposition',
  );
  @override
  late final GeneratedColumn<int> transposition = GeneratedColumn<int>(
    'transposition',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _capoMeta = const VerificationMeta('capo');
  @override
  late final GeneratedColumn<int> capo = GeneratedColumn<int>(
    'capo',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _autoscrollSpeedMeta = const VerificationMeta(
    'autoscrollSpeed',
  );
  @override
  late final GeneratedColumn<double> autoscrollSpeed = GeneratedColumn<double>(
    'autoscroll_speed',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    storageKey,
    songId,
    isCustom,
    legacyPublicId,
    transposition,
    capo,
    autoscrollSpeed,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'song_tweaks_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<SongTweaksTableData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('storage_key')) {
      context.handle(
        _storageKeyMeta,
        storageKey.isAcceptableOrUnknown(data['storage_key']!, _storageKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_storageKeyMeta);
    }
    if (data.containsKey('song_id')) {
      context.handle(
        _songIdMeta,
        songId.isAcceptableOrUnknown(data['song_id']!, _songIdMeta),
      );
    } else if (isInserting) {
      context.missing(_songIdMeta);
    }
    if (data.containsKey('is_custom')) {
      context.handle(
        _isCustomMeta,
        isCustom.isAcceptableOrUnknown(data['is_custom']!, _isCustomMeta),
      );
    } else if (isInserting) {
      context.missing(_isCustomMeta);
    }
    if (data.containsKey('legacy_public_id')) {
      context.handle(
        _legacyPublicIdMeta,
        legacyPublicId.isAcceptableOrUnknown(
          data['legacy_public_id']!,
          _legacyPublicIdMeta,
        ),
      );
    }
    if (data.containsKey('transposition')) {
      context.handle(
        _transpositionMeta,
        transposition.isAcceptableOrUnknown(
          data['transposition']!,
          _transpositionMeta,
        ),
      );
    }
    if (data.containsKey('capo')) {
      context.handle(
        _capoMeta,
        capo.isAcceptableOrUnknown(data['capo']!, _capoMeta),
      );
    }
    if (data.containsKey('autoscroll_speed')) {
      context.handle(
        _autoscrollSpeedMeta,
        autoscrollSpeed.isAcceptableOrUnknown(
          data['autoscroll_speed']!,
          _autoscrollSpeedMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {storageKey};
  @override
  SongTweaksTableData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SongTweaksTableData(
      storageKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}storage_key'],
      )!,
      songId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}song_id'],
      )!,
      isCustom: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_custom'],
      )!,
      legacyPublicId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}legacy_public_id'],
      ),
      transposition: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}transposition'],
      )!,
      capo: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}capo'],
      ),
      autoscrollSpeed: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}autoscroll_speed'],
      ),
    );
  }

  @override
  $SongTweaksTableTable createAlias(String alias) {
    return $SongTweaksTableTable(attachedDatabase, alias);
  }
}

class SongTweaksTableData extends DataClass
    implements Insertable<SongTweaksTableData> {
  final String storageKey;
  final String songId;
  final bool isCustom;
  final int? legacyPublicId;
  final int transposition;
  final int? capo;
  final double? autoscrollSpeed;
  const SongTweaksTableData({
    required this.storageKey,
    required this.songId,
    required this.isCustom,
    this.legacyPublicId,
    required this.transposition,
    this.capo,
    this.autoscrollSpeed,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['storage_key'] = Variable<String>(storageKey);
    map['song_id'] = Variable<String>(songId);
    map['is_custom'] = Variable<bool>(isCustom);
    if (!nullToAbsent || legacyPublicId != null) {
      map['legacy_public_id'] = Variable<int>(legacyPublicId);
    }
    map['transposition'] = Variable<int>(transposition);
    if (!nullToAbsent || capo != null) {
      map['capo'] = Variable<int>(capo);
    }
    if (!nullToAbsent || autoscrollSpeed != null) {
      map['autoscroll_speed'] = Variable<double>(autoscrollSpeed);
    }
    return map;
  }

  SongTweaksTableCompanion toCompanion(bool nullToAbsent) {
    return SongTweaksTableCompanion(
      storageKey: Value(storageKey),
      songId: Value(songId),
      isCustom: Value(isCustom),
      legacyPublicId: legacyPublicId == null && nullToAbsent
          ? const Value.absent()
          : Value(legacyPublicId),
      transposition: Value(transposition),
      capo: capo == null && nullToAbsent ? const Value.absent() : Value(capo),
      autoscrollSpeed: autoscrollSpeed == null && nullToAbsent
          ? const Value.absent()
          : Value(autoscrollSpeed),
    );
  }

  factory SongTweaksTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SongTweaksTableData(
      storageKey: serializer.fromJson<String>(json['storageKey']),
      songId: serializer.fromJson<String>(json['songId']),
      isCustom: serializer.fromJson<bool>(json['isCustom']),
      legacyPublicId: serializer.fromJson<int?>(json['legacyPublicId']),
      transposition: serializer.fromJson<int>(json['transposition']),
      capo: serializer.fromJson<int?>(json['capo']),
      autoscrollSpeed: serializer.fromJson<double?>(json['autoscrollSpeed']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'storageKey': serializer.toJson<String>(storageKey),
      'songId': serializer.toJson<String>(songId),
      'isCustom': serializer.toJson<bool>(isCustom),
      'legacyPublicId': serializer.toJson<int?>(legacyPublicId),
      'transposition': serializer.toJson<int>(transposition),
      'capo': serializer.toJson<int?>(capo),
      'autoscrollSpeed': serializer.toJson<double?>(autoscrollSpeed),
    };
  }

  SongTweaksTableData copyWith({
    String? storageKey,
    String? songId,
    bool? isCustom,
    Value<int?> legacyPublicId = const Value.absent(),
    int? transposition,
    Value<int?> capo = const Value.absent(),
    Value<double?> autoscrollSpeed = const Value.absent(),
  }) => SongTweaksTableData(
    storageKey: storageKey ?? this.storageKey,
    songId: songId ?? this.songId,
    isCustom: isCustom ?? this.isCustom,
    legacyPublicId: legacyPublicId.present
        ? legacyPublicId.value
        : this.legacyPublicId,
    transposition: transposition ?? this.transposition,
    capo: capo.present ? capo.value : this.capo,
    autoscrollSpeed: autoscrollSpeed.present
        ? autoscrollSpeed.value
        : this.autoscrollSpeed,
  );
  SongTweaksTableData copyWithCompanion(SongTweaksTableCompanion data) {
    return SongTweaksTableData(
      storageKey: data.storageKey.present
          ? data.storageKey.value
          : this.storageKey,
      songId: data.songId.present ? data.songId.value : this.songId,
      isCustom: data.isCustom.present ? data.isCustom.value : this.isCustom,
      legacyPublicId: data.legacyPublicId.present
          ? data.legacyPublicId.value
          : this.legacyPublicId,
      transposition: data.transposition.present
          ? data.transposition.value
          : this.transposition,
      capo: data.capo.present ? data.capo.value : this.capo,
      autoscrollSpeed: data.autoscrollSpeed.present
          ? data.autoscrollSpeed.value
          : this.autoscrollSpeed,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SongTweaksTableData(')
          ..write('storageKey: $storageKey, ')
          ..write('songId: $songId, ')
          ..write('isCustom: $isCustom, ')
          ..write('legacyPublicId: $legacyPublicId, ')
          ..write('transposition: $transposition, ')
          ..write('capo: $capo, ')
          ..write('autoscrollSpeed: $autoscrollSpeed')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    storageKey,
    songId,
    isCustom,
    legacyPublicId,
    transposition,
    capo,
    autoscrollSpeed,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SongTweaksTableData &&
          other.storageKey == this.storageKey &&
          other.songId == this.songId &&
          other.isCustom == this.isCustom &&
          other.legacyPublicId == this.legacyPublicId &&
          other.transposition == this.transposition &&
          other.capo == this.capo &&
          other.autoscrollSpeed == this.autoscrollSpeed);
}

class SongTweaksTableCompanion extends UpdateCompanion<SongTweaksTableData> {
  final Value<String> storageKey;
  final Value<String> songId;
  final Value<bool> isCustom;
  final Value<int?> legacyPublicId;
  final Value<int> transposition;
  final Value<int?> capo;
  final Value<double?> autoscrollSpeed;
  final Value<int> rowid;
  const SongTweaksTableCompanion({
    this.storageKey = const Value.absent(),
    this.songId = const Value.absent(),
    this.isCustom = const Value.absent(),
    this.legacyPublicId = const Value.absent(),
    this.transposition = const Value.absent(),
    this.capo = const Value.absent(),
    this.autoscrollSpeed = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SongTweaksTableCompanion.insert({
    required String storageKey,
    required String songId,
    required bool isCustom,
    this.legacyPublicId = const Value.absent(),
    this.transposition = const Value.absent(),
    this.capo = const Value.absent(),
    this.autoscrollSpeed = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : storageKey = Value(storageKey),
       songId = Value(songId),
       isCustom = Value(isCustom);
  static Insertable<SongTweaksTableData> custom({
    Expression<String>? storageKey,
    Expression<String>? songId,
    Expression<bool>? isCustom,
    Expression<int>? legacyPublicId,
    Expression<int>? transposition,
    Expression<int>? capo,
    Expression<double>? autoscrollSpeed,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (storageKey != null) 'storage_key': storageKey,
      if (songId != null) 'song_id': songId,
      if (isCustom != null) 'is_custom': isCustom,
      if (legacyPublicId != null) 'legacy_public_id': legacyPublicId,
      if (transposition != null) 'transposition': transposition,
      if (capo != null) 'capo': capo,
      if (autoscrollSpeed != null) 'autoscroll_speed': autoscrollSpeed,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SongTweaksTableCompanion copyWith({
    Value<String>? storageKey,
    Value<String>? songId,
    Value<bool>? isCustom,
    Value<int?>? legacyPublicId,
    Value<int>? transposition,
    Value<int?>? capo,
    Value<double?>? autoscrollSpeed,
    Value<int>? rowid,
  }) {
    return SongTweaksTableCompanion(
      storageKey: storageKey ?? this.storageKey,
      songId: songId ?? this.songId,
      isCustom: isCustom ?? this.isCustom,
      legacyPublicId: legacyPublicId ?? this.legacyPublicId,
      transposition: transposition ?? this.transposition,
      capo: capo ?? this.capo,
      autoscrollSpeed: autoscrollSpeed ?? this.autoscrollSpeed,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (storageKey.present) {
      map['storage_key'] = Variable<String>(storageKey.value);
    }
    if (songId.present) {
      map['song_id'] = Variable<String>(songId.value);
    }
    if (isCustom.present) {
      map['is_custom'] = Variable<bool>(isCustom.value);
    }
    if (legacyPublicId.present) {
      map['legacy_public_id'] = Variable<int>(legacyPublicId.value);
    }
    if (transposition.present) {
      map['transposition'] = Variable<int>(transposition.value);
    }
    if (capo.present) {
      map['capo'] = Variable<int>(capo.value);
    }
    if (autoscrollSpeed.present) {
      map['autoscroll_speed'] = Variable<double>(autoscrollSpeed.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SongTweaksTableCompanion(')
          ..write('storageKey: $storageKey, ')
          ..write('songId: $songId, ')
          ..write('isCustom: $isCustom, ')
          ..write('legacyPublicId: $legacyPublicId, ')
          ..write('transposition: $transposition, ')
          ..write('capo: $capo, ')
          ..write('autoscrollSpeed: $autoscrollSpeed, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $KeyValueStoreTableTable extends KeyValueStoreTable
    with TableInfo<$KeyValueStoreTableTable, KeyValueStoreTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $KeyValueStoreTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueJsonMeta = const VerificationMeta(
    'valueJson',
  );
  @override
  late final GeneratedColumn<String> valueJson = GeneratedColumn<String>(
    'value_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, valueJson];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'key_value_store_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<KeyValueStoreTableData> instance, {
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
    if (data.containsKey('value_json')) {
      context.handle(
        _valueJsonMeta,
        valueJson.isAcceptableOrUnknown(data['value_json']!, _valueJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_valueJsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  KeyValueStoreTableData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return KeyValueStoreTableData(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      valueJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value_json'],
      )!,
    );
  }

  @override
  $KeyValueStoreTableTable createAlias(String alias) {
    return $KeyValueStoreTableTable(attachedDatabase, alias);
  }
}

class KeyValueStoreTableData extends DataClass
    implements Insertable<KeyValueStoreTableData> {
  final String key;
  final String valueJson;
  const KeyValueStoreTableData({required this.key, required this.valueJson});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value_json'] = Variable<String>(valueJson);
    return map;
  }

  KeyValueStoreTableCompanion toCompanion(bool nullToAbsent) {
    return KeyValueStoreTableCompanion(
      key: Value(key),
      valueJson: Value(valueJson),
    );
  }

  factory KeyValueStoreTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return KeyValueStoreTableData(
      key: serializer.fromJson<String>(json['key']),
      valueJson: serializer.fromJson<String>(json['valueJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'valueJson': serializer.toJson<String>(valueJson),
    };
  }

  KeyValueStoreTableData copyWith({String? key, String? valueJson}) =>
      KeyValueStoreTableData(
        key: key ?? this.key,
        valueJson: valueJson ?? this.valueJson,
      );
  KeyValueStoreTableData copyWithCompanion(KeyValueStoreTableCompanion data) {
    return KeyValueStoreTableData(
      key: data.key.present ? data.key.value : this.key,
      valueJson: data.valueJson.present ? data.valueJson.value : this.valueJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('KeyValueStoreTableData(')
          ..write('key: $key, ')
          ..write('valueJson: $valueJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, valueJson);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is KeyValueStoreTableData &&
          other.key == this.key &&
          other.valueJson == this.valueJson);
}

class KeyValueStoreTableCompanion
    extends UpdateCompanion<KeyValueStoreTableData> {
  final Value<String> key;
  final Value<String> valueJson;
  final Value<int> rowid;
  const KeyValueStoreTableCompanion({
    this.key = const Value.absent(),
    this.valueJson = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  KeyValueStoreTableCompanion.insert({
    required String key,
    required String valueJson,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       valueJson = Value(valueJson);
  static Insertable<KeyValueStoreTableData> custom({
    Expression<String>? key,
    Expression<String>? valueJson,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (valueJson != null) 'value_json': valueJson,
      if (rowid != null) 'rowid': rowid,
    });
  }

  KeyValueStoreTableCompanion copyWith({
    Value<String>? key,
    Value<String>? valueJson,
    Value<int>? rowid,
  }) {
    return KeyValueStoreTableCompanion(
      key: key ?? this.key,
      valueJson: valueJson ?? this.valueJson,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (valueJson.present) {
      map['value_json'] = Variable<String>(valueJson.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('KeyValueStoreTableCompanion(')
          ..write('key: $key, ')
          ..write('valueJson: $valueJson, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$SongbookDatabase extends GeneratedDatabase {
  _$SongbookDatabase(QueryExecutor e) : super(e);
  $SongbookDatabaseManager get managers => $SongbookDatabaseManager(this);
  late final $CatalogSongsTable catalogSongs = $CatalogSongsTable(this);
  late final $CatalogArtistsTable catalogArtists = $CatalogArtistsTable(this);
  late final $CustomSongsTableTable customSongsTable = $CustomSongsTableTable(
    this,
  );
  late final $FavouritesTableTable favouritesTable = $FavouritesTableTable(
    this,
  );
  late final $PlaylistsTableTable playlistsTable = $PlaylistsTableTable(this);
  late final $HistoryTableTable historyTable = $HistoryTableTable(this);
  late final $SongTweaksTableTable songTweaksTable = $SongTweaksTableTable(
    this,
  );
  late final $KeyValueStoreTableTable keyValueStoreTable =
      $KeyValueStoreTableTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    catalogSongs,
    catalogArtists,
    customSongsTable,
    favouritesTable,
    playlistsTable,
    historyTable,
    songTweaksTable,
    keyValueStoreTable,
  ];
}

typedef $$CatalogSongsTableCreateCompanionBuilder =
    CatalogSongsCompanion Function({
      required String id,
      Value<int?> legacyId,
      required String title,
      Value<double?> rank,
      Value<String?> defaultVersionId,
      required String artistsJson,
      required String metadataJson,
      required String versionsJson,
      Value<String?> createdAtIso,
      Value<String?> updatedAtIso,
      Value<int> rowid,
    });
typedef $$CatalogSongsTableUpdateCompanionBuilder =
    CatalogSongsCompanion Function({
      Value<String> id,
      Value<int?> legacyId,
      Value<String> title,
      Value<double?> rank,
      Value<String?> defaultVersionId,
      Value<String> artistsJson,
      Value<String> metadataJson,
      Value<String> versionsJson,
      Value<String?> createdAtIso,
      Value<String?> updatedAtIso,
      Value<int> rowid,
    });

class $$CatalogSongsTableFilterComposer
    extends Composer<_$SongbookDatabase, $CatalogSongsTable> {
  $$CatalogSongsTableFilterComposer({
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

  ColumnFilters<int> get legacyId => $composableBuilder(
    column: $table.legacyId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get rank => $composableBuilder(
    column: $table.rank,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get defaultVersionId => $composableBuilder(
    column: $table.defaultVersionId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get artistsJson => $composableBuilder(
    column: $table.artistsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get metadataJson => $composableBuilder(
    column: $table.metadataJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get versionsJson => $composableBuilder(
    column: $table.versionsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdAtIso => $composableBuilder(
    column: $table.createdAtIso,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get updatedAtIso => $composableBuilder(
    column: $table.updatedAtIso,
    builder: (column) => ColumnFilters(column),
  );
}

class $$CatalogSongsTableOrderingComposer
    extends Composer<_$SongbookDatabase, $CatalogSongsTable> {
  $$CatalogSongsTableOrderingComposer({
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

  ColumnOrderings<int> get legacyId => $composableBuilder(
    column: $table.legacyId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get rank => $composableBuilder(
    column: $table.rank,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get defaultVersionId => $composableBuilder(
    column: $table.defaultVersionId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get artistsJson => $composableBuilder(
    column: $table.artistsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get metadataJson => $composableBuilder(
    column: $table.metadataJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get versionsJson => $composableBuilder(
    column: $table.versionsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdAtIso => $composableBuilder(
    column: $table.createdAtIso,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get updatedAtIso => $composableBuilder(
    column: $table.updatedAtIso,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CatalogSongsTableAnnotationComposer
    extends Composer<_$SongbookDatabase, $CatalogSongsTable> {
  $$CatalogSongsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get legacyId =>
      $composableBuilder(column: $table.legacyId, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<double> get rank =>
      $composableBuilder(column: $table.rank, builder: (column) => column);

  GeneratedColumn<String> get defaultVersionId => $composableBuilder(
    column: $table.defaultVersionId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get artistsJson => $composableBuilder(
    column: $table.artistsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get metadataJson => $composableBuilder(
    column: $table.metadataJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get versionsJson => $composableBuilder(
    column: $table.versionsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get createdAtIso => $composableBuilder(
    column: $table.createdAtIso,
    builder: (column) => column,
  );

  GeneratedColumn<String> get updatedAtIso => $composableBuilder(
    column: $table.updatedAtIso,
    builder: (column) => column,
  );
}

class $$CatalogSongsTableTableManager
    extends
        RootTableManager<
          _$SongbookDatabase,
          $CatalogSongsTable,
          CatalogSong,
          $$CatalogSongsTableFilterComposer,
          $$CatalogSongsTableOrderingComposer,
          $$CatalogSongsTableAnnotationComposer,
          $$CatalogSongsTableCreateCompanionBuilder,
          $$CatalogSongsTableUpdateCompanionBuilder,
          (
            CatalogSong,
            BaseReferences<_$SongbookDatabase, $CatalogSongsTable, CatalogSong>,
          ),
          CatalogSong,
          PrefetchHooks Function()
        > {
  $$CatalogSongsTableTableManager(
    _$SongbookDatabase db,
    $CatalogSongsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CatalogSongsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CatalogSongsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CatalogSongsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<int?> legacyId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<double?> rank = const Value.absent(),
                Value<String?> defaultVersionId = const Value.absent(),
                Value<String> artistsJson = const Value.absent(),
                Value<String> metadataJson = const Value.absent(),
                Value<String> versionsJson = const Value.absent(),
                Value<String?> createdAtIso = const Value.absent(),
                Value<String?> updatedAtIso = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CatalogSongsCompanion(
                id: id,
                legacyId: legacyId,
                title: title,
                rank: rank,
                defaultVersionId: defaultVersionId,
                artistsJson: artistsJson,
                metadataJson: metadataJson,
                versionsJson: versionsJson,
                createdAtIso: createdAtIso,
                updatedAtIso: updatedAtIso,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                Value<int?> legacyId = const Value.absent(),
                required String title,
                Value<double?> rank = const Value.absent(),
                Value<String?> defaultVersionId = const Value.absent(),
                required String artistsJson,
                required String metadataJson,
                required String versionsJson,
                Value<String?> createdAtIso = const Value.absent(),
                Value<String?> updatedAtIso = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CatalogSongsCompanion.insert(
                id: id,
                legacyId: legacyId,
                title: title,
                rank: rank,
                defaultVersionId: defaultVersionId,
                artistsJson: artistsJson,
                metadataJson: metadataJson,
                versionsJson: versionsJson,
                createdAtIso: createdAtIso,
                updatedAtIso: updatedAtIso,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CatalogSongsTable, CatalogSong>(table),
                  BaseReferences<
                    _$SongbookDatabase,
                    $CatalogSongsTable,
                    CatalogSong
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CatalogSongsTableProcessedTableManager =
    ProcessedTableManager<
      _$SongbookDatabase,
      $CatalogSongsTable,
      CatalogSong,
      $$CatalogSongsTableFilterComposer,
      $$CatalogSongsTableOrderingComposer,
      $$CatalogSongsTableAnnotationComposer,
      $$CatalogSongsTableCreateCompanionBuilder,
      $$CatalogSongsTableUpdateCompanionBuilder,
      (
        CatalogSong,
        BaseReferences<_$SongbookDatabase, $CatalogSongsTable, CatalogSong>,
      ),
      CatalogSong,
      PrefetchHooks Function()
    >;
typedef $$CatalogArtistsTableCreateCompanionBuilder =
    CatalogArtistsCompanion Function({
      required String id,
      Value<int?> legacyId,
      required String name,
      Value<int> rowid,
    });
typedef $$CatalogArtistsTableUpdateCompanionBuilder =
    CatalogArtistsCompanion Function({
      Value<String> id,
      Value<int?> legacyId,
      Value<String> name,
      Value<int> rowid,
    });

class $$CatalogArtistsTableFilterComposer
    extends Composer<_$SongbookDatabase, $CatalogArtistsTable> {
  $$CatalogArtistsTableFilterComposer({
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

  ColumnFilters<int> get legacyId => $composableBuilder(
    column: $table.legacyId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );
}

class $$CatalogArtistsTableOrderingComposer
    extends Composer<_$SongbookDatabase, $CatalogArtistsTable> {
  $$CatalogArtistsTableOrderingComposer({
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

  ColumnOrderings<int> get legacyId => $composableBuilder(
    column: $table.legacyId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CatalogArtistsTableAnnotationComposer
    extends Composer<_$SongbookDatabase, $CatalogArtistsTable> {
  $$CatalogArtistsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get legacyId =>
      $composableBuilder(column: $table.legacyId, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);
}

class $$CatalogArtistsTableTableManager
    extends
        RootTableManager<
          _$SongbookDatabase,
          $CatalogArtistsTable,
          CatalogArtist,
          $$CatalogArtistsTableFilterComposer,
          $$CatalogArtistsTableOrderingComposer,
          $$CatalogArtistsTableAnnotationComposer,
          $$CatalogArtistsTableCreateCompanionBuilder,
          $$CatalogArtistsTableUpdateCompanionBuilder,
          (
            CatalogArtist,
            BaseReferences<
              _$SongbookDatabase,
              $CatalogArtistsTable,
              CatalogArtist
            >,
          ),
          CatalogArtist,
          PrefetchHooks Function()
        > {
  $$CatalogArtistsTableTableManager(
    _$SongbookDatabase db,
    $CatalogArtistsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CatalogArtistsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CatalogArtistsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CatalogArtistsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<int?> legacyId = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CatalogArtistsCompanion(
                id: id,
                legacyId: legacyId,
                name: name,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                Value<int?> legacyId = const Value.absent(),
                required String name,
                Value<int> rowid = const Value.absent(),
              }) => CatalogArtistsCompanion.insert(
                id: id,
                legacyId: legacyId,
                name: name,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CatalogArtistsTable, CatalogArtist>(table),
                  BaseReferences<
                    _$SongbookDatabase,
                    $CatalogArtistsTable,
                    CatalogArtist
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CatalogArtistsTableProcessedTableManager =
    ProcessedTableManager<
      _$SongbookDatabase,
      $CatalogArtistsTable,
      CatalogArtist,
      $$CatalogArtistsTableFilterComposer,
      $$CatalogArtistsTableOrderingComposer,
      $$CatalogArtistsTableAnnotationComposer,
      $$CatalogArtistsTableCreateCompanionBuilder,
      $$CatalogArtistsTableUpdateCompanionBuilder,
      (
        CatalogArtist,
        BaseReferences<_$SongbookDatabase, $CatalogArtistsTable, CatalogArtist>,
      ),
      CatalogArtist,
      PrefetchHooks Function()
    >;
typedef $$CustomSongsTableTableCreateCompanionBuilder =
    CustomSongsTableCompanion Function({
      required String id,
      required String title,
      Value<String?> artist,
      Value<String?> folder,
      Value<int> updateTimeMs,
      required String payloadJson,
      Value<int> rowid,
    });
typedef $$CustomSongsTableTableUpdateCompanionBuilder =
    CustomSongsTableCompanion Function({
      Value<String> id,
      Value<String> title,
      Value<String?> artist,
      Value<String?> folder,
      Value<int> updateTimeMs,
      Value<String> payloadJson,
      Value<int> rowid,
    });

class $$CustomSongsTableTableFilterComposer
    extends Composer<_$SongbookDatabase, $CustomSongsTableTable> {
  $$CustomSongsTableTableFilterComposer({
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

  ColumnFilters<String> get artist => $composableBuilder(
    column: $table.artist,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get folder => $composableBuilder(
    column: $table.folder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updateTimeMs => $composableBuilder(
    column: $table.updateTimeMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnFilters(column),
  );
}

class $$CustomSongsTableTableOrderingComposer
    extends Composer<_$SongbookDatabase, $CustomSongsTableTable> {
  $$CustomSongsTableTableOrderingComposer({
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

  ColumnOrderings<String> get artist => $composableBuilder(
    column: $table.artist,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get folder => $composableBuilder(
    column: $table.folder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updateTimeMs => $composableBuilder(
    column: $table.updateTimeMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CustomSongsTableTableAnnotationComposer
    extends Composer<_$SongbookDatabase, $CustomSongsTableTable> {
  $$CustomSongsTableTableAnnotationComposer({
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

  GeneratedColumn<String> get artist =>
      $composableBuilder(column: $table.artist, builder: (column) => column);

  GeneratedColumn<String> get folder =>
      $composableBuilder(column: $table.folder, builder: (column) => column);

  GeneratedColumn<int> get updateTimeMs => $composableBuilder(
    column: $table.updateTimeMs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => column,
  );
}

class $$CustomSongsTableTableTableManager
    extends
        RootTableManager<
          _$SongbookDatabase,
          $CustomSongsTableTable,
          CustomSongsTableData,
          $$CustomSongsTableTableFilterComposer,
          $$CustomSongsTableTableOrderingComposer,
          $$CustomSongsTableTableAnnotationComposer,
          $$CustomSongsTableTableCreateCompanionBuilder,
          $$CustomSongsTableTableUpdateCompanionBuilder,
          (
            CustomSongsTableData,
            BaseReferences<
              _$SongbookDatabase,
              $CustomSongsTableTable,
              CustomSongsTableData
            >,
          ),
          CustomSongsTableData,
          PrefetchHooks Function()
        > {
  $$CustomSongsTableTableTableManager(
    _$SongbookDatabase db,
    $CustomSongsTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CustomSongsTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CustomSongsTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CustomSongsTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String?> artist = const Value.absent(),
                Value<String?> folder = const Value.absent(),
                Value<int> updateTimeMs = const Value.absent(),
                Value<String> payloadJson = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CustomSongsTableCompanion(
                id: id,
                title: title,
                artist: artist,
                folder: folder,
                updateTimeMs: updateTimeMs,
                payloadJson: payloadJson,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String title,
                Value<String?> artist = const Value.absent(),
                Value<String?> folder = const Value.absent(),
                Value<int> updateTimeMs = const Value.absent(),
                required String payloadJson,
                Value<int> rowid = const Value.absent(),
              }) => CustomSongsTableCompanion.insert(
                id: id,
                title: title,
                artist: artist,
                folder: folder,
                updateTimeMs: updateTimeMs,
                payloadJson: payloadJson,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CustomSongsTableTable, CustomSongsTableData>(
                    table,
                  ),
                  BaseReferences<
                    _$SongbookDatabase,
                    $CustomSongsTableTable,
                    CustomSongsTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CustomSongsTableTableProcessedTableManager =
    ProcessedTableManager<
      _$SongbookDatabase,
      $CustomSongsTableTable,
      CustomSongsTableData,
      $$CustomSongsTableTableFilterComposer,
      $$CustomSongsTableTableOrderingComposer,
      $$CustomSongsTableTableAnnotationComposer,
      $$CustomSongsTableTableCreateCompanionBuilder,
      $$CustomSongsTableTableUpdateCompanionBuilder,
      (
        CustomSongsTableData,
        BaseReferences<
          _$SongbookDatabase,
          $CustomSongsTableTable,
          CustomSongsTableData
        >,
      ),
      CustomSongsTableData,
      PrefetchHooks Function()
    >;
typedef $$FavouritesTableTableCreateCompanionBuilder =
    FavouritesTableCompanion Function({
      required String storageKey,
      required String songId,
      required bool isCustom,
      Value<int?> legacyPublicId,
      Value<int> sortOrder,
      Value<int> rowid,
    });
typedef $$FavouritesTableTableUpdateCompanionBuilder =
    FavouritesTableCompanion Function({
      Value<String> storageKey,
      Value<String> songId,
      Value<bool> isCustom,
      Value<int?> legacyPublicId,
      Value<int> sortOrder,
      Value<int> rowid,
    });

class $$FavouritesTableTableFilterComposer
    extends Composer<_$SongbookDatabase, $FavouritesTableTable> {
  $$FavouritesTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get storageKey => $composableBuilder(
    column: $table.storageKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get songId => $composableBuilder(
    column: $table.songId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isCustom => $composableBuilder(
    column: $table.isCustom,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get legacyPublicId => $composableBuilder(
    column: $table.legacyPublicId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FavouritesTableTableOrderingComposer
    extends Composer<_$SongbookDatabase, $FavouritesTableTable> {
  $$FavouritesTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get storageKey => $composableBuilder(
    column: $table.storageKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get songId => $composableBuilder(
    column: $table.songId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isCustom => $composableBuilder(
    column: $table.isCustom,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get legacyPublicId => $composableBuilder(
    column: $table.legacyPublicId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FavouritesTableTableAnnotationComposer
    extends Composer<_$SongbookDatabase, $FavouritesTableTable> {
  $$FavouritesTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get storageKey => $composableBuilder(
    column: $table.storageKey,
    builder: (column) => column,
  );

  GeneratedColumn<String> get songId =>
      $composableBuilder(column: $table.songId, builder: (column) => column);

  GeneratedColumn<bool> get isCustom =>
      $composableBuilder(column: $table.isCustom, builder: (column) => column);

  GeneratedColumn<int> get legacyPublicId => $composableBuilder(
    column: $table.legacyPublicId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);
}

class $$FavouritesTableTableTableManager
    extends
        RootTableManager<
          _$SongbookDatabase,
          $FavouritesTableTable,
          FavouritesTableData,
          $$FavouritesTableTableFilterComposer,
          $$FavouritesTableTableOrderingComposer,
          $$FavouritesTableTableAnnotationComposer,
          $$FavouritesTableTableCreateCompanionBuilder,
          $$FavouritesTableTableUpdateCompanionBuilder,
          (
            FavouritesTableData,
            BaseReferences<
              _$SongbookDatabase,
              $FavouritesTableTable,
              FavouritesTableData
            >,
          ),
          FavouritesTableData,
          PrefetchHooks Function()
        > {
  $$FavouritesTableTableTableManager(
    _$SongbookDatabase db,
    $FavouritesTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FavouritesTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FavouritesTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FavouritesTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> storageKey = const Value.absent(),
                Value<String> songId = const Value.absent(),
                Value<bool> isCustom = const Value.absent(),
                Value<int?> legacyPublicId = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FavouritesTableCompanion(
                storageKey: storageKey,
                songId: songId,
                isCustom: isCustom,
                legacyPublicId: legacyPublicId,
                sortOrder: sortOrder,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String storageKey,
                required String songId,
                required bool isCustom,
                Value<int?> legacyPublicId = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FavouritesTableCompanion.insert(
                storageKey: storageKey,
                songId: songId,
                isCustom: isCustom,
                legacyPublicId: legacyPublicId,
                sortOrder: sortOrder,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$FavouritesTableTable, FavouritesTableData>(
                    table,
                  ),
                  BaseReferences<
                    _$SongbookDatabase,
                    $FavouritesTableTable,
                    FavouritesTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FavouritesTableTableProcessedTableManager =
    ProcessedTableManager<
      _$SongbookDatabase,
      $FavouritesTableTable,
      FavouritesTableData,
      $$FavouritesTableTableFilterComposer,
      $$FavouritesTableTableOrderingComposer,
      $$FavouritesTableTableAnnotationComposer,
      $$FavouritesTableTableCreateCompanionBuilder,
      $$FavouritesTableTableUpdateCompanionBuilder,
      (
        FavouritesTableData,
        BaseReferences<
          _$SongbookDatabase,
          $FavouritesTableTable,
          FavouritesTableData
        >,
      ),
      FavouritesTableData,
      PrefetchHooks Function()
    >;
typedef $$PlaylistsTableTableCreateCompanionBuilder =
    PlaylistsTableCompanion Function({
      required String id,
      required String name,
      required String songsJson,
      Value<int> sortOrder,
      Value<int> rowid,
    });
typedef $$PlaylistsTableTableUpdateCompanionBuilder =
    PlaylistsTableCompanion Function({
      Value<String> id,
      Value<String> name,
      Value<String> songsJson,
      Value<int> sortOrder,
      Value<int> rowid,
    });

class $$PlaylistsTableTableFilterComposer
    extends Composer<_$SongbookDatabase, $PlaylistsTableTable> {
  $$PlaylistsTableTableFilterComposer({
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

  ColumnFilters<String> get songsJson => $composableBuilder(
    column: $table.songsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PlaylistsTableTableOrderingComposer
    extends Composer<_$SongbookDatabase, $PlaylistsTableTable> {
  $$PlaylistsTableTableOrderingComposer({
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

  ColumnOrderings<String> get songsJson => $composableBuilder(
    column: $table.songsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PlaylistsTableTableAnnotationComposer
    extends Composer<_$SongbookDatabase, $PlaylistsTableTable> {
  $$PlaylistsTableTableAnnotationComposer({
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

  GeneratedColumn<String> get songsJson =>
      $composableBuilder(column: $table.songsJson, builder: (column) => column);

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);
}

class $$PlaylistsTableTableTableManager
    extends
        RootTableManager<
          _$SongbookDatabase,
          $PlaylistsTableTable,
          PlaylistsTableData,
          $$PlaylistsTableTableFilterComposer,
          $$PlaylistsTableTableOrderingComposer,
          $$PlaylistsTableTableAnnotationComposer,
          $$PlaylistsTableTableCreateCompanionBuilder,
          $$PlaylistsTableTableUpdateCompanionBuilder,
          (
            PlaylistsTableData,
            BaseReferences<
              _$SongbookDatabase,
              $PlaylistsTableTable,
              PlaylistsTableData
            >,
          ),
          PlaylistsTableData,
          PrefetchHooks Function()
        > {
  $$PlaylistsTableTableTableManager(
    _$SongbookDatabase db,
    $PlaylistsTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PlaylistsTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PlaylistsTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PlaylistsTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> songsJson = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PlaylistsTableCompanion(
                id: id,
                name: name,
                songsJson: songsJson,
                sortOrder: sortOrder,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                required String songsJson,
                Value<int> sortOrder = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PlaylistsTableCompanion.insert(
                id: id,
                name: name,
                songsJson: songsJson,
                sortOrder: sortOrder,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PlaylistsTableTable, PlaylistsTableData>(table),
                  BaseReferences<
                    _$SongbookDatabase,
                    $PlaylistsTableTable,
                    PlaylistsTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PlaylistsTableTableProcessedTableManager =
    ProcessedTableManager<
      _$SongbookDatabase,
      $PlaylistsTableTable,
      PlaylistsTableData,
      $$PlaylistsTableTableFilterComposer,
      $$PlaylistsTableTableOrderingComposer,
      $$PlaylistsTableTableAnnotationComposer,
      $$PlaylistsTableTableCreateCompanionBuilder,
      $$PlaylistsTableTableUpdateCompanionBuilder,
      (
        PlaylistsTableData,
        BaseReferences<
          _$SongbookDatabase,
          $PlaylistsTableTable,
          PlaylistsTableData
        >,
      ),
      PlaylistsTableData,
      PrefetchHooks Function()
    >;
typedef $$HistoryTableTableCreateCompanionBuilder =
    HistoryTableCompanion Function({
      required String storageKey,
      required String songId,
      required bool isCustom,
      Value<int?> legacyPublicId,
      required int timestampMs,
      Value<int> rowid,
    });
typedef $$HistoryTableTableUpdateCompanionBuilder =
    HistoryTableCompanion Function({
      Value<String> storageKey,
      Value<String> songId,
      Value<bool> isCustom,
      Value<int?> legacyPublicId,
      Value<int> timestampMs,
      Value<int> rowid,
    });

class $$HistoryTableTableFilterComposer
    extends Composer<_$SongbookDatabase, $HistoryTableTable> {
  $$HistoryTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get storageKey => $composableBuilder(
    column: $table.storageKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get songId => $composableBuilder(
    column: $table.songId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isCustom => $composableBuilder(
    column: $table.isCustom,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get legacyPublicId => $composableBuilder(
    column: $table.legacyPublicId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get timestampMs => $composableBuilder(
    column: $table.timestampMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$HistoryTableTableOrderingComposer
    extends Composer<_$SongbookDatabase, $HistoryTableTable> {
  $$HistoryTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get storageKey => $composableBuilder(
    column: $table.storageKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get songId => $composableBuilder(
    column: $table.songId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isCustom => $composableBuilder(
    column: $table.isCustom,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get legacyPublicId => $composableBuilder(
    column: $table.legacyPublicId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get timestampMs => $composableBuilder(
    column: $table.timestampMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$HistoryTableTableAnnotationComposer
    extends Composer<_$SongbookDatabase, $HistoryTableTable> {
  $$HistoryTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get storageKey => $composableBuilder(
    column: $table.storageKey,
    builder: (column) => column,
  );

  GeneratedColumn<String> get songId =>
      $composableBuilder(column: $table.songId, builder: (column) => column);

  GeneratedColumn<bool> get isCustom =>
      $composableBuilder(column: $table.isCustom, builder: (column) => column);

  GeneratedColumn<int> get legacyPublicId => $composableBuilder(
    column: $table.legacyPublicId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get timestampMs => $composableBuilder(
    column: $table.timestampMs,
    builder: (column) => column,
  );
}

class $$HistoryTableTableTableManager
    extends
        RootTableManager<
          _$SongbookDatabase,
          $HistoryTableTable,
          HistoryTableData,
          $$HistoryTableTableFilterComposer,
          $$HistoryTableTableOrderingComposer,
          $$HistoryTableTableAnnotationComposer,
          $$HistoryTableTableCreateCompanionBuilder,
          $$HistoryTableTableUpdateCompanionBuilder,
          (
            HistoryTableData,
            BaseReferences<
              _$SongbookDatabase,
              $HistoryTableTable,
              HistoryTableData
            >,
          ),
          HistoryTableData,
          PrefetchHooks Function()
        > {
  $$HistoryTableTableTableManager(
    _$SongbookDatabase db,
    $HistoryTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$HistoryTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$HistoryTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$HistoryTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> storageKey = const Value.absent(),
                Value<String> songId = const Value.absent(),
                Value<bool> isCustom = const Value.absent(),
                Value<int?> legacyPublicId = const Value.absent(),
                Value<int> timestampMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => HistoryTableCompanion(
                storageKey: storageKey,
                songId: songId,
                isCustom: isCustom,
                legacyPublicId: legacyPublicId,
                timestampMs: timestampMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String storageKey,
                required String songId,
                required bool isCustom,
                Value<int?> legacyPublicId = const Value.absent(),
                required int timestampMs,
                Value<int> rowid = const Value.absent(),
              }) => HistoryTableCompanion.insert(
                storageKey: storageKey,
                songId: songId,
                isCustom: isCustom,
                legacyPublicId: legacyPublicId,
                timestampMs: timestampMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$HistoryTableTable, HistoryTableData>(table),
                  BaseReferences<
                    _$SongbookDatabase,
                    $HistoryTableTable,
                    HistoryTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$HistoryTableTableProcessedTableManager =
    ProcessedTableManager<
      _$SongbookDatabase,
      $HistoryTableTable,
      HistoryTableData,
      $$HistoryTableTableFilterComposer,
      $$HistoryTableTableOrderingComposer,
      $$HistoryTableTableAnnotationComposer,
      $$HistoryTableTableCreateCompanionBuilder,
      $$HistoryTableTableUpdateCompanionBuilder,
      (
        HistoryTableData,
        BaseReferences<
          _$SongbookDatabase,
          $HistoryTableTable,
          HistoryTableData
        >,
      ),
      HistoryTableData,
      PrefetchHooks Function()
    >;
typedef $$SongTweaksTableTableCreateCompanionBuilder =
    SongTweaksTableCompanion Function({
      required String storageKey,
      required String songId,
      required bool isCustom,
      Value<int?> legacyPublicId,
      Value<int> transposition,
      Value<int?> capo,
      Value<double?> autoscrollSpeed,
      Value<int> rowid,
    });
typedef $$SongTweaksTableTableUpdateCompanionBuilder =
    SongTweaksTableCompanion Function({
      Value<String> storageKey,
      Value<String> songId,
      Value<bool> isCustom,
      Value<int?> legacyPublicId,
      Value<int> transposition,
      Value<int?> capo,
      Value<double?> autoscrollSpeed,
      Value<int> rowid,
    });

class $$SongTweaksTableTableFilterComposer
    extends Composer<_$SongbookDatabase, $SongTweaksTableTable> {
  $$SongTweaksTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get storageKey => $composableBuilder(
    column: $table.storageKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get songId => $composableBuilder(
    column: $table.songId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isCustom => $composableBuilder(
    column: $table.isCustom,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get legacyPublicId => $composableBuilder(
    column: $table.legacyPublicId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get transposition => $composableBuilder(
    column: $table.transposition,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get capo => $composableBuilder(
    column: $table.capo,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get autoscrollSpeed => $composableBuilder(
    column: $table.autoscrollSpeed,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SongTweaksTableTableOrderingComposer
    extends Composer<_$SongbookDatabase, $SongTweaksTableTable> {
  $$SongTweaksTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get storageKey => $composableBuilder(
    column: $table.storageKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get songId => $composableBuilder(
    column: $table.songId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isCustom => $composableBuilder(
    column: $table.isCustom,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get legacyPublicId => $composableBuilder(
    column: $table.legacyPublicId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get transposition => $composableBuilder(
    column: $table.transposition,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get capo => $composableBuilder(
    column: $table.capo,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get autoscrollSpeed => $composableBuilder(
    column: $table.autoscrollSpeed,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SongTweaksTableTableAnnotationComposer
    extends Composer<_$SongbookDatabase, $SongTweaksTableTable> {
  $$SongTweaksTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get storageKey => $composableBuilder(
    column: $table.storageKey,
    builder: (column) => column,
  );

  GeneratedColumn<String> get songId =>
      $composableBuilder(column: $table.songId, builder: (column) => column);

  GeneratedColumn<bool> get isCustom =>
      $composableBuilder(column: $table.isCustom, builder: (column) => column);

  GeneratedColumn<int> get legacyPublicId => $composableBuilder(
    column: $table.legacyPublicId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get transposition => $composableBuilder(
    column: $table.transposition,
    builder: (column) => column,
  );

  GeneratedColumn<int> get capo =>
      $composableBuilder(column: $table.capo, builder: (column) => column);

  GeneratedColumn<double> get autoscrollSpeed => $composableBuilder(
    column: $table.autoscrollSpeed,
    builder: (column) => column,
  );
}

class $$SongTweaksTableTableTableManager
    extends
        RootTableManager<
          _$SongbookDatabase,
          $SongTweaksTableTable,
          SongTweaksTableData,
          $$SongTweaksTableTableFilterComposer,
          $$SongTweaksTableTableOrderingComposer,
          $$SongTweaksTableTableAnnotationComposer,
          $$SongTweaksTableTableCreateCompanionBuilder,
          $$SongTweaksTableTableUpdateCompanionBuilder,
          (
            SongTweaksTableData,
            BaseReferences<
              _$SongbookDatabase,
              $SongTweaksTableTable,
              SongTweaksTableData
            >,
          ),
          SongTweaksTableData,
          PrefetchHooks Function()
        > {
  $$SongTweaksTableTableTableManager(
    _$SongbookDatabase db,
    $SongTweaksTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SongTweaksTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SongTweaksTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SongTweaksTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> storageKey = const Value.absent(),
                Value<String> songId = const Value.absent(),
                Value<bool> isCustom = const Value.absent(),
                Value<int?> legacyPublicId = const Value.absent(),
                Value<int> transposition = const Value.absent(),
                Value<int?> capo = const Value.absent(),
                Value<double?> autoscrollSpeed = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SongTweaksTableCompanion(
                storageKey: storageKey,
                songId: songId,
                isCustom: isCustom,
                legacyPublicId: legacyPublicId,
                transposition: transposition,
                capo: capo,
                autoscrollSpeed: autoscrollSpeed,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String storageKey,
                required String songId,
                required bool isCustom,
                Value<int?> legacyPublicId = const Value.absent(),
                Value<int> transposition = const Value.absent(),
                Value<int?> capo = const Value.absent(),
                Value<double?> autoscrollSpeed = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SongTweaksTableCompanion.insert(
                storageKey: storageKey,
                songId: songId,
                isCustom: isCustom,
                legacyPublicId: legacyPublicId,
                transposition: transposition,
                capo: capo,
                autoscrollSpeed: autoscrollSpeed,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SongTweaksTableTable, SongTweaksTableData>(
                    table,
                  ),
                  BaseReferences<
                    _$SongbookDatabase,
                    $SongTweaksTableTable,
                    SongTweaksTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SongTweaksTableTableProcessedTableManager =
    ProcessedTableManager<
      _$SongbookDatabase,
      $SongTweaksTableTable,
      SongTweaksTableData,
      $$SongTweaksTableTableFilterComposer,
      $$SongTweaksTableTableOrderingComposer,
      $$SongTweaksTableTableAnnotationComposer,
      $$SongTweaksTableTableCreateCompanionBuilder,
      $$SongTweaksTableTableUpdateCompanionBuilder,
      (
        SongTweaksTableData,
        BaseReferences<
          _$SongbookDatabase,
          $SongTweaksTableTable,
          SongTweaksTableData
        >,
      ),
      SongTweaksTableData,
      PrefetchHooks Function()
    >;
typedef $$KeyValueStoreTableTableCreateCompanionBuilder =
    KeyValueStoreTableCompanion Function({
      required String key,
      required String valueJson,
      Value<int> rowid,
    });
typedef $$KeyValueStoreTableTableUpdateCompanionBuilder =
    KeyValueStoreTableCompanion Function({
      Value<String> key,
      Value<String> valueJson,
      Value<int> rowid,
    });

class $$KeyValueStoreTableTableFilterComposer
    extends Composer<_$SongbookDatabase, $KeyValueStoreTableTable> {
  $$KeyValueStoreTableTableFilterComposer({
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

  ColumnFilters<String> get valueJson => $composableBuilder(
    column: $table.valueJson,
    builder: (column) => ColumnFilters(column),
  );
}

class $$KeyValueStoreTableTableOrderingComposer
    extends Composer<_$SongbookDatabase, $KeyValueStoreTableTable> {
  $$KeyValueStoreTableTableOrderingComposer({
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

  ColumnOrderings<String> get valueJson => $composableBuilder(
    column: $table.valueJson,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$KeyValueStoreTableTableAnnotationComposer
    extends Composer<_$SongbookDatabase, $KeyValueStoreTableTable> {
  $$KeyValueStoreTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get valueJson =>
      $composableBuilder(column: $table.valueJson, builder: (column) => column);
}

class $$KeyValueStoreTableTableTableManager
    extends
        RootTableManager<
          _$SongbookDatabase,
          $KeyValueStoreTableTable,
          KeyValueStoreTableData,
          $$KeyValueStoreTableTableFilterComposer,
          $$KeyValueStoreTableTableOrderingComposer,
          $$KeyValueStoreTableTableAnnotationComposer,
          $$KeyValueStoreTableTableCreateCompanionBuilder,
          $$KeyValueStoreTableTableUpdateCompanionBuilder,
          (
            KeyValueStoreTableData,
            BaseReferences<
              _$SongbookDatabase,
              $KeyValueStoreTableTable,
              KeyValueStoreTableData
            >,
          ),
          KeyValueStoreTableData,
          PrefetchHooks Function()
        > {
  $$KeyValueStoreTableTableTableManager(
    _$SongbookDatabase db,
    $KeyValueStoreTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$KeyValueStoreTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$KeyValueStoreTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$KeyValueStoreTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> key = const Value.absent(),
                Value<String> valueJson = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => KeyValueStoreTableCompanion(
                key: key,
                valueJson: valueJson,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String key,
                required String valueJson,
                Value<int> rowid = const Value.absent(),
              }) => KeyValueStoreTableCompanion.insert(
                key: key,
                valueJson: valueJson,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$KeyValueStoreTableTable, KeyValueStoreTableData>(
                    table,
                  ),
                  BaseReferences<
                    _$SongbookDatabase,
                    $KeyValueStoreTableTable,
                    KeyValueStoreTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$KeyValueStoreTableTableProcessedTableManager =
    ProcessedTableManager<
      _$SongbookDatabase,
      $KeyValueStoreTableTable,
      KeyValueStoreTableData,
      $$KeyValueStoreTableTableFilterComposer,
      $$KeyValueStoreTableTableOrderingComposer,
      $$KeyValueStoreTableTableAnnotationComposer,
      $$KeyValueStoreTableTableCreateCompanionBuilder,
      $$KeyValueStoreTableTableUpdateCompanionBuilder,
      (
        KeyValueStoreTableData,
        BaseReferences<
          _$SongbookDatabase,
          $KeyValueStoreTableTable,
          KeyValueStoreTableData
        >,
      ),
      KeyValueStoreTableData,
      PrefetchHooks Function()
    >;

class $SongbookDatabaseManager {
  final _$SongbookDatabase _db;
  $SongbookDatabaseManager(this._db);
  $$CatalogSongsTableTableManager get catalogSongs =>
      $$CatalogSongsTableTableManager(_db, _db.catalogSongs);
  $$CatalogArtistsTableTableManager get catalogArtists =>
      $$CatalogArtistsTableTableManager(_db, _db.catalogArtists);
  $$CustomSongsTableTableTableManager get customSongsTable =>
      $$CustomSongsTableTableTableManager(_db, _db.customSongsTable);
  $$FavouritesTableTableTableManager get favouritesTable =>
      $$FavouritesTableTableTableManager(_db, _db.favouritesTable);
  $$PlaylistsTableTableTableManager get playlistsTable =>
      $$PlaylistsTableTableTableManager(_db, _db.playlistsTable);
  $$HistoryTableTableTableManager get historyTable =>
      $$HistoryTableTableTableManager(_db, _db.historyTable);
  $$SongTweaksTableTableTableManager get songTweaksTable =>
      $$SongTweaksTableTableTableManager(_db, _db.songTweaksTable);
  $$KeyValueStoreTableTableTableManager get keyValueStoreTable =>
      $$KeyValueStoreTableTableTableManager(_db, _db.keyValueStoreTable);
}
