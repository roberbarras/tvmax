/// A media segment of an HLS playlist.
class HlsSegment {
  final Uri uri;
  final Duration duration;

  /// First byte and length inside [uri], when the playlist uses EXT-X-BYTERANGE.
  final (int, int)? byteRange;

  const HlsSegment({required this.uri, required this.duration, this.byteRange});
}

/// Small helpers to inspect HLS playlists and DASH manifests before playing them.
class HlsUtils {
  static final _keyTag = RegExp(r'^#EXT-X-(SESSION-)?KEY:(.*)$', multiLine: true);
  static final _bandwidth = RegExp(r'[:,]BANDWIDTH=(\d+)');
  static final _mapUri = RegExp(r'URI="([^"]+)"');
  static final _mapRange = RegExp(r'BYTERANGE="(\d+)(?:@(\d+))?"');

  /// True if the playlist declares encryption (AES-128, SAMPLE-AES, FairPlay...).
  ///
  /// Any key other than METHOD=NONE counts: TVMax only plays clear streams.
  static bool isEncrypted(String playlist) {
    for (final match in _keyTag.allMatches(playlist)) {
      if (!match.group(2)!.contains('METHOD=NONE')) return true;
    }
    return false;
  }

  /// True if a DASH manifest carries a ContentProtection (Widevine, PlayReady...) element.
  static bool isDashProtected(String mpd) => mpd.contains('ContentProtection');

  /// URLs of the variants of a master playlist, highest bandwidth first.
  /// Empty for a media playlist (one that lists segments).
  static List<Uri> variants(String playlist, Uri base) {
    final variants = <(int, Uri)>[];
    final lines = playlist.split('\n').map((l) => l.trim()).toList();
    for (var i = 0; i < lines.length; i++) {
      if (!lines[i].startsWith('#EXT-X-STREAM-INF:')) continue;
      final bandwidth = int.tryParse(_bandwidth.firstMatch(lines[i])?.group(1) ?? '') ?? 0;
      for (var j = i + 1; j < lines.length; j++) {
        if (lines[j].isEmpty || lines[j].startsWith('#')) continue;
        variants.add((bandwidth, base.resolve(lines[j])));
        break;
      }
    }
    variants.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final v in variants) v.$2];
  }

  /// Segments of a media playlist, in order. An fMP4 initialization section
  /// (EXT-X-MAP) comes out as a zero-length segment before the ones it applies to.
  static List<HlsSegment> segments(String playlist, Uri base) {
    final segments = <HlsSegment>[];
    var duration = Duration.zero;
    int? rangeLength;
    int? rangeStart;
    // A BYTERANGE without offset continues where the previous one ended.
    var nextOffset = 0;

    for (final raw in playlist.split('\n')) {
      final line = raw.trim();
      if (line.startsWith('#EXTINF:')) {
        final seconds = double.tryParse(line.substring(8).split(',').first.trim()) ?? 0;
        duration = Duration(milliseconds: (seconds * 1000).round());
      } else if (line.startsWith('#EXT-X-BYTERANGE:')) {
        final parts = line.substring(17).split('@');
        rangeLength = int.tryParse(parts.first.trim());
        rangeStart = parts.length > 1 ? int.tryParse(parts[1].trim()) : null;
      } else if (line.startsWith('#EXT-X-MAP:')) {
        final uri = _mapUri.firstMatch(line)?.group(1);
        if (uri == null) continue;
        final range = _mapRange.firstMatch(line);
        segments.add(HlsSegment(
          uri: base.resolve(uri),
          duration: Duration.zero,
          byteRange: range == null ? null : (int.parse(range.group(2) ?? '0'), int.parse(range.group(1)!)),
        ));
      } else if (line.isNotEmpty && !line.startsWith('#')) {
        (int, int)? range;
        if (rangeLength != null) {
          final start = rangeStart ?? nextOffset;
          range = (start, rangeLength);
          nextOffset = start + rangeLength;
        }
        segments.add(HlsSegment(uri: base.resolve(line), duration: duration, byteRange: range));
        duration = Duration.zero;
        rangeLength = null;
        rangeStart = null;
      }
    }
    return segments;
  }
}
