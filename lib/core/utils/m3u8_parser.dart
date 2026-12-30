import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'logger_service.dart';

/// Reads the qualities offered by an HLS master playlist.
class M3u8QualityParser {
  /// Empty when the playlist has no variants, or can't be read.
  static Future<List<VideoQuality>> getQualities(
    String m3u8Url, {
    Map<String, String>? headers,
    http.Client? client,
  }) async {
    try {
      final uri = Uri.parse(m3u8Url);
      final request = client == null ? http.get(uri, headers: headers) : client.get(uri, headers: headers);
      final response = await request.timeout(const Duration(seconds: 20));
      if (response.statusCode == 200) return parse(response.body, m3u8Url);
      LoggerService().warning('[M3u8] La lista de calidades respondió ${response.statusCode}: $m3u8Url');
    } catch (e) {
      LoggerService().warning('[M3u8] No se pudo leer la lista de calidades: $e');
    }
    return [];
  }

  static final _attribute = RegExp(r'([A-Z0-9-]+)=("([^"]*)"|[^,]*)');

  static Map<String, String> _attributes(String line) => {
        for (final m in _attribute.allMatches(line.substring(line.indexOf(':') + 1)))
          m.group(1)!: m.group(3) ?? m.group(2)!,
      };

  /// The audio and subtitles that a master playlist keeps apart.
  static List<({String type, String url, String name, String language, bool isDefault})> renditions(
    String content,
    Uri base,
  ) =>
      [
        for (final line in content.split('\n').map((l) => l.trim()))
          if (line.startsWith('#EXT-X-MEDIA:'))
            if (_attributes(line) case final attributes when attributes['URI'] != null)
              (
                type: attributes['TYPE'] ?? '',
                url: base.resolve(attributes['URI']!).toString(),
                name: attributes['NAME'] ?? '',
                language: attributes['LANGUAGE'] ?? '',
                isDefault: attributes['DEFAULT'] == 'YES',
              ),
      ];

  /// Audio renditions by GROUP-ID. Atresplayer's master playlist keeps the
  /// audio apart (Spanish, English, audio description): without it a
  /// downloaded variant has no sound. Spanish first, then the default one.
  static Map<String, String> _audioGroups(List<String> lines, Uri base) {
    final groups = <String, List<Map<String, String>>>{};
    for (final line in lines) {
      if (!line.startsWith('#EXT-X-MEDIA:') || !line.contains('TYPE=AUDIO')) continue;
      final attributes = _attributes(line);
      final group = attributes['GROUP-ID'];
      if (group == null || attributes['URI'] == null) continue;
      groups.putIfAbsent(group, () => []).add(attributes);
    }
    return groups.map((group, renditions) {
      final chosen = renditions.firstWhere((r) => r['LANGUAGE'] == 'es',
          orElse: () => renditions.firstWhere((r) => r['DEFAULT'] == 'YES', orElse: () => renditions.first));
      return MapEntry(group, base.resolve(chosen['URI']!).toString());
    });
  }

  /// Variants with a resolution, best first.
  @visibleForTesting
  static List<VideoQuality> parse(String content, String baseUrl) {
    final base = Uri.parse(baseUrl);
    final lines = [for (final line in content.split('\n')) line.trim()];
    final audioGroups = _audioGroups(lines, base);
    final qualities = <VideoQuality>[];

    for (var i = 0; i < lines.length; i++) {
      if (!lines[i].startsWith('#EXT-X-STREAM-INF:')) continue;
      final attributes = _attributes(lines[i]);
      final resolution = (attributes['RESOLUTION'] ?? '').split('x').map(int.tryParse).toList();
      if (resolution.length != 2 || resolution.contains(null)) continue; // audio-only variant
      final url = lines.skip(i + 1).where((l) => l.isNotEmpty && !l.startsWith('#')).firstOrNull;
      if (url == null) break;
      final audioUrl = audioGroups[attributes['AUDIO']];
      qualities.add(VideoQuality(
        width: resolution[0]!,
        height: resolution[1]!,
        bitrate: int.tryParse(attributes['BANDWIDTH'] ?? '') ?? 0,
        url: base.resolve(url).toString(),
        audioUrl: audioUrl,
        // A group whose audio has no address of its own is the one in the video.
        isSelfContained: audioUrl == null && !attributes.containsKey('SUBTITLES'),
      ));
    }

    qualities.sort((a, b) {
      final byHeight = b.height.compareTo(a.height);
      return byHeight != 0 ? byHeight : b.bitrate.compareTo(a.bitrate);
    });
    return qualities;
  }

  /// The quality to play. With [height] (chosen in Ajustes), the closest one.
  /// Without it, the best one within the limits, or the smallest if none is.
  /// [qualities] go best first.
  static VideoQuality? choose(List<VideoQuality> qualities, {int? height, int? maxHeight, int? maxBitrate}) {
    if (qualities.isEmpty) return null;
    if (height != null) {
      return qualities.reduce((a, b) => (b.height - height).abs() < (a.height - height).abs() ? b : a);
    }
    return qualities
            .where((q) => q.height <= (maxHeight ?? q.height) && q.bitrate <= (maxBitrate ?? q.bitrate))
            .firstOrNull ??
        qualities.last;
  }
}

class VideoQuality {
  final int width;
  final int height;
  final int bitrate;
  final String url;

  /// Separate audio track to download with [url], when the variant has none.
  final String? audioUrl;

  /// Nothing goes apart, neither the audio nor the subtitles: [url] is enough
  /// to play it.
  final bool isSelfContained;

  VideoQuality({
    required this.width,
    required this.height,
    required this.bitrate,
    required this.url,
    this.audioUrl,
    this.isSelfContained = false,
  });

  /// Identifies the quality in saved downloads and file names; don't change it.
  String get label => '${width}x$height';

  /// Approximate size of [length] of video, in bytes.
  int sizeFor(Duration length) => bitrate ~/ 8 * length.inSeconds;

  String get name => switch (height) {
        >= 2160 => '4K',
        >= 1080 => 'Full HD',
        >= 720 => 'HD',
        _ => 'SD',
      };

  String get description => '$name · ${(bitrate / 1000000).toStringAsFixed(1)} Mbps';
}
