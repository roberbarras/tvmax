import 'dart:async';
import 'dart:io';
import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tvflix/core/database/database_helper.dart';
import 'package:tvflix/core/entities/content_source.dart';
import 'package:tvflix/core/error/failures.dart';
import 'package:tvflix/features/episodes/domain/entities/episode.dart';
import 'package:tvflix/features/player/data/datasources/downloads_local_data_source.dart';
import 'package:tvflix/features/player/domain/entities/download_item.dart';
import 'package:tvflix/features/player/domain/entities/download_task.dart';
import 'package:tvflix/features/player/domain/repositories/player_repository.dart';
import 'package:tvflix/features/player/domain/usecases/download_video.dart';
import 'package:tvflix/features/player/presentation/providers/downloads_provider.dart';
import 'package:tvflix/features/settings/presentation/providers/settings_provider.dart';

/// Writes a small file where the real downloader would put the video.
class FakePlayerRepository implements PlayerRepository {
  final requests = <DownloadRequest>[];
  final discarded = <String>[];
  Set<String>? kept;

  /// Failures to return, one per call, before starting to succeed.
  final failures = <DownloadFailure>[];

  /// When set, downloads wait for it (or for being cancelled).
  Completer<void>? gate;
  int running = 0;
  int maxRunning = 0;

  @override
  Future<Either<DownloadFailure, String>> downloadVideo(DownloadRequest request,
      {required CancelToken cancel, void Function(DownloadProgress progress)? onProgress}) async {
    requests.add(request);
    if (++running > maxRunning) maxRunning = running;
    onProgress?.call(const DownloadProgress(fraction: 0.5, bytes: 10));
    if (gate != null) await Future.any([gate!.future, cancel.whenCancelled]);
    running--;
    if (cancel.isCancelled) return const Left(DownloadFailure(DownloadFailureKind.cancelled, 'x'));
    if (failures.isNotEmpty) return Left(failures.removeAt(0));
    final file = File(p.join(request.directory, '${request.fileName}.mp4'));
    await file.writeAsString('video from ${request.url}');
    return Right(file.path);
  }

  @override
  Future<void> discardPartial(String id) async => discarded.add(id);

  @override
  Future<void> discardPartialsExcept(Set<String> ids) async => kept = ids;
}

