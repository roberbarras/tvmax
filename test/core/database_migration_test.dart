import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tvflix/core/database/database_helper.dart';

Future<Set<String>> columns(Database db, String table) async =>
    (await db.rawQuery('PRAGMA table_info($table)')).map((c) => c['name'] as String).toSet();

void main() {
  sqfliteFfiInit();

  test('v3 -> v4 adds the source columns and keeps existing favorites', () async {
    final db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 3,
        singleInstance: false,
        onCreate: (db, _) async {
          // Schema as shipped in 1.1.0 (database version 3)
          await db.execute('CREATE TABLE programs (id TEXT PRIMARY KEY, title TEXT NOT NULL, description TEXT NOT NULL, '
              'imageUrlHorizontal TEXT, imageUrlVertical TEXT, channel TEXT NOT NULL)');
          await db.execute('CREATE TABLE episodes (id TEXT PRIMARY KEY, contentId TEXT NOT NULL, title TEXT NOT NULL, '
              'description TEXT NOT NULL, imageUrl TEXT, duration TEXT, publishDate INTEGER, formatId TEXT NOT NULL)');
          await db.execute('CREATE TABLE favorites (id TEXT PRIMARY KEY, title TEXT NOT NULL, imageUrl TEXT, '
              'channel TEXT NOT NULL, addedAt INTEGER, categoryId TEXT)');
          await db.insert('favorites', {'id': 'fmt1', 'title': 'El Hormiguero', 'channel': 'Antena 3', 'addedAt': 1});
        },
      ),
    );

    await DatabaseHelper.onUpgrade(db, 3, 4);

    expect(await columns(db, 'programs'), contains('source'));
    expect(await columns(db, 'episodes'), containsAll(['source', 'drmProtected']));
    expect(await columns(db, 'favorites'), contains('source'));
    final favorite = (await db.query('favorites')).single;
    expect(favorite['title'], 'El Hormiguero');
    expect(favorite['source'], isNull); // read back as Atresplayer
    await db.close();
  });

  test('v4 -> v5 adds the downloads table', () async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(version: 4, singleInstance: false, onCreate: (db, _) async {
      await db.execute('CREATE TABLE programs (id TEXT PRIMARY KEY, title TEXT NOT NULL, source TEXT)');
      await db.execute('CREATE TABLE episodes (id TEXT PRIMARY KEY, title TEXT NOT NULL)');
      await db.execute('CREATE TABLE favorites (id TEXT PRIMARY KEY, title TEXT NOT NULL, imageUrl TEXT, '
          'channel TEXT NOT NULL, addedAt INTEGER, categoryId TEXT, source TEXT)');
    }));

    await DatabaseHelper.onUpgrade(db, 4, 5);

    expect(await columns(db, 'downloads'),
        containsAll(['id', 'title', 'url', 'episodeTitle', 'programId', 'status', 'filePath', 'createdAt']));
    await db.close();
  });

  test('v5 -> v6 adds the section of programs and the reason of failed downloads', () async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(version: 5, singleInstance: false, onCreate: (db, _) async {
      await db.execute('CREATE TABLE programs (id TEXT PRIMARY KEY, title TEXT NOT NULL)');
      await db.execute('CREATE TABLE episodes (id TEXT PRIMARY KEY, title TEXT NOT NULL)');
      await db.execute('CREATE TABLE downloads (id TEXT PRIMARY KEY, title TEXT NOT NULL)');
      await db.insert('downloads', {'id': 'd1', 'title': 'El Hormiguero'});
    }));

    await DatabaseHelper.onUpgrade(db, 5, 6);

    expect(await columns(db, 'programs'), contains('categoryId'));
    expect(await columns(db, 'downloads'), contains('error'));
    expect((await db.query('downloads')).single['title'], 'El Hormiguero');
    await db.close();
  });

  test('v6 -> v7 adds where to watch the episodes that do not play here', () async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(version: 6, singleInstance: false, onCreate: (db, _) async {
      await db.execute('CREATE TABLE episodes (id TEXT PRIMARY KEY, title TEXT NOT NULL)');
      await db.insert('episodes', {'id': 'e1', 'title': 'Informe semanal'});
    }));

    await DatabaseHelper.onUpgrade(db, 6, 7);

    expect(await columns(db, 'episodes'), containsAll(['webUrl', 'needsSubscription']));
    expect((await db.query('episodes')).single['title'], 'Informe semanal');
    await db.close();
  });

  test('v7 -> v8 forgets the clips of Mediaset and nothing else', () async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(version: 7, singleInstance: false, onCreate: (db, _) async {
      await db.execute('CREATE TABLE episodes (id TEXT PRIMARY KEY, title TEXT NOT NULL)');
      for (final id in ['MD00000021009997', 'M150007200000100', '16381234', '5a6f0c7d986b2834ab7b1f0e']) {
        await db.insert('episodes', {'id': id, 'title': id});
      }
    }));

    await DatabaseHelper.onUpgrade(db, 7, 8);

    expect((await db.query('episodes')).map((e) => e['id']), ['M150007200000100', '16381234', '5a6f0c7d986b2834ab7b1f0e']);
    await db.close();
  });

  test('a fresh database matches an upgraded one', () async {
    final fresh = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(version: DatabaseHelper.schemaVersion, onCreate: DatabaseHelper.createDB, singleInstance: false));
    final upgraded = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(version: 1, singleInstance: false, onCreate: (db, _) async {
      await db.execute('CREATE TABLE programs (id TEXT PRIMARY KEY, title TEXT NOT NULL, description TEXT NOT NULL, '
          'imageUrlHorizontal TEXT, imageUrlVertical TEXT, channel TEXT NOT NULL)');
      await db.execute('CREATE TABLE episodes (id TEXT PRIMARY KEY, contentId TEXT NOT NULL, title TEXT NOT NULL, '
          'description TEXT NOT NULL, imageUrl TEXT, duration TEXT, publishDate INTEGER, formatId TEXT NOT NULL)');
    }));
    await DatabaseHelper.onUpgrade(upgraded, 1, DatabaseHelper.schemaVersion);

    for (final table in ['programs', 'episodes', 'favorites', 'downloads']) {
      expect(await columns(upgraded, table), await columns(fresh, table), reason: table);
    }
    await fresh.close();
    await upgraded.close();
  });
}
