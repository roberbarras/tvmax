import 'dart:async';
import 'package:equatable/equatable.dart';

/// What to download and where to leave it.
class DownloadRequest extends Equatable {
  /// Episode id. Partial files are kept under it, so retrying resumes.
  final String id;
  final String url;

  /// Separate audio track to join with [url], when the stream has one.
  final String? audioUrl;

  /// Target file name, without extension.
  final String fileName;
  final String directory;
  final Map<String, String> headers;

  const DownloadRequest({
    required this.id,
    required this.url,
    this.audioUrl,
    required this.fileName,
    required this.directory,
    this.headers = const {},
  });

  @override
  List<Object?> get props => [id, url, audioUrl, fileName, directory, headers];
}

class DownloadProgress extends Equatable {
  /// 0.0 to 1.0, or null while the total is unknown.
  final double? fraction;

  /// Bytes received so far, including those of previous attempts.
  final int bytes;
  final double bytesPerSecond;

  /// Everything is downloaded; the final file is being written.
  final bool finishing;

  const DownloadProgress({this.fraction, this.bytes = 0, this.bytesPerSecond = 0, this.finishing = false});

  @override
  List<Object?> get props => [fraction, bytes, bytesPerSecond, finishing];
}

/// Lets the user stop a running download.
class CancelToken {
  final _completer = Completer<void>();

  bool get isCancelled => _completer.isCompleted;
  Future<void> get whenCancelled => _completer.future;

  void cancel() {
    if (!_completer.isCompleted) _completer.complete();
  }
}