DownloadItem hormiguero(String id, {String? episode, String quality = '1280x720'}) => DownloadItem(
      id: id,
      title: 'El Hormiguero - ${episode ?? 'Programa $id'} [$quality]',
      url: 'https://example.com/$id.m3u8',
      audioUrl: 'https://example.com/$id-audio-es.m3u8',
      episodeTitle: episode ?? 'Programa $id',
      programId: 'fmt1',
      programTitle: 'El Hormiguero',
      quality: quality,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Directory folder;
  late Database db;
  late DownloadsLocalDataSource store;
  late SettingsProvider settings;
  late FakePlayerRepository repository;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('tvmax_downloads_');
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(version: DatabaseHelper.schemaVersion, onCreate: DatabaseHelper.createDB, singleInstance: false));
    store = DownloadsLocalDataSource(database: () async => db);
    SharedPreferences.setMockInitialValues({'download_path': folder.path});
    settings = SettingsProvider(sharedPreferences: await SharedPreferences.getInstance());
    await settings.loadSettings();
    repository = FakePlayerRepository();
  });

  tearDown(() async {
    await db.close();
    await folder.delete(recursive: true);
  });

  /// A provider as on app start: it loads the saved list and checks the disk.
  Future<DownloadsProvider> openApp() async {
    final provider = DownloadsProvider(
      downloadVideo: DownloadVideo(repository),
      settingsProvider: settings,
      store: store,
      retryDelay: Duration.zero,
    );
    await provider.ready;
    return provider;
  }

  Future<void> waitFor(bool Function() condition) async {
    for (var i = 0; i < 500 && !condition(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(condition(), isTrue);
  }

  Future<void> download(DownloadsProvider provider, DownloadItem item) async {
    await provider.addDownload(item);
    await waitFor(() => provider.isDownloaded(item.id));
    // Saved too, so that a test can "close the app" right after.
    while (!(await store.getAll()).any((d) => d.id == item.id && d.status == DownloadStatus.completed)) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  Future<void> downloadEpisode(DownloadsProvider provider, String id) => download(provider, hormiguero(id));

  test('a finished download is still listed, on disk and playable after restarting', () async {
    final first = await openApp();
    await downloadEpisode(first, 'ep1');
    first.dispose();

    final second = await openApp();
    final item = second.downloadFor('ep1')!;
    expect(item.status, DownloadStatus.completed);
    expect(item.episodeTitle, 'Programa ep1');
    expect(item.programTitle, 'El Hormiguero');
    expect(item.quality, '1280x720');
    expect(item.fileSize, greaterThan(0));
    expect(item.audioUrl, 'https://example.com/ep1-audio-es.m3u8'); // kept for retries
    expect(repository.requests.single.audioUrl, 'https://example.com/ep1-audio-es.m3u8');
    expect(second.isDownloaded('ep1'), isTrue);
    expect(second.localFileFor('ep1'), p.join(folder.path, 'El Hormiguero - Programa ep1 1280x720.mp4'));
    expect(second.programHasDownloads('fmt1', 'El Hormiguero'), isTrue);
    second.dispose();
  });

  test('a download whose file was deleted shows as missing and can be removed from the list', () async {
    final first = await openApp();
    await downloadEpisode(first, 'ep1');
    await File(first.localFileFor('ep1')!).delete();
    first.dispose();

    final second = await openApp();
    expect(second.downloadFor('ep1')!.status, DownloadStatus.missing);
    expect(second.isDownloaded('ep1'), isFalse);
    expect(second.localFileFor('ep1'), isNull);
    expect(second.programHasDownloads('fmt1', 'El Hormiguero'), isFalse);

    await second.removeFromList('ep1');
    expect(second.downloads, isEmpty);
    expect(await store.getAll(), isEmpty);
    second.dispose();
  });

  test('a download still running when the app closed comes back as interrupted', () async {
    await store.save(DownloadItem(id: 'ep2', title: 'X - Y [Auto]', url: 'u', status: DownloadStatus.downloading));

    final provider = await openApp();
    expect(provider.downloadFor('ep2')!.status, DownloadStatus.interrupted);
    expect(provider.downloadFor('ep2')!.canRetry, isTrue);
    expect((await store.getAll()).single.status, DownloadStatus.interrupted);
    provider.dispose();
  });

  test('deleting a download removes the file and the entry', () async {
    final provider = await openApp();
    await downloadEpisode(provider, 'ep1');
    final path = provider.localFileFor('ep1')!;

    await provider.deleteDownload('ep1');
    expect(await File(path).exists(), isFalse);
    expect(provider.downloadFor('ep1'), isNull);
    expect(await store.getAll(), isEmpty);
    provider.dispose();
  });

  test('files downloaded by older versions are recognised by their name', () async {
    // Names written before downloads were saved: "Programa - Episodio [calidad]", sanitised.
    await File(p.join(folder.path, 'La Revuelta - Episodio 1 1280x720.mp4')).writeAsString('x');
    await File(p.join(folder.path, 'La Revuelta - Episodio 10 Auto.mp4.part')).writeAsString('x');

    final provider = await openApp();
    expect(provider.programHasDownloads('rtve1', 'La Revuelta'), isTrue);
    expect(provider.programHasDownloads('rtve2', 'Otro programa'), isFalse);

    await provider.adoptExistingFiles(programId: 'rtve1', programTitle: 'La Revuelta', episodes: const [
      Episode(id: 'v1', title: 'Episodio 1', description: '', source: ContentSource.rtve),
      Episode(id: 'v10', title: 'Episodio 10', description: '', source: ContentSource.rtve),
    ]);

    expect(provider.isDownloaded('v1'), isTrue);
    expect(provider.downloadFor('v1')!.quality, '1280x720');
    expect(provider.downloadFor('v1')!.source, ContentSource.rtve);
    // Only a partial file for episode 10, and "Episodio 1" must not match it.
    expect(provider.downloadFor('v10'), isNull);
    expect((await store.getAll()).map((d) => d.id), ['v1']);
    provider.dispose();
  });

  test('episodes with the same title are downloaded to different files', () async {
    final provider = await openApp();
    for (final id in ['a1', 'b2']) {
      await download(provider, hormiguero(id, episode: 'Luis Fonsi', quality: '640x360'));
    }
    expect(p.basename(provider.localFileFor('a1')!), 'El Hormiguero - Luis Fonsi 640x360.mp4');
    expect(p.basename(provider.localFileFor('b2')!), 'El Hormiguero - Luis Fonsi 640x360 b2.mp4');
    provider.dispose();
  });

  test('two episodes with the same title downloading at once do not share a file', () async {
    final provider = await openApp();
    await Future.wait([
      for (final id in ['a1', 'b2']) provider.addDownload(hormiguero(id, episode: 'Luis Fonsi')),
    ]);
    await waitFor(() => provider.isDownloaded('a1') && provider.isDownloaded('b2'));
    expect(provider.localFileFor('a1'), isNot(provider.localFileFor('b2')));
    provider.dispose();
  });

  test('an old file is not guessed when several episodes share its title', () async {
    await File(p.join(folder.path, 'El Hormiguero - Luis Fonsi 640x360.mp4')).writeAsString('x');

    final provider = await openApp();
    await provider.adoptExistingFiles(programId: 'fmt1', programTitle: 'El Hormiguero', episodes: const [
      Episode(id: 'visit1', title: 'Luis Fonsi', description: ''),
      Episode(id: 'visit2', title: 'Luis Fonsi', description: ''),
    ]);
    expect(provider.downloads, isEmpty);
    provider.dispose();
  });

  test('a file that belongs to a download is not given to another episode', () async {
    final provider = await openApp();
    await download(provider, hormiguero('visit1', episode: 'Luis Fonsi', quality: '640x360'));
    await provider.adoptExistingFiles(programId: 'fmt1', programTitle: 'El Hormiguero', episodes: const [
      Episode(id: 'visit1', title: 'Luis Fonsi', description: ''),
      Episode(id: 'visit2', title: 'Luis Fonsi', description: ''),
    ]);
    expect(provider.downloads.map((d) => d.id), ['visit1']);
    provider.dispose();
  });

  test('new files keep their accents and are recognised after reinstalling', () async {
    await File(p.join(folder.path, 'Españoles en el mundo - Bogotá año 2 1280x720.mp4')).writeAsString('x');
    // The same title as versions up to 1.2 wrote it.
    await File(p.join(folder.path, 'Aqu la Tierra - Otoo Auto.mp4')).writeAsString('x');

    final provider = await openApp();
    expect(provider.programHasDownloads('p1', 'Españoles en el mundo'), isTrue);
    expect(provider.programHasDownloads('p2', 'Aquí la Tierra'), isTrue);
    await provider.adoptExistingFiles(
        programId: 'p1',
        programTitle: 'Españoles en el mundo',
        episodes: const [Episode(id: 'e1', title: '¡Bogotá, año 2!', description: '')]);
    await provider.adoptExistingFiles(
        programId: 'p2',
        programTitle: 'Aquí la Tierra',
        episodes: const [Episode(id: 'e2', title: 'Otoño', description: '')]);
    expect(provider.isDownloaded('e1'), isTrue);
    expect(provider.isDownloaded('e2'), isTrue);
    provider.dispose();
  });

  test('a cut connection is retried by itself', () async {
    repository.failures.addAll(List.filled(2, const DownloadFailure(DownloadFailureKind.network, 'Sin conexión')));
    final provider = await openApp();
    await downloadEpisode(provider, 'ep1');
    expect(repository.requests, hasLength(3));
    expect(provider.downloadFor('ep1')!.error, isNull);
    provider.dispose();
  });

  test('a failure that would repeat stops, says why and can be retried', () async {
    repository.failures.add(const DownloadFailure(DownloadFailureKind.noSpace, 'No queda espacio'));
    final provider = await openApp();
    final errors = <String>[];
    provider.errorStream.listen(errors.add);
    await provider.addDownload(hormiguero('ep1'));
    await waitFor(() => provider.downloadFor('ep1')!.status == DownloadStatus.failed);
    await waitFor(() => !provider.hasActiveDownloads && errors.isNotEmpty);
    expect(repository.requests, hasLength(1));
    expect(errors.single, contains('No queda espacio'));
    expect((await store.getAll()).single.error, 'No queda espacio');

    await provider.retryDownload('ep1');
    await waitFor(() => provider.isDownloaded('ep1'));
    provider.dispose();
  });

  test('only two downloads run at once and the rest wait their turn', () async {
    repository.gate = Completer();
    final provider = await openApp();
    for (final id in ['a', 'b', 'c', 'd']) {
      await provider.addDownload(hormiguero(id));
    }
    await waitFor(() => repository.requests.length == 2);
    expect(provider.activeCount, 4);
    expect(provider.downloadFor('c')!.status, DownloadStatus.queued);
    expect(provider.progressOf('a').value.fraction, 0.5);

    repository.gate!.complete();
    await waitFor(() => provider.downloads.every((d) => d.status == DownloadStatus.completed));
    expect(repository.maxRunning, 2);
    expect(repository.requests.take(2).map((r) => r.id).toSet(), {'a', 'b'}, reason: 'oldest first');
    provider.dispose();
  });

  test('cancelling stops the download, cleans up and is not an error', () async {
    repository.gate = Completer();
    final provider = await openApp();
    final errors = <String>[];
    provider.errorStream.listen(errors.add);
    await provider.addDownload(hormiguero('ep1'));
    await waitFor(() => repository.requests.isNotEmpty);

    await provider.cancelDownload('ep1');
    expect(provider.downloads, isEmpty);
    expect(await store.getAll(), isEmpty);
    expect(repository.discarded, ['ep1']);
    expect(errors, isEmpty);
    provider.dispose();
  });

  test('partial files of downloads that can continue are kept on start', () async {
    await store.save(DownloadItem(id: 'half', title: 'X - Y [Auto]', url: 'u', status: DownloadStatus.interrupted));
    final provider = await openApp();
    expect(repository.kept, {'half'});
    provider.dispose();
  });
}
