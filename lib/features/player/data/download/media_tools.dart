import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:tvflix/core/utils/ffmpeg_shim.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/utils/logger_service.dart';
import '../../domain/entities/download_task.dart';

/// The external programs a download needs: ffmpeg, and yt-dlp on desktop.
abstract class MediaTools {
  factory MediaTools() => Platform.isLinux || Platform.isWindows ? DesktopMediaTools() : FfmpegKitMediaTools();

  /// Joins downloaded files into an MP4 without re-encoding.
  Future<void> mux({required String video, String? audio, required String output, required CancelToken cancel});

  /// Saves a stream the app can't download by itself (DASH).
  Future<void> saveStream(String url, String output, {required Map<String, String> headers, required CancelToken cancel});
}

/// ffmpeg arguments to join local files. With [audio] the picture comes from
/// [video] and the sound from [audio].
List<String> ffmpegMuxArgs(String video, String output, {String? audio}) => [
      '-i', video,
      if (audio != null) ...['-i', audio],
      '-map', '0:v:0',
      '-map', audio != null ? '1:a:0' : '0:a:0?',
      '-c', 'copy', '-y', output,
    ];

/// Bundled ffmpeg library (Android, iOS, macOS).
class FfmpegKitMediaTools implements MediaTools {
  @override
  Future<void> mux({required String video, String? audio, required String output, required CancelToken cancel}) =>
      _run(ffmpegMuxArgs(video, output, audio: audio), cancel);

  @override
  Future<void> saveStream(String url, String output,
          {required Map<String, String> headers, required CancelToken cancel}) =>
      _run([
        if (headers.isNotEmpty) ...['-headers', headers.entries.map((h) => '${h.key}: ${h.value}\r\n').join()],
        // Give up on a dead connection instead of waiting forever (microseconds).
        '-rw_timeout', '30000000',
        '-i', url, '-c', 'copy', '-y', output,
      ], cancel);

  Future<void> _run(List<String> args, CancelToken cancel) async {
    final finished = Completer<void>();
    final session = await FFmpegKit.executeWithArgumentsAsync(args, (session) async {
      final code = await session.getReturnCode();
      if (ReturnCode.isSuccess(code)) {
        finished.complete();
      } else if (ReturnCode.isCancel(code)) {
        finished.completeError(DownloadCancelledException());
      } else {
        finished.completeError(MediaToolException(
            'ffmpeg terminó con código $code. ${_tail(await session.getAllLogsAsString() ?? '')}'));
      }
    });
    unawaited(cancel.whenCancelled.then((_) async {
      if (!finished.isCompleted) await FFmpegKit.cancel(session.getSessionId());
    }));
    await finished.future;
  }
}

/// ffmpeg and yt-dlp programs, bundled with the app or installed in the system.
class DesktopMediaTools implements MediaTools {
  @override
  Future<void> mux({required String video, String? audio, required String output, required CancelToken cancel}) =>
      _run('ffmpeg', ['-hide_banner', '-nostdin', ...ffmpegMuxArgs(video, output, audio: audio)], cancel);

  @override
  Future<void> saveStream(String url, String output,
          {required Map<String, String> headers, required CancelToken cancel}) =>
      _run('yt-dlp', [
        for (final header in headers.entries) ...['--add-header', '${header.key}:${header.value}'],
        '--merge-output-format', 'mp4', '-o', output, url,
      ], cancel);

  Future<void> _run(String tool, List<String> args, CancelToken cancel) async {
    final executable = await _find(tool);
    final Process process;
    try {
      process = await Process.start(executable, args);
    } on ProcessException catch (e) {
      LoggerService().error('[Download] No se pudo iniciar $executable', e);
      throw MissingToolException(tool);
    }
    unawaited(cancel.whenCancelled.then((_) => process.kill()));

    // Both outputs must be read, or the process blocks when its pipe fills up.
    final output = StringBuffer();
    const decoder = Utf8Decoder(allowMalformed: true);
    final reading = Future.wait([
      process.stdout.transform(decoder).forEach(output.write),
      process.stderr.transform(decoder).forEach(output.write),
    ]);
    final code = await process.exitCode;
    await reading;
    if (cancel.isCancelled) throw DownloadCancelledException();
    if (code != 0) throw MediaToolException('$tool terminó con código $code. ${_tail(output.toString())}');
  }

  /// [name] bundled next to the app (bin/), otherwise the one in the PATH.
  Future<String> _find(String name) async {
    final exe = Platform.isWindows ? '$name.exe' : name;
    final bundled = File.fromUri(File(Platform.resolvedExecutable).parent.uri.resolve('bin/$exe'));
    return await bundled.exists() ? bundled.path : exe;
  }
}

/// The end of a tool's output, where the reason of a failure is.
String _tail(String text, [int length = 2000]) {
  final clean = text.trim();
  return clean.length <= length ? clean : '…${clean.substring(clean.length - length)}';
}
