import 'package:dartz/dartz.dart';
import '../../../../core/error/failures.dart';
import '../entities/download_task.dart';

abstract class PlayerRepository {
  /// Downloads a video and returns the path of the finished file. If it stops
  /// halfway, asking again for the same id continues where it was.
  Future<Either<DownloadFailure, String>> downloadVideo(
    DownloadRequest request, {
    required CancelToken cancel,
    void Function(DownloadProgress progress)? onProgress,
  });

  /// Deletes the partial files of a download that won't be resumed.
  Future<void> discardPartial(String id);

  /// Deletes the partial files of every download except [ids].
  Future<void> discardPartialsExcept(Set<String> ids);
}
