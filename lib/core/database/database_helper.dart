import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();

  /// Bump it together with a new step in [onUpgrade].
  static const schemaVersion = 8;

  static Future<Database>? _database;

  DatabaseHelper._init();

  /// The open database. The future itself is kept, so screens asking for it at
  /// the same time on start-up don't open it twice.
  Future<Database> get database =>
      _database ??= _initDB('atresplayer.db').onError<Object>((error, stack) {
        _database = null; // Let the next caller try again.
        Error.throwWithStackTrace(error, stack);
      });

  Future<Database> _initDB(String filePath) async {
    if (Platform.isWindows || Platform.isLinux) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    final dbPath = await getApplicationDocumentsDirectory();
    final path = join(dbPath.path, filePath);

    return await openDatabase(
      path, 
      version: schemaVersion,
      onCreate: createDB,
      onUpgrade: onUpgrade,
    );
  }

  @visibleForTesting
  static Future createDB(Database db, int version) async {
    const idType = 'TEXT PRIMARY KEY';
    const textType = 'TEXT NOT NULL';
    const textNullable = 'TEXT';
    const intNullable = 'INTEGER';

    await db.execute('''
CREATE TABLE programs ( 
  id $idType, 
  title $textType,
  description $textType,
  imageUrlHorizontal $textNullable,
  imageUrlVertical $textNullable,
  channel $textType,
  source $textNullable,
  categoryId $textNullable
  )
''');

    await db.execute('''
CREATE TABLE episodes ( 
  id $idType, 
  contentId $textType,
  title $textType,
  description $textType,
  imageUrl $textNullable,
  duration $textNullable,
  publishDate $intNullable,
  formatId $textType,
  source $textNullable,
  drmProtected $intNullable,
  webUrl $textNullable,
  needsSubscription $intNullable
  )
''');

    await _createFavoritesTable(db);
    await _createDownloadsTable(db);
  }

  @visibleForTesting
  static Future onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _createFavoritesTable(db);
    }
    if (oldVersion < 3) {
      // Add categoryId column to favorites table. Databases created at v2
      // already have it (the table is created with that column), so check first.
      final columns = await db.rawQuery('PRAGMA table_info(favorites)');
      final hasCategoryId = columns.any((c) => c['name'] == 'categoryId');
      if (!hasCategoryId) {
        await db.execute('ALTER TABLE favorites ADD COLUMN categoryId TEXT');
      }
    }
    if (oldVersion < 4) {
      // Content source (atresplayer/rtve). Old rows keep NULL, read as Atresplayer.
      // Favorites created by the v1 -> v2 step above already have the column.
      await _addColumnIfMissing(db, 'programs', 'source', 'TEXT');
      await _addColumnIfMissing(db, 'episodes', 'source', 'TEXT');
      await _addColumnIfMissing(db, 'episodes', 'drmProtected', 'INTEGER');
      await _addColumnIfMissing(db, 'favorites', 'source', 'TEXT');
    }
    if (oldVersion < 5) {
      // Downloads used to live only in memory and were lost when the app closed.
      await _createDownloadsTable(db);
    }
    if (oldVersion < 6) {
      // The offline catalog is split by section, and failed downloads say why.
      await _addColumnIfMissing(db, 'programs', 'categoryId', 'TEXT');
      await _addColumnIfMissing(db, 'downloads', 'error', 'TEXT');
    }
    if (oldVersion < 7) {
      // Where to watch the episodes TVMax can't play.
      await _addColumnIfMissing(db, 'episodes', 'webUrl', 'TEXT');
      await _addColumnIfMissing(db, 'episodes', 'needsSubscription', 'INTEGER');
    }
    if (oldVersion < 8) {
      // Mediaset's clips are no longer listed. All of them start like this, and
      // nothing of the other providers does; the few episodes that do too are
      // saved again when their program is opened.
      await db.delete('episodes', where: "id LIKE 'MD%'");
    }
  }

  static Future<void> _addColumnIfMissing(Database db, String table, String column, String type) async {
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    if (!columns.any((c) => c['name'] == column)) {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $type');
    }
  }

  static Future _createFavoritesTable(Database db) async {
    const idType = 'TEXT PRIMARY KEY';
    const textType = 'TEXT NOT NULL';
    const textNullable = 'TEXT';
    const intNullable = 'INTEGER';

    await db.execute('''
CREATE TABLE favorites ( 
  id $idType, 
  title $textType,
  imageUrl $textNullable,
  channel $textType,
  addedAt $intNullable,
  categoryId $textNullable,
  source $textNullable
  )
''');
  }

  static Future _createDownloadsTable(Database db) async {
    await db.execute('''
CREATE TABLE downloads ( 
  id TEXT PRIMARY KEY, 
  title TEXT NOT NULL,
  url TEXT NOT NULL,
  audioUrl TEXT,
  episodeTitle TEXT NOT NULL,
  programId TEXT,
  programTitle TEXT,
  source TEXT,
  imageUrl TEXT,
  quality TEXT,
  status TEXT NOT NULL,
  filePath TEXT,
  createdAt INTEGER NOT NULL,
  completedAt INTEGER,
  error TEXT
  )
''');
  }

  Future<void> close() async {
    final db = await _database;
    _database = null;
    await db?.close();
  }
}
