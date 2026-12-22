import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:tvflix/core/error/exceptions.dart';
import 'package:tvflix/core/error/failures.dart';
import 'package:tvflix/core/utils/hls_utils.dart';
import 'package:tvflix/features/player/data/download/media_tools.dart';
import 'package:tvflix/features/player/data/download/segment_downloader.dart';
import 'package:tvflix/features/player/data/download/video_downloader.dart';
import 'package:tvflix/features/player/data/download_paths.dart';
import 'package:tvflix/features/player/data/repositories/player_repository_impl.dart';
import 'package:tvflix/features/player/domain/entities/download_task.dart';

/// Joins the files by writing one after the other.
class FakeTools implements MediaTools {
  Object? failure;

  /// Where the last video was written.
  String? wroteTo;

  @override
  Future<void> mux({required String video, String? audio, required String output, required CancelToken cancel}) async {
    wroteTo = output;
    final sound = audio == null ? '' : '+${await File(audio).readAsString()}';
    await File(output).writeAsString('${await File(video).readAsString()}$sound');
    if (failure != null) throw failure!;
  }

  @override
  Future<void> saveStream(String url, String output, {required Map<String, String> headers, required CancelToken cancel}) =>
      File(output).writeAsString('dash');
}

/// A server with a video of 6 segments ("0"…"5") and an audio of 3 ("a"…"c").
class FakeServer {
  final requests = <String>[];

  /// What to answer to a path the next times, before answering normally.
  final trouble = <String, List<Object>>{};

  static String _playlist(Iterable<String> names) =>
      '#EXTM3U\n${names.map((n) => '#EXTINF:2.0,\n$n.ts?token=x\n').join()}#EXT-X-ENDLIST\n';

  late final client = MockClient((request) async {
    final path = request.url.path.substring(1);
    requests.add(path);
    final problems = trouble[path];
    if (problems != null && problems.isNotEmpty) {
      final problem = problems.removeAt(0);
      if (problem is int) return http.Response('error', problem);
      if (problem is Future) await problem;
      if (problem is Exception) throw problem;
    }
    return switch (path) {
      'video.m3u8' => http.Response(_playlist(['0', '1', '2', '3', '4', '5']), 200),
      'audio.m3u8' => http.Response(_playlist(['a', 'b', 'c']), 200),
      'drm.m3u8' => http.Response('#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="k"\n#EXTINF:2,\n0.ts\n', 200),
      'master.m3u8' => http.Response(
          '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=640x360\nlow.m3u8\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=9,RESOLUTION=1280x720\nvideo.m3u8\n',
          200),
      'whole.mp4' => _file(request),
      _ => http.Response(p.basenameWithoutExtension(path), 200),
    };
  });

  static http.Response _file(http.Request request) {
    const content = '0123456789';
    final range = request.headers['range'];
    if (range == null) return http.Response(content, 200);
    return http.Response(content.substring(int.parse(RegExp(r'\d+').firstMatch(range)![0]!)), 206);
  }
}

