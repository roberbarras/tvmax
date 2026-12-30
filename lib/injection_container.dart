import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'core/database/database_helper.dart';
import 'core/entities/content_source.dart';
import 'core/providers/navigation_provider.dart';
import 'features/episodes/data/datasources/episodes_local_data_source.dart';
import 'features/episodes/data/datasources/episodes_remote_data_source.dart';
import 'features/episodes/data/datasources/mediaset_episodes_remote_data_source.dart';
import 'features/episodes/data/datasources/rtve_episodes_remote_data_source.dart';
import 'features/episodes/data/repositories/episodes_repository_impl.dart';
import 'features/episodes/domain/repositories/episodes_repository.dart';
import 'features/episodes/domain/usecases/get_episodes.dart';
import 'features/episodes/domain/usecases/get_streaming_url.dart';
import 'features/episodes/presentation/providers/episodes_provider.dart';
import 'features/favorites/presentation/providers/favorites_provider.dart';
import 'features/films/data/rtve_films_service.dart';
import 'features/films/presentation/providers/films_provider.dart';
import 'features/live/data/live_guide_service.dart';
import 'features/live/data/live_service.dart';
import 'features/live/presentation/providers/live_guide_provider.dart';
import 'features/player/data/datasources/downloads_local_data_source.dart';
import 'features/player/data/download/download_notifications.dart';
import 'features/player/data/download/media_tools.dart';
import 'features/player/data/download/segment_downloader.dart';
import 'features/player/data/download/video_downloader.dart';
import 'features/player/data/repositories/player_repository_impl.dart';
import 'features/player/domain/repositories/player_repository.dart';
import 'features/player/domain/usecases/download_video.dart';
import 'features/player/presentation/providers/downloads_provider.dart';
import 'features/programs/data/datasources/programs_local_data_source.dart';
import 'features/programs/data/datasources/programs_remote_data_source.dart';
import 'features/programs/data/datasources/mediaset_programs_remote_data_source.dart';
import 'features/programs/data/datasources/rtve_programs_remote_data_source.dart';
import 'features/programs/data/repositories/programs_repository_impl.dart';
import 'features/programs/domain/entities/program_category.dart';
import 'features/programs/domain/repositories/programs_repository.dart';
import 'features/programs/domain/usecases/get_programs.dart';
import 'features/programs/presentation/providers/catalog_provider.dart';
import 'features/settings/data/diagnostics_service.dart';
import 'features/settings/presentation/providers/settings_provider.dart';

final sl = GetIt.instance;

/// Adding a provider: a value in [ContentSource], its data sources in the two
/// maps below and, if it has live channels, an entry in [LiveService].
Future<void> init() async {
  //! External
  final sharedPreferences = await SharedPreferences.getInstance();
  sl.registerLazySingleton(() => sharedPreferences);
  sl.registerLazySingleton(() => http.Client());

  //! Core
  sl.registerLazySingleton(() => DatabaseHelper.instance);
  sl.registerLazySingleton(() => NavigationProvider(sharedPreferences: sl()));

  //! Settings
  sl.registerLazySingleton(() => SettingsProvider(sharedPreferences: sl()));
  sl.registerLazySingleton(() => DiagnosticsService());

  //! Favorites
  sl.registerLazySingleton(() => FavoritesProvider(dbHelper: sl()));

  //! Programs
  sl.registerFactoryParam<CatalogProvider, ProgramCategory, void>((category, _) => CatalogProvider(
        category: category,
        getPrograms: sl(),
        favoritesProvider: sl(),
        settingsProvider: sl(),
      ));
  sl.registerLazySingleton(() => GetPrograms(sl()));
  sl.registerLazySingleton<ProgramsRepository>(() => ProgramsRepositoryImpl(
        remoteDataSources: {
          ContentSource.atresplayer: AtresplayerProgramsRemoteDataSource(client: sl()),
          ContentSource.rtve: RtveProgramsRemoteDataSource(client: sl()),
          ContentSource.mediaset: MediasetProgramsRemoteDataSource(client: sl()),
        },
        localDataSource: ProgramsLocalDataSource(database: () => sl<DatabaseHelper>().database),
      ));

  //! Episodes
  sl.registerFactory(() => EpisodesProvider(getEpisodes: sl(), getStreamingUrl: sl()));
  sl.registerLazySingleton(() => GetEpisodes(sl()));
  sl.registerLazySingleton(() => GetStreamingUrl(sl()));
  sl.registerLazySingleton<EpisodesRepository>(() => EpisodesRepositoryImpl(
        remoteDataSources: {
          ContentSource.atresplayer: AtresplayerEpisodesRemoteDataSource(client: sl(), sharedPreferences: sl()),
          ContentSource.rtve: RtveEpisodesRemoteDataSource(client: sl()),
          ContentSource.mediaset: MediasetEpisodesRemoteDataSource(client: sl()),
        },
        localDataSource: EpisodesLocalDataSourceImpl(databaseHelper: sl()),
      ));

  //! Films
  sl.registerLazySingleton(() => RtveFilmsService(client: sl()));
  sl.registerFactory(() => FilmsProvider(service: sl(), settingsProvider: sl()));

  //! Live
  sl.registerLazySingleton(() => LiveService(client: sl()));
  sl.registerFactory(() => LiveGuideProvider(service: LiveGuideService(client: sl())));

  //! Downloads
  sl.registerFactory(() => DownloadsProvider(
        downloadVideo: sl(),
        settingsProvider: sl(),
        store: sl(),
        getStreamingUrl: sl(),
        notifications: DownloadNotifications(),
      ));
  sl.registerLazySingleton(() => DownloadVideo(sl()));
  sl.registerLazySingleton<PlayerRepository>(() => PlayerRepositoryImpl(
        downloader: VideoDownloader(client: sl(), segments: SegmentDownloader(client: sl()), tools: MediaTools()),
      ));
  sl.registerLazySingleton(() => DownloadsLocalDataSource(database: () => sl<DatabaseHelper>().database));
}
