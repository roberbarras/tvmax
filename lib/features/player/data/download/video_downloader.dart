import 'dart:async';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import '../../../../core/utils/logger_service.dart';
import '../../../../core/utils/m3u8_parser.dart';
import '../../domain/entities/download_task.dart';
import '../download_paths.dart';
import 'media_tools.dart';
import 'segment_downloader.dart';

/// Downloads an episode: fetches the video (and its audio track, if it goes
/// apart) into a working folder and joins them into an MP4.
class VideoDownloader {
  final http.Client client;
  final SegmentDownloader segments;
  final MediaTools tools;

  /// Where partial downloads live. Always inside the app's own storage: on
  /// Android the shared folders only accept media files.
  final Future<Directory> Function() workRoot;

  VideoDownloader({
    required this.client,
    required this.segments,
    required this.tools,
    this.workRoot = DownloadPaths.workRoot,
  });

  /// Returns the path of the finished file.
  Future<String> download(
    DownloadRequest request, {
    required CancelToken cancel,
    void Function(DownloadProgress progress)? onProgress,
  }) async {
    await DownloadPaths.ensureWritable(request.directory);
    final output = p.join(request.directory, '${request.fileName}.mp4');
    final temporary = DownloadPaths.unfinished(output);
    final work = await _workFolder(request.id);
    await work.create(recursive: true);
    final meter = _ProgressMeter(onProgress);

    final path = Uri.parse(request.url).path.toLowerCase();
    if (path.endsWith('.mpd')) {
      onProgress?.call(const DownloadProgress());
      await tools.saveStream(request.url, temporary, headers: request.headers, cancel: cancel);
    } else {
      final video = File(p.join(work.path, 'video.part'));
      File? audio;
      if (path.endsWith('.mp4')) {
        await segments.downloadFile(request.url, video,
            headers: request.headers, cancel: cancel, onProgress: meter.track('video'));
      } else {
        final (videoUrl, audioUrl) = await _resolveVariant(request);
        audio = audioUrl == null ? null : File(p.join(work.path, 'audio.part'));
        await _together(cancel, [
          (stop) => segments.downloadPlaylist(videoUrl, video,
              headers: request.headers, cancel: stop, onProgress: meter.track('video')),
          if (audio case final audio?)
            (stop) => segments.downloadPlaylist(audioUrl!, audio,
                headers: request.headers, cancel: stop, onProgress: meter.track('audio')),
        ]);
      }
      meter.finishing();
      LoggerService().log('[Download] Descargados ${meter.bytes} bytes, uniendo en $output');
      try {
        await tools.mux(video: video.path, audio: audio?.path, output: temporary, cancel: cancel);
      } catch (_) {
        // Never leave a half-written video in the user's folder.
        await _deleteIfExists(File(temporary));
        rethrow;
      }
    }

    await File(temporary).rename(output);
    await discard(request.id);
    return output;
  }

  /// Runs [jobs] at once. When one fails the others are stopped, and its error
  /// is reported only after all of them have let go of their files.
  Future<void> _together(CancelToken cancel, List<Future<void> Function(CancelToken stop)> jobs) async {
    final stop = CancelToken();
    unawaited(cancel.whenCancelled.then((_) => stop.cancel()));
    (Object, StackTrace)? failure;
    await Future.wait(jobs.map((job) async {
      try {
        await job(stop);
      } catch (e, trace) {
        failure ??= (e, trace);
        stop.cancel();
      }
    }));
    if (failure case (final error, final trace)) Error.throwWithStackTrace(error, trace);
  }

  /// "Auto" downloads carry the master playlist: take its best quality.
  Future<(String, String?)> _resolveVariant(DownloadRequest request) async {
    if (request.audioUrl != null) return (request.url, request.audioUrl);
    final qualities = await M3u8QualityParser.getQualities(request.url, headers: request.headers, client: client);
    return qualities.isEmpty ? (request.url, null) : (qualities.first.url, qualities.first.audioUrl);
  }

  Future<Directory> _workFolder(String id) async =>
      Directory(p.join((await workRoot()).path, DownloadPaths.workFolderName(id)));

  /// Deletes what was downloaded so far for [id].
  Future<void> discard(String id) async {
    final folder = await _workFolder(id);
    try {
      if (await folder.exists()) await folder.delete(recursive: true);
    } on FileSystemException catch (e) {
      LoggerService().warning('[Download] No se pudo borrar ${folder.path}: $e');
    }
  }

  /// Deletes the partial files of downloads that are no longer in the list.
  Future<void> discardAllExcept(Set<String> ids) async {
    final root = await workRoot();
    if (!await root.exists()) return;
    final keep = ids.map(DownloadPaths.workFolderName).toSet();
    await for (final entity in root.list(followLinks: false)) {
      if (entity is Directory && !keep.contains(p.basename(entity.path))) await entity.delete(recursive: true);
    }
  }

  Future<void> _deleteIfExists(File file) async {
    if (await file.exists()) await file.delete();
  }
}

/// Adds up the progress of the tracks being downloaded and measures the speed.
class _ProgressMeter {
  final void Function(DownloadProgress progress)? onProgress;
  final _tracks = <String, ({int bytes, int done, int total})>{};
  final _clock = Stopwatch()..start();

  int _reportedAt = -_interval;
  int? _lastBytes;
  int _lastTime = 0;
  double _speed = 0;

  static const _interval = 500; // ms

  _ProgressMeter(this.onProgress);

  int get bytes => _tracks.values.fold(0, (sum, t) => sum + t.bytes);

  TransferProgress track(String name) => ({required bytes, required done, required total}) {
        _tracks[name] = (bytes: bytes, done: done, total: total);
        _report();
      };

  void _report() {
    final now = _clock.elapsedMilliseconds;
    if (now - _reportedAt < _interval) return;
    _reportedAt = now;

    final received = bytes;
    final previous = _lastBytes;
    if (previous != null && now > _lastTime) {
      final current = (received - previous) * 1000 / (now - _lastTime);
      _speed = _speed == 0 ? current : _speed * 0.7 + current * 0.3; // smoothed
    }
    _lastBytes = received;
    _lastTime = now;

    final total = _tracks.values.fold(0, (sum, t) => sum + t.total);
    final done = _tracks.values.fold(0, (sum, t) => sum + t.done);
    onProgress?.call(DownloadProgress(
      fraction: total > 0 ? (done / total).clamp(0.0, 1.0) : null,
      bytes: received,
      bytesPerSecond: _speed,
    ));
  }

  void finishing() => onProgress?.call(DownloadProgress(fraction: 1, bytes: bytes, finishing: true));
}
