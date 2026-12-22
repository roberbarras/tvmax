import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class M3u8QualityParser {
  static Future<List<VideoQuality>> getQualities(String m3u8Url, {Map<String, String>? headers}) async {
    try {
      final response = await http.get(Uri.parse(m3u8Url), headers: headers);
      if (response.statusCode == 200) {
        return _parseM3u8(response.body, m3u8Url);
      }
    } catch (e) {
      print('Error parsing M3U8: $e');
    }
    return [];
  }

  @visibleForTesting
  static List<VideoQuality> parse(String content, String baseUrl) => _parseM3u8(content, baseUrl);

  static String _resolve(String url, String baseUrl) {
    if (url.startsWith('http')) return url;
    // Handle relative URLs
    return baseUrl.substring(0, baseUrl.lastIndexOf('/') + 1) + url;
  }

  /// Audio renditions by GROUP-ID. Atresplayer's master playlist keeps the
  /// audio apart (Spanish, English, audio description): without it a
  /// downloaded variant has no sound. Spanish first, then the default one.
  static Map<String, String> _audioGroups(List<String> lines, String baseUrl) {
    final groups = <String, List<Map<String, String>>>{};
    for (final line in lines) {
      final l = line.trim();
      if (!l.startsWith('#EXT-X-MEDIA:') || !l.contains('TYPE=AUDIO')) continue;
      final attrs = {
        for (final m in RegExp(r'([A-Z-]+)=("([^"]*)"|[^,]*)').allMatches(l.substring(13)))
          m.group(1)!: m.group(3) ?? m.group(2)!,
      };
      final group = attrs['GROUP-ID'];
      final uri = attrs['URI'];
      if (group == null || uri == null) continue;
      groups.putIfAbsent(group, () => []).add(attrs);
    }
    return groups.map((group, renditions) {
      final chosen = renditions.firstWhere((r) => r['LANGUAGE'] == 'es',
          orElse: () => renditions.firstWhere((r) => r['DEFAULT'] == 'YES', orElse: () => renditions.first));
      return MapEntry(group, _resolve(chosen['URI']!, baseUrl));
    });
  }

  static List<VideoQuality> _parseM3u8(String content, String baseUrl) {
    final qualities = <VideoQuality>[];
    final lines = content.split('\n');
    final audioGroups = _audioGroups(lines, baseUrl);
    
    int? bandwidth;
    int? width;
    int? height;

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.startsWith('#EXT-X-STREAM-INF:')) {
        // Parse attributes
        final attributes = line.substring(18);
        final bandwidthMatch = RegExp(r'BANDWIDTH=(\d+)').firstMatch(attributes);
        final resolutionMatch = RegExp(r'RESOLUTION=(\d+)x(\d+)').firstMatch(attributes);
        final audioGroup = RegExp(r'AUDIO="([^"]+)"').firstMatch(attributes)?.group(1);
        
        if (bandwidthMatch != null) bandwidth = int.parse(bandwidthMatch.group(1)!);
        if (resolutionMatch != null) {
          width = int.parse(resolutionMatch.group(1)!);
          height = int.parse(resolutionMatch.group(2)!);
        }
        
        // Next line should be the URL
        if (i + 1 < lines.length) {
          final url = _resolve(lines[i+1].trim(), baseUrl);
          
          if (width != null && height != null) {
             qualities.add(VideoQuality(
               width: width, 
               height: height, 
               bitrate: bandwidth ?? 0, 
               url: url,
               audioUrl: audioGroups[audioGroup],
             ));
          }
        }
      }
    }
    
    // Sort by height descending
    qualities.sort((a, b) => b.height.compareTo(a.height));
    return qualities;
  }
}

class VideoQuality {
  final int width;
  final int height;
  final int bitrate;
  final String url;
  /// Separate audio track to download with [url], when the variant has none.
  final String? audioUrl;

  VideoQuality({required this.width, required this.height, required this.bitrate, required this.url, this.audioUrl});
  
  String get label => '${width}x${height}';
  String get description => '${(bitrate / 1000000).toStringAsFixed(1)} Mbps';
}
