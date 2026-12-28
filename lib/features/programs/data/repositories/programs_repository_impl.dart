import 'package:dartz/dartz.dart';
import '../../../../core/entities/content_source.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/utils/logger_service.dart';
import '../../domain/entities/program_category.dart';
import '../../domain/repositories/programs_repository.dart';
import '../datasources/programs_local_data_source.dart';
import '../datasources/programs_remote_data_source.dart';
import '../models/program_model.dart';

/// The catalog comes from the network, and is saved to have something to show
/// when there is none.
class ProgramsRepositoryImpl implements ProgramsRepository {
  final Map<ContentSource, ProgramsRemoteDataSource> remoteDataSources;
  final ProgramsLocalDataSource localDataSource;

  ProgramsRepositoryImpl({required this.remoteDataSources, required this.localDataSource});

  @override
  Future<Either<Failure, ProgramsResult>> getPrograms({
    required ContentSource source,
    required ProgramCategory category,
    int page = 0,
    bool refresh = false,
  }) async {
    // Mediaset only offers live channels: it has no catalog data source.
    final dataSource = remoteDataSources[source];
    if (dataSource == null) return const Right(ProgramsResult([], isLast: true));
    try {
      final result = await dataSource.getPrograms(category: category, page: page, refresh: refresh);
      await localDataSource.cachePrograms(result.programs);
      return Right(ProgramsResult(result.programs, isLast: result.isLast));
    } catch (e) {
      LoggerService().warning('[Programs] ${source.label}, ${category.name}, página $page: $e');
      // The saved catalog is not split into pages: it stands in for the first
      // one. Returning it for the others would never get to the end.
      if (page == 0) {
        final saved = await _saved(source, category);
        if (saved.isNotEmpty) return Right(ProgramsResult(saved, isLast: true));
      }
      return Left(NetworkFailure('No se pudo cargar el catálogo de ${source.label}'));
    }
  }

  Future<List<ProgramModel>> _saved(ContentSource source, ProgramCategory category) async {
    try {
      return await localDataSource.getLastPrograms(source: source, category: category);
    } catch (e) {
      LoggerService().warning('[Programs] No se pudo leer el catálogo guardado: $e');
      return const [];
    }
  }
}
