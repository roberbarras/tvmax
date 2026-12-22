import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../../../../core/error/exceptions.dart';
import '../../../../core/utils/hls_utils.dart';
import '../../../../core/utils/logger_service.dart';
import '../../domain/entities/download_task.dart';

/// [bytes] received in total, and how much of the media they are ([done] of
/// [total], in the same unit; total is 0 while unknown).
typedef TransferProgress = void Function({required int bytes, required int done, required int total});

/// Downloads HLS playlists and plain files to disk, retrying and resuming.
///
/// The app downloads the segments itself instead of leaving it to ffmpeg:
/// ffmpeg skips the segments it can't fetch and still reports success, can't
/// resume, and the static build shipped on Linux crashes resolving host names.
class SegmentDownloader {
  final http.Client client;
  final int parallel;
  final int maxAttempts;

  /// Longest time without receiving anything before trying again.
  final Duration stallTimeout;

  /// Wait before the attempt number [attempt] (1 is the first retry).
  final Duration Function(int attempt) backoff;

  SegmentDownloader({
    required this.client,
    this.parallel = 4,
    this.maxAttempts = 6,
    this.stallTimeout = const Duration(seconds: 30),
    this.backoff = _defaultBackoff,
  });

  static Duration _defaultBackoff(int attempt) => Duration(seconds: math.min(1 << (attempt - 1), 15));

  /// Saves every segment of the media playlist [url], in order, into [output].
  Future<void> downloadPlaylist(
    String url,
    File output, {
    Map<String, String> headers = const {},
    required CancelToken cancel,
    TransferProgress? onProgress,
  }) async {
    final (playlist, base) = await _getText(Uri.parse(url), headers, cancel);
    if (HlsUtils.isEncrypted(playlist)) throw DrmProtectedException();
    final segments = HlsUtils.segments(playlist, base);
    if (segments.isEmpty) throw DownloadNetworkException('La lista no tiene segmentos: $url');
    final total = segments.fold(0, (sum, s) => sum + s.duration.inMilliseconds);

    // The token in the URL changes on every attempt; the file name doesn't.
    final state = _ResumeState(File('${output.path}.json'), '${base.pathSegments.last}#${segments.length}');
    var (next, bytes) = await state.load(output);
    var done = segments.take(next).fold(0, (sum, s) => sum + s.duration.inMilliseconds);
    if (next > 0) LoggerService().log('[Download] Se reanuda en el segmento $next de ${segments.length}');
    onProgress?.call(bytes: bytes, done: done, total: total);

    final file = await output.open(mode: next > 0 ? FileMode.append : FileMode.write);
    // Fetched a few at a time, written strictly in order.
    final window = Queue<Future<Uint8List>>();
    var requested = next;
    try {
      while (next < segments.length) {
        while (window.length < parallel && requested < segments.length) {
          final future = _getSegment(segments[requested++], headers, cancel);
          future.ignore(); // Errors are handled when its turn comes.
          window.add(future);
        }
        final data = await window.removeFirst();
        _check(cancel);
        await file.writeFrom(data);
        bytes += data.length;
        done += segments[next].duration.inMilliseconds;
        next++;
        await state.save(next, bytes);
        onProgress?.call(bytes: bytes, done: done, total: total);
      }
      await file.flush();
    } finally {
      await file.close();
      await state.save(next, bytes, force: true);
    }
  }

  /// Saves a single file (progressive MP4) into [output], resuming if possible.
  Future<void> downloadFile(
    String url,
    File output, {
    Map<String, String> headers = const {},
    required CancelToken cancel,
    TransferProgress? onProgress,
  }) async {
    for (var attempt = 1;; attempt++) {
      _check(cancel);
      final received = await output.exists() ? await output.length() : 0;
      RandomAccessFile? file;
      try {
        final request = http.Request('GET', Uri.parse(url))..headers.addAll(headers);
        if (received > 0) request.headers['range'] = 'bytes=$received-';
        final response = await client.send(request).timeout(stallTimeout);
        if (response.statusCode == 416 && received > 0) return; // Nothing left to ask for.
        _checkStatus(response.statusCode, url);

        final resumed = response.statusCode == 206;
        var bytes = resumed ? received : 0;
        final length = response.contentLength;
        final total = length == null ? 0 : bytes + length;
        file = await output.open(mode: resumed ? FileMode.append : FileMode.write);
        await for (final chunk in response.stream.timeout(stallTimeout)) {
          _check(cancel);
          await file.writeFrom(chunk);
          bytes += chunk.length;
          onProgress?.call(bytes: bytes, done: bytes, total: total);
        }
        if (total > 0 && bytes < total) throw const HttpException('La conexión se cortó antes de terminar');
        return;
      } catch (e) {
        await _retryOrThrow(e, attempt, url, cancel);
      } finally {
        await file?.close();
      }
    }
  }

