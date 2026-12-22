import 'package:dartz/dartz.dart';
import '../../../../core/error/failures.dart';
import '../entities/download_task.dart';
import '../repositories/player_repository.dart';

class DownloadVideo {
  final PlayerRepository repository;

  DownloadVideo(this.repository);

  Future<Either<DownloadFailure, String>> call(
    DownloadRequest request, {
    required CancelToken cancel,
    void Function(DownloadProgress progress)? onProgress,
  }) =>
      repository.downloadVideo(request, cancel: cancel, onProgress: onProgress);

  Future<void> discardPartial(String id) => repository.discardPartial(id);

  Future<void> discardPartialsExcept(Set<String> ids) => repository.discardPartialsExcept(ids);
}
