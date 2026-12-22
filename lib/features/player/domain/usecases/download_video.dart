import 'package:dartz/dartz.dart';
import 'package:equatable/equatable.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/usecases/usecase.dart';
import '../repositories/player_repository.dart';

class DownloadVideo implements UseCase<String, DownloadVideoParams> {
  final PlayerRepository repository;

  DownloadVideo(this.repository);

  @override
  Future<Either<Failure, String>> call(DownloadVideoParams params) async {
    return await repository.downloadVideo(
      params.url, 
      params.fileName,
      customPath: params.customPath,
      onStart: params.onStart,
    );
  }
}

class DownloadVideoParams extends Equatable {
  final String url;
  final String fileName;
  final String? customPath;
  final Function(int)? onStart;

  const DownloadVideoParams({
    required this.url, 
    required this.fileName,
    this.customPath,
    this.onStart,
  });

  @override
  List<Object> get props => [url, fileName, if (customPath != null) customPath!];
}
