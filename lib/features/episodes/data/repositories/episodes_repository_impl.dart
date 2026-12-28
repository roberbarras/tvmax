import 'package:dartz/dartz.dart';
import '../../../../core/entities/content_source.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/utils/logger_service.dart';
import '../../domain/entities/episode.dart';
import '../../domain/repositories/episodes_repository.dart';
import '../datasources/episodes_remote_data_source.dart';
import '../datasources/episodes_local_data_source.dart';

class EpisodesRepositoryImpl implements EpisodesRepository {
  final Map<ContentSource, EpisodesRemoteDataSource> remoteDataSources;
  final EpisodesLocalDataSource localDataSource;

  EpisodesRepositoryImpl({
    required this.remoteDataSources,
    required this.localDataSource,
  });

  @override
  Future<Either<Failure, List<Episode>>> getEpisodes(
    String formatId, {
    int page = 0,
    ContentSource source = ContentSource.atresplayer,
  }) async {
    // Mediaset only offers live channels: it has no catalog data source.
    final dataSource = remoteDataSources[source];
    if (dataSource == null) return const Right([]);
    try {
      final remoteEpisodes = await dataSource.getEpisodes(formatId, page: page);
      await localDataSource.cacheEpisodes(remoteEpisodes, formatId);
      return Right(remoteEpisodes);
    } catch (e) {
      LoggerService().warning('[Episodes] ${source.label}, programa $formatId, página $page: $e');
      // The saved episodes stand in for the first page only: they are not split
      // into pages, and returning them for every one would never end.
      if (page == 0) {
        try {
          return Right(await localDataSource.getLastEpisodes(formatId));
        } on CacheException {
          // Nothing saved for this program.
        }
      }
      return const Left(NetworkFailure('No se pudieron cargar los episodios'));
    }
  }

  @override
  Future<Either<Failure, String>> getStreamingUrl(
    String contentId, {
    ContentSource source = ContentSource.atresplayer,
  }) async {
    final dataSource = remoteDataSources[source];
    if (dataSource == null) return const Left(ServerFailure('Este vídeo ya no está disponible', 404));
    try {
      final url = await dataSource.getStreamingUrl(contentId);
      return Right(url);
    } on DrmProtectedException {
      return const Left(DrmProtectedFailure());
    } on PremiumContentException catch (e) {
      return Left(PremiumContentFailure('Contenido Premium o No Disponible', e.statusCode));
    } on ServerException catch (e) {
      if (e.statusCode == 404) return const Left(ServerFailure('Este vídeo ya no está disponible', 404));
      return Left(ServerFailure('El servidor no responde bien (${e.statusCode ?? 'sin código'})', e.statusCode));
    } catch (e) {
      LoggerService().warning('[Episodes] ${source.label}, enlace de $contentId: $e');
      return const Left(NetworkFailure('No se pudo conectar con el servidor'));
    }
  }
}
