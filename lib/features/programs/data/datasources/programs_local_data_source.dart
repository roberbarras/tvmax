import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../../../../core/entities/content_source.dart';
import '../../domain/entities/program_category.dart';
import '../models/program_model.dart';

/// Saved catalog, to have something to show without a connection.
class ProgramsLocalDataSource {
  final Future<Database> Function() database;

  ProgramsLocalDataSource({required this.database});

  Future<void> cachePrograms(List<ProgramModel> programs) async {
    final db = await database();
    final batch = db.batch();
    for (final program in programs) {
      batch.insert('programs', program.toJson(), conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  /// Rows saved before 1.3 have no section and are skipped: they would show up
  /// in the wrong tab.
  Future<List<ProgramModel>> getLastPrograms({
    required ContentSource source,
    required ProgramCategory category,
  }) async {
    final db = await database();
    final rows = await db.query('programs', where: 'categoryId = ?', whereArgs: [category.idFor(source)]);
    return rows.map(ProgramModel.fromDb).where((p) => p.source == source).toList();
  }
}