void main() {
  late Directory root;
  late FakeServer server;
  late FakeTools tools;
  late VideoDownloader downloader;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('tvmax_segments_');
    server = FakeServer();
    tools = FakeTools();
    downloader = VideoDownloader(
      client: server.client,
      segments: SegmentDownloader(client: server.client, maxAttempts: 3, backoff: (_) => Duration.zero),
      tools: tools,
      workRoot: () async => Directory(p.join(root.path, 'work')),
    );
  });
  tearDown(() => root.delete(recursive: true));

  DownloadRequest request(String file, {String? audio}) => DownloadRequest(
        id: 'ep/1',
        url: 'https://cdn.test/$file',
        audioUrl: audio == null ? null : 'https://cdn.test/$audio',
        fileName: 'Vídeo',
        directory: p.join(root.path, 'out'),
      );

  Future<String> download(DownloadRequest request, {CancelToken? cancel}) async =>
      File(await downloader.download(request, cancel: cancel ?? CancelToken())).readAsString();

  List<FileSystemEntity> workFolders() {
    final work = Directory(p.join(root.path, 'work'));
    return work.existsSync() ? work.listSync() : const [];
  }

  test('joins every segment in order with its separate audio, and cleans up', () async {
    expect(await download(request('video.m3u8', audio: 'audio.m3u8')), '012345+abc');
    expect(workFolders(), isEmpty);
  });

  test('segments that arrive out of order are written in order', () async {
    server.trouble['0.ts'] = [Future<void>.delayed(const Duration(milliseconds: 50))];
    expect(await download(request('video.m3u8')), '012345');
  });

  test('a segment that fails is asked for again, never skipped', () async {
    server.trouble['2.ts'] = [503, const SocketException('cortado')];
    expect(await download(request('video.m3u8')), '012345');
    expect(server.requests.where((r) => r == '2.ts'), hasLength(3));
  });

  test('after giving up, the next try continues where it was', () async {
    server.trouble['4.ts'] = [500, 500, 500];
    await expectLater(download(request('video.m3u8')), throwsA(isA<DownloadNetworkException>()));
    expect(File(p.join(root.path, 'out', 'Vídeo.mp4')).existsSync(), isFalse);

    server.requests.clear();
    expect(await download(request('video.m3u8')), '012345');
    expect(server.requests, isNot(contains('0.ts')), reason: 'already on disk');
  });

  test('what was half written when the app closed is discarded', () async {
    server.trouble['4.ts'] = [500, 500, 500];
    await expectLater(download(request('video.m3u8')), throwsA(anything));
    final part = File(p.join(workFolders().single.path, 'video.part'));
    await part.writeAsString('BASURA', mode: FileMode.append);
    expect(await download(request('video.m3u8')), '012345');
  });

  test('an expired link is reported at once, to get a new one', () async {
    server.trouble['3.ts'] = [403];
    await expectLater(download(request('video.m3u8')), throwsA(isA<StreamExpiredException>()));
    expect(server.requests.where((r) => r == '3.ts'), hasLength(1));
    expect(PlayerRepositoryImpl.failureFor(StreamExpiredException(403)).isTransient, isTrue);
  });

  test('protected streams are refused', () async {
    await expectLater(download(request('drm.m3u8')), throwsA(isA<DrmProtectedException>()));
    expect(PlayerRepositoryImpl.failureFor(DrmProtectedException()).isTransient, isFalse);
  });

  test('cancelling stops asking for segments', () async {
    final cancel = CancelToken();
    server.trouble['1.ts'] = [Future<void>.delayed(const Duration(milliseconds: 30))];
    final result = PlayerRepositoryImpl(downloader: downloader).downloadVideo(
      request('video.m3u8', audio: 'audio.m3u8'),
      cancel: cancel,
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    cancel.cancel();
    expect((await result).fold((f) => f.kind, (_) => null), DownloadFailureKind.cancelled);
    expect(server.requests, isNot(contains('5.ts')));
    expect(File(p.join(root.path, 'out', 'Vídeo.mp4')).existsSync(), isFalse);
  });

  test('"Auto" takes the best quality of the master playlist', () async {
    expect(await download(request('master.m3u8')), '012345');
    expect(server.requests, isNot(contains('low.m3u8')));
  });

  test('a plain MP4 is resumed from the byte it stopped at', () async {
    final work = Directory(p.join(root.path, 'work', 'ep_1'))..createSync(recursive: true);
    File(p.join(work.path, 'video.part')).writeAsStringSync('0123');
    expect(await download(request('whole.mp4')), '0123456789');
  });

  test('the video only gets its name, and counts as one, once it is whole', () async {
    final path = await downloader.download(request('video.m3u8'), cancel: CancelToken());
    expect(tools.wroteTo, DownloadPaths.unfinished(path));
    expect(DownloadPaths.isMediaFile(tools.wroteTo!), isFalse);
    expect(DownloadPaths.isMediaFile(path), isTrue);
    expect(File(tools.wroteTo!).existsSync(), isFalse);

    // The app was killed while joining, and the user deletes the download.
    File(tools.wroteTo!).writeAsStringSync('half');
    await DownloadPaths.deleteWithLeftovers(path);
    expect(File(path).existsSync() || File(tools.wroteTo!).existsSync(), isFalse);
  });

  test('if joining fails, no broken video is left but the download can be resumed', () async {
    tools.failure = MediaToolException('No space left on device');
    await expectLater(download(request('video.m3u8')), throwsA(isA<MediaToolException>()));
    expect(File(p.join(root.path, 'out', 'Vídeo.mp4')).existsSync(), isFalse);

    tools.failure = null;
    server.requests.clear();
    expect(await download(request('video.m3u8')), '012345');
    expect(server.requests.toSet(), {'video.m3u8'}, reason: 'every segment is on disk');
    expect(PlayerRepositoryImpl.failureFor(MediaToolException('No space left')).kind, DownloadFailureKind.noSpace);
  });

  test('progress grows up to the end', () async {
    final seen = <DownloadProgress>[];
    await downloader.download(request('video.m3u8'), cancel: CancelToken(), onProgress: seen.add);
    expect(seen.last.finishing, isTrue);
    expect(seen.last.fraction, 1);
    expect(seen.last.bytes, 6);
  });

  test('partial files of downloads no longer in the list are deleted', () async {
    for (final id in ['a', 'b']) {
      Directory(p.join(root.path, 'work', id)).createSync(recursive: true);
    }
    await downloader.discardAllExcept({'b'});
    expect(workFolders().map((e) => p.basename(e.path)), ['b']);
  });

  test('a folder that cannot be written to is reported as such', () async {
    File(p.join(root.path, 'out')).writeAsStringSync('no soy una carpeta');
    await expectLater(download(request('video.m3u8')), throwsA(isA<FolderNotWritableException>()));
  });

  group('HlsUtils.segments', () {
    final base = Uri.parse('https://cdn.test/v/list.m3u8');

    test('byte ranges continue where the previous one ended', () {
      final segments = HlsUtils.segments(
          '#EXTM3U\n#EXT-X-MAP:URI="all.mp4",BYTERANGE="100@0"\n'
          '#EXTINF:4,\n#EXT-X-BYTERANGE:50@100\nall.mp4\n#EXTINF:4.5,\n#EXT-X-BYTERANGE:60\nall.mp4\n',
          base);
      expect(segments.map((s) => s.byteRange), [(0, 100), (100, 50), (150, 60)]);
      expect(segments.last.duration, const Duration(milliseconds: 4500));
      expect(segments.first.uri.toString(), 'https://cdn.test/v/all.mp4');
    });
  });
}
