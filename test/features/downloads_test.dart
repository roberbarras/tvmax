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
import 'package:tvflix/features/player/domain/repositories/player_repository.dart';
import 'package:tvflix/features/player/domain/usecases/download_video.dart';
import 'package:tvflix/features/player/presentation/providers/downloads_provider.dart';
import 'package:tvflix/features/settings/presentation/providers/settings_provider.dart';

/// Writes a small file where the real data sources would put the video.
class FakePlayerRepository implements PlayerRepository {
  final audioUrls = <String?>[];

  @override
  Future<Either<Failure, String>> downloadVideo(String url, String fileName,
      {String? audioUrl, String? customPath, Function(int)? onStart}) async {
    audioUrls.add(audioUrl);
    final file = File(p.join(customPath!, '$fileName.mp4'));
    await file.writeAsString('video from $url');
    return Right(file.path);
  }

  @override
  Future<Either<Failure, void>> playVideo(String url) async => const Right(null);
}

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
        options: OpenDatabaseOptions(version: 5, onCreate: DatabaseHelper.createDB, singleInstance: false));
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
      downloadVideoUseCase: DownloadVideo(repository),
      settingsProvider: settings,
      store: store,
      enableNotifications: false,
    );
    await provider.ready;
    return provider;
  }

  Future<void> downloadEpisode(DownloadsProvider provider, String id) async {
    provider.addDownload(id, 'El Hormiguero - Programa $id [1280x720]', 'https://example.com/$id.m3u8',
        audioUrl: 'https://example.com/$id-audio-es.m3u8', episodeTitle: 'Programa $id', programId: 'fmt1', programTitle: 'El Hormiguero', quality: '1280x720');
    for (var i = 0; i < 1000 && provider.downloadFor(id)!.status != DownloadStatus.completed; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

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
    expect(repository.audioUrls, ['https://example.com/ep1-audio-es.m3u8']);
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
      provider.addDownload(id, 'El Hormiguero - Luis Fonsi [640x360]', 'https://example.com/$id.m3u8',
          episodeTitle: 'Luis Fonsi', programId: 'fmt1', programTitle: 'El Hormiguero', quality: '640x360');
      for (var i = 0; i < 1000 && provider.downloadFor(id)!.status != DownloadStatus.completed; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }
    expect(p.basename(provider.localFileFor('a1')!), 'El Hormiguero - Luis Fonsi 640x360.mp4');
    expect(p.basename(provider.localFileFor('b2')!), 'El Hormiguero - Luis Fonsi 640x360 b2.mp4');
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
    provider.addDownload('visit1', 'El Hormiguero - Luis Fonsi [640x360]', 'u',
        episodeTitle: 'Luis Fonsi', programId: 'fmt1', programTitle: 'El Hormiguero', quality: '640x360');
    for (var i = 0; i < 1000 && !provider.isDownloaded('visit1'); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await provider.adoptExistingFiles(programId: 'fmt1', programTitle: 'El Hormiguero', episodes: const [
      Episode(id: 'visit1', title: 'Luis Fonsi', description: ''),
      Episode(id: 'visit2', title: 'Luis Fonsi', description: ''),
    ]);
    expect(provider.downloads.map((d) => d.id), ['visit1']);
    provider.dispose();
  });
}
