import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Where downloads are written and how their files are named.
///
/// Shared by the platform download data sources (which write the files) and
/// [DownloadsProvider] (which finds them again after the app restarts).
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

  /// File name (without extension) for a download title. Same rule downloads
  /// have always used, so files from older versions are still recognised.
  static String sanitize(String title) => _filter(title).trim();

  static String _filter(String text) => text.replaceAll(RegExp(r'[^\w\s\-\.]'), '');

  // Download titles are "Programa - Episodio [calidad]" (episodes_screen.dart),
  // so the brackets are dropped by [sanitize]: "Programa - Episodio 1280x720".
  static final _qualitySuffix = RegExp(r'^(\d+x\d+|Auto)$');

  /// Start of the file names of every download of a program.
  static String programFilePrefix(String programTitle) => _filter('$programTitle - ').trimLeft();

  /// The file of an episode downloaded before downloads were saved, found by
  /// its name among [files] (name without extension -> path).
  static String? matchEpisodeFile(Map<String, String> files, String programTitle, String episodeTitle) {
    final prefix = _filter('$programTitle - $episodeTitle ').trimLeft();
    for (final entry in files.entries) {
      if (entry.key.startsWith(prefix) && _qualitySuffix.hasMatch(entry.key.substring(prefix.length))) {
        return entry.value;
      }
    }
    return null;
  }

  /// Quality label at the end of a download file name, or 'Auto'.
  static String qualityFromFileName(String path) {
    final name = p.basenameWithoutExtension(path);
    final last = name.split(' ').last;
    return _qualitySuffix.hasMatch(last) ? last : 'Auto';
  }

  static bool isMediaFile(String path) => mediaExtensions.contains(p.extension(path).toLowerCase());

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

  /// Deletes [filePath] and the partial files a cancelled or interrupted
  /// download leaves next to it (yt-dlp `.part` / `.ytdl`).
  static Future<void> deleteWithLeftovers(String filePath) async {
    for (final path in [filePath, '$filePath.part', '$filePath.ytdl']) {
      final file = File(path);
      try {
        if (await file.exists()) await file.delete();
      } catch (e) {
        print('[DownloadPaths] Could not delete $path: $e');
      }
    }
  }
}

/// FFmpeg arguments to save an HLS stream to [outputPath] without re-encoding.
/// With [audioUrl] the video comes from [url] and the sound from [audioUrl].
List<String> ffmpegDownloadArgs(String url, String outputPath, {String? audioUrl, Map<String, String>? headers}) {
  final args = <String>[];
  void input(String source) {
    if (headers != null && headers.isNotEmpty) {
      final headerBuffer = StringBuffer();
      headers.forEach((key, value) {
        headerBuffer.write('$key: $value\r\n');
      });
      args.addAll(['-headers', headerBuffer.toString()]);
    }
    args.addAll(['-i', source]);
  }

  input(url);
  if (audioUrl != null) {
    input(audioUrl);
    args.addAll(['-map', '0:v:0', '-map', '1:a:0']);
  }
  args.addAll(['-c', 'copy', '-bsf:a', 'aac_adtstoasc', '-y', outputPath]);
  return args;
}
