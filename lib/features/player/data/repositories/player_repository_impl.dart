import 'dart:io';
import 'package:dartz/dartz.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/utils/logger_service.dart';
import '../../domain/entities/download_task.dart';
import '../../domain/repositories/player_repository.dart';
import '../download/video_downloader.dart';

class PlayerRepositoryImpl implements PlayerRepository {
  final VideoDownloader downloader;

  PlayerRepositoryImpl({required this.downloader});

  @override
  Future<Either<DownloadFailure, String>> downloadVideo(
    DownloadRequest request, {
    required CancelToken cancel,
    void Function(DownloadProgress progress)? onProgress,
  }) async {
    try {
      return Right(await downloader.download(request, cancel: cancel, onProgress: onProgress));
    } catch (e, stack) {
      // Stopping one track makes the other fail too: cancelling always wins.
      final failure = cancel.isCancelled
          ? const DownloadFailure(DownloadFailureKind.cancelled, 'Descarga cancelada')
          : failureFor(e);
      if (failure.kind == DownloadFailureKind.other) {
        LoggerService().error('[Download] Error inesperado en ${request.id}', e, stack);
      }
      return Left(failure);
    }
  }

  /// What to tell the user about [error].
  static DownloadFailure failureFor(Object error) {
    DownloadFailure failure(DownloadFailureKind kind, String message) => DownloadFailure(kind, message, '$error');

    return switch (error) {
      DownloadCancelledException() => failure(DownloadFailureKind.cancelled, 'Descarga cancelada'),
      DrmProtectedException() => failure(DownloadFailureKind.protected, 'Contenido protegido, no se puede descargar'),
      StreamExpiredException() => failure(DownloadFailureKind.expired, 'El enlace del vídeo ha caducado'),
      DownloadNetworkException() => failure(DownloadFailureKind.network, 'Se perdió la conexión con el servidor'),
      FolderNotWritableException() => failure(
          DownloadFailureKind.folder, 'No se puede guardar en la carpeta de descargas. Elige otra en Ajustes'),
      MissingToolException(:final tool) => failure(
          DownloadFailureKind.missingTool, 'Falta el programa $tool. Instálalo o usa la versión completa de TVMax'),
      // 28: no space left (Linux, Android, macOS). 112: disk full (Windows).
      FileSystemException(osError: OSError(errorCode: 28 || 112)) =>
        failure(DownloadFailureKind.noSpace, 'No queda espacio en el dispositivo'),
      FileSystemException() => failure(DownloadFailureKind.folder, 'No se pudo escribir el fichero'),
      MediaToolException(:final detail) when detail.contains('No space left') =>
        failure(DownloadFailureKind.noSpace, 'No queda espacio en el dispositivo'),
      MediaToolException() => failure(DownloadFailureKind.other, 'No se pudo preparar el vídeo descargado'),
      _ => failure(DownloadFailureKind.other, 'No se pudo completar la descarga'),
    };
  }

  @override
  Future<void> discardPartial(String id) => downloader.discard(id);

  @override
  Future<void> discardPartialsExcept(Set<String> ids) => downloader.discardAllExcept(ids);
}
