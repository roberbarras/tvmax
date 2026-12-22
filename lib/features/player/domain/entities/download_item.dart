import '../../../../core/entities/content_source.dart';

enum DownloadStatus {
  queued,
  downloading,
  completed,
  failed,

  /// The app was closed while it was downloading.
  interrupted,

  /// Finished, but the file is no longer on disk. Never stored: it is worked
  /// out on each check, so the entry comes back if the file reappears.
  missing,
}

class DownloadItem {
  /// Episode id (Atresplayer contentId / RTVE video id): one download per episode.
  final String id;

  /// Download name, also the file name: "Programa - Episodio [calidad]".
  final String title;
  String url;
  /// Separate audio track (Atresplayer keeps it apart from the video variants).
  String? audioUrl;
  final String episodeTitle;
  final String? programId;
  final String? programTitle;
  final ContentSource source;
  final String? imageUrl;
  final String quality;
  final DateTime createdAt;

  DownloadStatus status;
  double progress; // 0.0 to 1.0 (for now 0 or 1 until we parse output)
  String? filePath;
  DateTime? completedAt;
  int? sessionId;
  /// Size of the file on disk, filled in by DownloadsProvider.refresh().
  int? fileSize;

  DownloadItem({
    required this.id,
    required this.title,
    required this.url,
    this.audioUrl,
    String? episodeTitle,
    this.programId,
    this.programTitle,
    this.source = ContentSource.atresplayer,
    this.imageUrl,
    this.quality = 'Auto',
    DateTime? createdAt,
    this.status = DownloadStatus.queued,
    this.progress = 0.0,
    this.filePath,
    this.completedAt,
    this.sessionId,
  })  : episodeTitle = episodeTitle ?? title,
        createdAt = createdAt ?? DateTime.now();

  bool get isActive => status == DownloadStatus.queued || status == DownloadStatus.downloading;
  bool get canRetry => status == DownloadStatus.failed || status == DownloadStatus.interrupted;
}
