import 'package:dartz/dartz.dart';
import 'package:equatable/equatable.dart';
import '../../../../core/entities/content_source.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/usecases/usecase.dart';
import '../entities/program_category.dart';
import '../repositories/programs_repository.dart';

class GetPrograms implements UseCase<ProgramsResult, GetProgramsParams> {
  final ProgramsRepository repository;

  GetPrograms(this.repository);

  @override
  Future<Either<Failure, ProgramsResult>> call(GetProgramsParams params) => repository.getPrograms(
        source: params.source,
        category: params.category,
        page: params.page,
        refresh: params.refresh,
      );
}

class GetProgramsParams extends Equatable {
  final ContentSource source;
  final ProgramCategory category;
  final int page;
  final bool refresh;

  const GetProgramsParams({required this.source, required this.category, this.page = 0, this.refresh = false});

  @override
  List<Object?> get props => [source, category, page, refresh];
}
