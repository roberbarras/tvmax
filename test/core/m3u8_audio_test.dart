import 'package:flutter_test/flutter_test.dart';
import 'package:tvflix/core/utils/m3u8_parser.dart';
import 'package:tvflix/features/player/data/download_paths.dart';

// Trimmed from a real Atresplayer master playlist: the variants carry only
// video, the audio comes from separate renditions.
const master = '''#EXTM3U
#EXT-X-VERSION:3
#EXT-X-STREAM-INF:BANDWIDTH=587400,CODECS="avc1.77.31,mp4a.40.2",RESOLUTION=640x360,AUDIO="aac",SUBTITLES="subt"
chunklist_b459400_vo_slen_t64.m3u8?pulse=x
#EXT-X-STREAM-INF:BANDWIDTH=2341900,CODECS="avc1.77.31,mp4a.40.2",RESOLUTION=1280x720,AUDIO="aac",SUBTITLES="subt"
chunklist_b2213900_vo_slen_t64.m3u8?pulse=x
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aac",LANGUAGE="en",NAME="English",DEFAULT=YES,URI="chunklist_b128000_ao_slen.m3u8?pulse=x"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aac",LANGUAGE="es",NAME="Spanish",DEFAULT=YES,URI="chunklist_b128000_ao_sles.m3u8?pulse=x"
#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subt",LANGUAGE="es",NAME="Spanish",DEFAULT=YES,URI="../es_subt.vtt"
''';

const base = 'https://vod.example.com/hls.smil/playlist.m3u8?pulse=x';

void main() {
  test('variants get the Spanish audio rendition of their group', () {
    final qualities = M3u8QualityParser.parse(master, base);
    expect(qualities.map((q) => q.label), ['1280x720', '640x360']);
    for (final q in qualities) {
      expect(q.audioUrl, 'https://vod.example.com/hls.smil/chunklist_b128000_ao_sles.m3u8?pulse=x');
    }
    expect(qualities.last.url, 'https://vod.example.com/hls.smil/chunklist_b459400_vo_slen_t64.m3u8?pulse=x');
  });

  test('muxed variants (no audio group) have no separate audio', () {
    const legacy = '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=534000,RESOLUTION=640x360\nlow.m3u8\n';
    expect(M3u8QualityParser.parse(legacy, base).single.audioUrl, isNull);
  });

  test('ffmpeg takes the video from the variant and the sound from the audio track', () {
    final args = ffmpegDownloadArgs('v.m3u8', '/out/x.mp4', audioUrl: 'a.m3u8', headers: {'referer': 'r'});
    expect(args, [
      '-headers', 'referer: r\r\n', '-i', 'v.m3u8',
      '-headers', 'referer: r\r\n', '-i', 'a.m3u8',
      '-map', '0:v:0', '-map', '1:a:0',
      '-c', 'copy', '-bsf:a', 'aac_adtstoasc', '-y', '/out/x.mp4',
    ]);
    expect(ffmpegDownloadArgs('v.m3u8', '/out/x.mp4'), ['-i', 'v.m3u8', '-c', 'copy', '-bsf:a', 'aac_adtstoasc', '-y', '/out/x.mp4']);
  });
}
