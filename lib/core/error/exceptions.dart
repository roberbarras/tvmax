class ServerException implements Exception {
  final int? statusCode;
  ServerException({this.statusCode});

  @override
  String toString() => 'ServerException(${statusCode ?? 'sin código'})';
}

class CacheException implements Exception {}

class PremiumContentException implements Exception {
  final int? statusCode;
  PremiumContentException({this.statusCode});

  @override
  String toString() => 'PremiumContentException(${statusCode ?? 'sin código'})';
}

/// The stream is DRM-protected. TVMax never plays or circumvents DRM.
class DrmProtectedException implements Exception {}

// --- Downloads ---------------------------------------------------------------

/// The user cancelled the download.
class DownloadCancelledException implements Exception {}

/// The network failed after every retry. Trying again later resumes the download.
class DownloadNetworkException implements Exception {
  final String detail;
  DownloadNetworkException(this.detail);

  @override
  String toString() => 'DownloadNetworkException: $detail';
}

/// The server no longer accepts the stream URL (its token expired).
class StreamExpiredException implements Exception {
  final int statusCode;
  StreamExpiredException(this.statusCode);

  @override
  String toString() => 'StreamExpiredException($statusCode)';
}

/// The download folder can't be written to.
class FolderNotWritableException implements Exception {
  final String path;
  final Object? cause;
  FolderNotWritableException(this.path, [this.cause]);

  @override
  String toString() => 'FolderNotWritableException: $path (${cause ?? 'sin detalle'})';
}

/// A program the download needs (ffmpeg, yt-dlp) is not installed.
class MissingToolException implements Exception {
  final String tool;
  MissingToolException(this.tool);

  @override
  String toString() => 'MissingToolException: $tool';
}

/// ffmpeg or yt-dlp ran and failed; [detail] is the end of its output.
class MediaToolException implements Exception {
  final String detail;
  MediaToolException(this.detail);

  @override
  String toString() => 'MediaToolException: $detail';
}
