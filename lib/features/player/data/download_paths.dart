import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../../core/error/exceptions.dart';
import '../../../core/utils/logger_service.dart';

/// Where downloads are written and how their files are named.
///
/// Shared by the downloader (which writes the files) and the downloads list
/// (which finds them again after the app restarts).
class DownloadPaths {
  static const mediaExtensions = {'.mp4', '.mkv', '.webm', '.m4v', '.ts'};

  /// [customPath] (from Ajustes) when set, otherwise the platform default.
  static Future<String> directory(String? customPath) async {
    if (customPath != null && customPath.isNotEmpty) return customPath;
    if (Platform.isAndroid || Platform.isIOS) {
      Directory? directory = await getExternalStorageDirectory();
      directory ??= await getApplicationDocumentsDirectory();
      return directory.path;
    }
    final directory = await getDownloadsDirectory();
    return directory?.path ?? (Platform.isWindows ? 'C:\\Temp' : '/tmp');
  }

  /// Folder of the partial downloads.
  static Future<Directory> workRoot() async =>
      Directory(p.join((await getApplicationSupportDirectory()).path, 'descargas_parciales'));

  /// Name of the working folder of an episode. Ids are plain in both providers.
  static String workFolderName(String id) => id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  /// Checks that videos can be created in [path], asking for the storage
  /// permission where Android needs it (Android 10 and older).
  static Future<void> ensureWritable(String path) async {
    try {
      await _probe(path);
    } on FileSystemException catch (e) {
      LoggerService().warning('[Download] No se puede escribir en $path: $e');
      if (Platform.isAndroid && await Permission.storage.request().isGranted) {
        try {
          return await _probe(path);
        } on FileSystemException catch (e) {
          throw FolderNotWritableException(path, e);
        }
      }
      throw FolderNotWritableException(path, e);
    }
  }

  static Future<void> _probe(String path) async {
    await Directory(path).create(recursive: true);
    // An .mp4, because Android's Movies folder rejects anything but videos.
    final file = File(p.join(path, 'tvmax_prueba_${DateTime.now().microsecondsSinceEpoch}.mp4'));
    await file.writeAsBytes(const [0]);
    await file.delete();
  }

  /// File name (without extension) for a new download. Keeps accents, and is
  /// short enough for any file system (255 bytes per name).
  static String fileName(String title) {
    final clean = title
        .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}_\s\-.]', unicode: true), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.length <= _maxNameLength) return clean;
    // The quality at the end tells apart two downloads of the same episode.
    final quality = clean.split(' ').last;
    final suffix = _qualitySuffix.hasMatch(quality) ? ' $quality' : '';
    return '${clean.substring(0, _maxNameLength - suffix.length).trim()}$suffix';
  }

  static const _maxNameLength = 110;

  /// Name rule of versions up to 1.2, which also dropped accented letters.
  /// Only used to recognise files downloaded back then.
  static String _filter(String text) => text.replaceAll(RegExp(r'[^\w\s\-\.]'), '');

  // Download titles are "Programa - Episodio [calidad]" (episode_actions.dart),
  // so the brackets are dropped by [fileName]: "Programa - Episodio 1280x720".
  static final _qualitySuffix = RegExp(r'^(\d+x\d+|Auto)$');

  /// Whether [name] (without extension) is a download of the program.
  static bool isFileOfProgram(String name, String programTitle) {
    if (programTitle.trim().isEmpty) return false;
    return name.startsWith('${fileName(programTitle)} - ') ||
        name.startsWith(_filter('$programTitle - ').trimLeft());
  }

  /// The file of an episode with no entry in the list (from an old version, or
  /// after reinstalling), found by its name among [files] (name without
  /// extension -> path).
  static String? matchEpisodeFile(Map<String, String> files, String programTitle, String episodeTitle) {
    final title = '$programTitle - $episodeTitle';
    for (final MapEntry(key: name, value: path) in files.entries) {
      final quality = name.split(' ').last;
      if (!_qualitySuffix.hasMatch(quality)) continue;
      if (name == fileName('$title $quality') || name == _filter('$title $quality').trimLeft()) return path;
    }
    return null;
  }

  /// Quality label at the end of a download file name, or 'Auto'.
  static String qualityFromFileName(String path) {
    final name = p.basenameWithoutExtension(path);
    final last = name.split(' ').last;
    return _qualitySuffix.hasMatch(last) ? last : 'Auto';
  }

  static bool isMediaFile(String path) =>
      mediaExtensions.contains(p.extension(path).toLowerCase()) && !path.endsWith(_unfinished);

  /// Name of [filePath] while it is being written, so that a video cut short
  /// (the app is killed, the battery dies) is never taken for a finished one.
  /// Still an .mp4: Android's Movies folder rejects anything else.
  static String unfinished(String filePath) => '${p.withoutExtension(filePath)}$_unfinished';

  static const _unfinished = '.incompleto.mp4';

  /// The finished media file for [baseName] in [dir]: `baseName.mp4`, or
  /// another extension yt-dlp may have picked. Partial files are ignored.
  static Future<String?> findFile(String dir, String baseName) async {
    final expected = File(p.join(dir, '$baseName.mp4'));
    if (await expected.exists()) return expected.path;
    final directory = Directory(dir);
    if (!await directory.exists()) return null;
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is File &&
          p.basenameWithoutExtension(entity.path) == baseName &&
          isMediaFile(entity.path)) {
        return entity.path;
      }
    }
    return null;
  }

  /// Deletes [filePath] and the partial files yt-dlp leaves next to it.
  static Future<void> deleteWithLeftovers(String filePath) async {
    final temporary = unfinished(filePath);
    for (final path in [filePath, temporary, '$filePath.part', '$temporary.part', '$temporary.ytdl']) {
      final file = File(path);
      try {
        if (await file.exists()) await file.delete();
      } catch (e) {
        LoggerService().warning('[Download] No se pudo borrar $path: $e');
      }
    }
  }
}