  Future<(String, Uri)> _getText(Uri uri, Map<String, String> headers, CancelToken cancel) async {
    final (body, finalUri) = await _get(uri, headers, cancel);
    return (utf8.decode(body, allowMalformed: true), finalUri);
  }

  Future<Uint8List> _getSegment(HlsSegment segment, Map<String, String> headers, CancelToken cancel) async {
    final range = segment.byteRange;
    final (body, _) = await _get(segment.uri, {
      ...headers,
      if (range != null) 'range': 'bytes=${range.$1}-${range.$1 + range.$2 - 1}',
    }, cancel);
    if (range == null || body.length == range.$2) return body;
    // The server ignored the range and sent the whole file.
    return Uint8List.sublistView(body, range.$1, range.$1 + range.$2);
  }

  Future<(Uint8List, Uri)> _get(Uri uri, Map<String, String> headers, CancelToken cancel) async {
    for (var attempt = 1;; attempt++) {
      _check(cancel);
      try {
        final response = await client.send(http.Request('GET', uri)..headers.addAll(headers)).timeout(stallTimeout);
        _checkStatus(response.statusCode, uri.toString());
        final body = BytesBuilder(copy: false);
        await for (final chunk in response.stream.timeout(stallTimeout)) {
          _check(cancel);
          body.add(chunk);
        }
        final length = response.contentLength;
        if (length != null && body.length < length) throw const HttpException('Respuesta incompleta');
        // Relative URLs resolve against the address after redirects.
        final finalUri = response is http.BaseResponseWithUrl ? (response as http.BaseResponseWithUrl).url : uri;
        return (body.takeBytes(), finalUri);
      } catch (e) {
        await _retryOrThrow(e, attempt, uri.toString(), cancel);
      }
    }
  }

  void _check(CancelToken cancel) {
    if (cancel.isCancelled) throw DownloadCancelledException();
  }

  void _checkStatus(int status, String url) {
    if (status == 200 || status == 206) return;
    // Retrying the same URL is pointless: a fresh one is needed.
    if (status == 401 || status == 403 || status == 410) throw StreamExpiredException(status);
    throw HttpException('HTTP $status');
  }

  /// Waits before the next attempt, or throws when there is no point in one.
  Future<void> _retryOrThrow(Object error, int attempt, String url, CancelToken cancel) async {
    if (error is DownloadCancelledException || error is StreamExpiredException || error is FileSystemException) {
      throw error;
    }
    if (attempt >= maxAttempts) throw DownloadNetworkException('$error tras $attempt intentos: $url');
    final wait = backoff(attempt);
    LoggerService().debug('[Download] Intento $attempt fallido ($error), otro en ${wait.inSeconds} s: $url');
    await Future.any([Future<void>.delayed(wait), cancel.whenCancelled]);
    _check(cancel);
  }
}

/// Remembers next to a partial file how many segments are complete in it.
class _ResumeState {
  final File file;
  final String key;
  final _sinceSave = Stopwatch()..start();

  _ResumeState(this.file, this.key);

  /// Next segment to fetch and bytes to keep. [output] is cut there, dropping
  /// whatever was being written when the app closed.
  Future<(int, int)> load(File output) async {
    try {
      if (await file.exists() && await output.exists()) {
        final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        final next = json['next'] as int;
        final bytes = json['bytes'] as int;
        if (json['key'] == key && await output.length() >= bytes) {
          final handle = await output.open(mode: FileMode.append);
          await handle.truncate(bytes);
          await handle.close();
          return (next, bytes);
        }
      }
    } catch (e) {
      LoggerService().debug('[Download] No se puede reanudar, se empieza de nuevo: $e');
    }
    return (0, 0);
  }

  /// At most once per second: RTVE has segments of one second.
  Future<void> save(int next, int bytes, {bool force = false}) async {
    if (!force && _sinceSave.elapsedMilliseconds < 1000) return;
    _sinceSave.reset();
    try {
      await file.writeAsString(jsonEncode({'key': key, 'next': next, 'bytes': bytes}));
    } on FileSystemException catch (e) {
      // Only means resuming from further back.
      LoggerService().debug('[Download] No se pudo guardar el progreso: $e');
    }
  }
}
