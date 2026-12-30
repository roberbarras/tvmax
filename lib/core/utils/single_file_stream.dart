import 'dart:convert';
import 'package:http/http.dart' as http;
import 'hls_utils.dart';
import 'logger_service.dart';
import 'm3u8_parser.dart';

/// Subtitles in a file of their own.
typedef SubtitleFile = ({String url, String name, String language});

/// An HLS stream whose playlists are only ranges of one MP4 file per track, as
/// the ones of Canal ARTE that RTVE offers.
///
/// Opening those files does the same and avoids two bugs of FFmpeg, which mpv
/// uses: with the playlists it can't move along the video, and when the header
/// is over 32 KB (videos of about an hour and a half) it doesn't even open it.
/// It doesn't read the subtitles of any HLS stream either.
class SingleFileStream {
  final String video;
  final String? audio;
  final List<SubtitleFile> subtitles;

  /// The subtitles the stream asks to be shown from the start, since it is not
  /// in Spanish. Null when it is.
  final SubtitleFile? defaultSubtitles;

  const SingleFileStream({required this.video, this.audio, this.subtitles = const [], this.defaultSubtitles});

  static const _timeout = Duration(seconds: 6);

  /// The files of [quality], one of the variants of [master]. Null when it is
  /// an ordinary stream, or its playlists can't be read.
  static Future<SingleFileStream?> find(
    String master,
    VideoQuality quality, {
    Map<String, String>? headers,
    http.Client? client,
  }) async {
    Future<String> read(String url) async {
      final uri = Uri.parse(url);
      final response =
          await (client == null ? http.get(uri, headers: headers) : client.get(uri, headers: headers)).timeout(_timeout);
      if (response.statusCode != 200) throw http.ClientException('${response.statusCode}', uri);
      return utf8.decode(response.bodyBytes, allowMalformed: true); // The names have accents.
    }

    Future<String?> file(String? playlist) async =>
        playlist == null ? null : singleFile(await read(playlist), Uri.parse(playlist));

    try {
      final (list, video, audio) = await (read(master), file(quality.url), file(quality.audioUrl)).wait;
      if (video == null || (audio == null && quality.audioUrl != null)) return null;
      final renditions = M3u8QualityParser.renditions(list, Uri.parse(master));
      final subtitles = <SubtitleFile>[];
      SubtitleFile? shown;
      final inSpanish = renditions.any((r) => r.type == 'AUDIO' && r.language == 'es');
      for (final rendition in renditions.where((r) => r.type == 'SUBTITLES')) {
        final segments = HlsUtils.segments(await read(rendition.url), Uri.parse(rendition.url));
        if (segments.length != 1) continue;
        final found = (url: '${segments.single.uri}', name: rendition.name, language: rendition.language);
        subtitles.add(found);
        if (rendition.isDefault && !inSpanish) shown ??= found;
      }
      return SingleFileStream(video: video, audio: audio, subtitles: subtitles, defaultSubtitles: shown);
    } catch (e) {
      LoggerService().warning('[Player] No se pudo ver si el vídeo es un solo archivo: $e');
      return null;
    }
  }

  /// The file a media playlist takes all its pieces from. Null when there are
  /// several, or they are not pieces.
  static String? singleFile(String playlist, Uri base) {
    final segments = HlsUtils.segments(playlist, base);
    if (segments.isEmpty || segments.any((s) => s.byteRange == null)) return null;
    final files = {for (final s in segments) s.uri};
    return files.length == 1 ? '${files.single}' : null;
  }
}
