import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../../../../core/entities/content_source.dart';
import '../../domain/entities/download_item.dart';

/// Persists the download list (table `downloads`) so it survives app restarts.
class DownloadsLocalDataSource {
  final Future<Database> Function() database;

  DownloadsLocalDataSource({required this.database});

  Future<List<DownloadItem>> getAll() async {
    final db = await database();
    final rows = await db.query('downloads', orderBy: 'createdAt DESC');
    return rows.map(_fromRow).toList();
  }

  Future<void> save(DownloadItem item) async {
    final db = await database();
    await db.insert('downloads', _toRow(item), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> delete(String id) async {
    final db = await database();
    await db.delete('downloads', where: 'id = ?', whereArgs: [id]);
  }

  static Map<String, Object?> _toRow(DownloadItem item) => {
        'id': item.id,
        'title': item.title,
        'url': item.url,
        'audioUrl': item.audioUrl,
        'episodeTitle': item.episodeTitle,
        'programId': item.programId,
        'programTitle': item.programTitle,
        'source': item.source.name,
        'imageUrl': item.imageUrl,
        'quality': item.quality,
        // "missing" is worked out from the disk on every check, never stored.
        'status': (item.status == DownloadStatus.missing ? DownloadStatus.completed : item.status).name,
        'filePath': item.filePath,
        'createdAt': item.createdAt.millisecondsSinceEpoch,
        'completedAt': item.completedAt?.millisecondsSinceEpoch,
        'error': item.error,
      };

  static DownloadItem _fromRow(Map<String, Object?> row) {
    final status = DownloadStatus.values.firstWhere(
      (s) => s.name == row['status'],
      orElse: () => DownloadStatus.failed,
    );
    final completedAt = row['completedAt'] as int?;
    return DownloadItem(
      id: row['id'] as String,
      title: row['title'] as String,
      url: row['url'] as String,
      audioUrl: row['audioUrl'] as String?,
      episodeTitle: row['episodeTitle'] as String?,
      programId: row['programId'] as String?,
      programTitle: row['programTitle'] as String?,
      source: ContentSource.fromName(row['source'] as String?),
      imageUrl: row['imageUrl'] as String?,
      quality: (row['quality'] as String?) ?? 'Auto',
      createdAt: DateTime.fromMillisecondsSinceEpoch(row['createdAt'] as int),
      status: status,
      filePath: row['filePath'] as String?,
      completedAt: completedAt == null ? null : DateTime.fromMillisecondsSinceEpoch(completedAt),
      error: row['error'] as String?,
    );
  }
}
