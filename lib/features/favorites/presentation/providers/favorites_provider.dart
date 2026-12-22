import 'package:flutter/foundation.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../../../../core/database/database_helper.dart';
import '../../../../core/entities/content_source.dart';
import '../../../programs/domain/entities/program.dart';

class FavoritesProvider extends ChangeNotifier {
  final DatabaseHelper dbHelper;

  FavoritesProvider({required this.dbHelper});

  List<Program> _favorites = [];
  List<Program> get favorites => _favorites;
  bool _isLoading = true;
  bool get isLoading => _isLoading;

  Future<void> loadFavorites() async {
    final db = await dbHelper.database;
    final result = await db.query('favorites', orderBy: 'addedAt DESC');
    
    _favorites = result.map((json) {
      return Program(
        id: json['id'] as String,
        title: json['title'] as String,
        description: '', // not stored
        imageUrlVertical: json['imageUrl'] as String?,
        channel: json['channel'] as String? ?? 'Desconocido',
        categoryId: json['categoryId'] as String?,
        source: ContentSource.fromName(json['source'] as String?),
      );
    }).toList();
    
    _isLoading = false;
    notifyListeners();
  }

  bool isFavorite(String id) {
    return _favorites.any((p) => p.id == id);
  }

  /// Returns true if the program is now a favorite, false if it was removed.
  Future<bool> toggleFavorite(Program program) async {
    final adding = !isFavorite(program.id);
    // The screen first: the database only has to catch up.
    _favorites = [
      if (adding) program, // newest first
      ..._favorites.where((p) => p.id != program.id),
    ];
    notifyListeners();

    final db = await dbHelper.database;
    if (adding) {
      await db.insert(
        'favorites',
        {
          'id': program.id,
          'title': program.title,
          'imageUrl': program.imageUrlVertical ?? program.imageUrlHorizontal,
          'channel': program.channel,
          'addedAt': DateTime.now().millisecondsSinceEpoch,
          'categoryId': program.categoryId,
          'source': program.source.name,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } else {
      await db.delete('favorites', where: 'id = ?', whereArgs: [program.id]);
    }
    return adding;
  }
}
