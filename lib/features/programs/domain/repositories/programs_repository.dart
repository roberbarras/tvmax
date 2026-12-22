import 'package:dartz/dartz.dart';
import 'package:equatable/equatable.dart';
import '../../../../core/entities/content_source.dart';
import '../../../../core/error/failures.dart';
import '../entities/program.dart';
import '../entities/program_category.dart';

/// A page of a section of the catalog of one provider.
class ProgramsResult extends Equatable {
  final List<Program> programs;

  /// There is nothing after this page.
  final bool isLast;

  const ProgramsResult(this.programs, {required this.isLast});

  @override
  List<Object?> get props => [programs, isLast];
}

abstract class ProgramsRepository {
  Future<Either<Failure, ProgramsResult>> getPrograms({
    required ContentSource source,
    required ProgramCategory category,
    int page = 0,
    bool refresh = false,
  });
}
