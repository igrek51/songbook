import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart' show debugPrint;

part 'songbook_database.g.dart';

class CatalogSongs extends Table {
  TextColumn get id => text()();
  IntColumn get legacyId => integer().nullable()();
  TextColumn get title => text()();
  RealColumn get rank => real().nullable()();
  TextColumn get defaultVersionId => text().nullable()();
  TextColumn get artistsJson => text()();
  TextColumn get metadataJson => text()();
  TextColumn get versionsJson => text()();
  TextColumn get createdAtIso => text().nullable()();
  TextColumn get updatedAtIso => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class CatalogArtists extends Table {
  TextColumn get id => text()();
  IntColumn get legacyId => integer().nullable()();
  TextColumn get name => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class CustomSongsTable extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get artist => text().nullable()();
  TextColumn get folder => text().nullable()();
  IntColumn get updateTimeMs => integer().withDefault(const Constant(0))();
  TextColumn get payloadJson => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class FavouritesTable extends Table {
  TextColumn get storageKey => text()();
  TextColumn get songId => text()();
  BoolColumn get isCustom => boolean()();
  IntColumn get legacyPublicId => integer().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {storageKey};
}

class PlaylistsTable extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get songsJson => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class HistoryTable extends Table {
  TextColumn get storageKey => text()();
  TextColumn get songId => text()();
  BoolColumn get isCustom => boolean()();
  IntColumn get legacyPublicId => integer().nullable()();
  IntColumn get timestampMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => {storageKey};
}

class SongTweaksTable extends Table {
  TextColumn get storageKey => text()();
  TextColumn get songId => text()();
  BoolColumn get isCustom => boolean()();
  IntColumn get legacyPublicId => integer().nullable()();
  IntColumn get transposition => integer().withDefault(const Constant(0))();
  IntColumn get capo => integer().nullable()();
  RealColumn get autoscrollSpeed => real().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {storageKey};
}

class KeyValueStoreTable extends Table {
  TextColumn get key => text()();
  TextColumn get valueJson => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

@DriftDatabase(
  tables: [
    CatalogSongs,
    CatalogArtists,
    CustomSongsTable,
    FavouritesTable,
    PlaylistsTable,
    HistoryTable,
    SongTweaksTable,
    KeyValueStoreTable,
  ],
)
class SongbookDatabase extends _$SongbookDatabase {
  SongbookDatabase([QueryExecutor? executor])
    : super(executor ?? _openDefaultConnection());

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_catalog_songs_legacy_id '
        'ON catalog_songs(legacy_id)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_custom_songs_folder '
        'ON custom_songs_table(folder)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_history_timestamp '
        'ON history_table(timestamp_ms DESC)',
      );
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(songTweaksTable, songTweaksTable.capo);
      }
    },
  );

  static QueryExecutor _openDefaultConnection() {
    return driftDatabase(
      name: 'songbook_v2',
      web: DriftWebOptions(
        sqlite3Wasm: Uri.parse('sqlite3.wasm'),
        driftWorker: Uri.parse('drift_worker.js'),
        onResult: (result) {
          if (result.missingFeatures.isNotEmpty) {
            debugPrint(
              'Drift web using ${result.chosenImplementation}; '
              'missing: ${result.missingFeatures}',
            );
          }
        },
      ),
    );
  }
}
