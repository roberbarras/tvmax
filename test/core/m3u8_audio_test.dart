import 'package:flutter_test/flutter_test.dart';
import 'package:tvflix/core/utils/m3u8_parser.dart';
import 'package:tvflix/features/player/data/download/media_tools.dart';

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

  test('only a variant with the audio and the subtitles inside is enough to play', () {
    bool selfContained(String attributes) => M3u8QualityParser.parse(
            '#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="inside",NAME="spa",DEFAULT=YES\n'
            '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="apart",NAME="spa",URI="audio.m3u8"\n#EXT-X-STREAM-INF:BANDWIDTH=534000,RESOLUTION=640x360$attributes\nlow.m3u8\n', base)
        .single
        .isSelfContained;
    expect(selfContained(',CODECS="avc1.4D401E,mp4a.40.2",CLOSED-CAPTIONS=NONE'), isTrue);
    expect(selfContained(',AUDIO="inside"'), isTrue);
    expect(selfContained(',AUDIO="apart"'), isFalse);
    expect(selfContained(',SUBTITLES="s1"'), isFalse);
  });

  test('ffmpeg takes the video from one file and the sound from the other', () {
    expect(ffmpegMuxArgs('/w/video.part', '/out/x.mp4', audio: '/w/audio.part'), [
      '-i', '/w/video.part', '-i', '/w/audio.part',
      '-map', '0:v:0', '-map', '1:a:0', '-c', 'copy', '-y', '/out/x.mp4',
    ]);
    // Muxed streams: the sound is in the video file, if there is any.
    expect(ffmpegMuxArgs('/w/video.part', '/out/x.mp4'),
        ['-i', '/w/video.part', '-map', '0:v:0', '-map', '0:a:0?', '-c', 'copy', '-y', '/out/x.mp4']);
  });

  test('the quality of Ajustes is respected, and "Automática" stays within the limits', () {
    VideoQuality quality(int height, double mbps) =>
        VideoQuality(width: height * 16 ~/ 9, height: height, bitrate: (mbps * 1e6).round(), url: '$height');
    final all = [quality(1080, 6.7), quality(720, 2.3), quality(480, 1.2), quality(360, 0.6)];
    int? pick({int? height, int? maxHeight, int? maxBitrate}) =>
        M3u8QualityParser.choose(all, height: height, maxHeight: maxHeight, maxBitrate: maxBitrate)?.height;

    expect(pick(), 1080);
    expect(pick(height: 480), 480);
    expect(pick(height: 1080, maxBitrate: 2500000), 1080, reason: 'the user decides');
    expect(pick(maxBitrate: 2500000), 720);
    expect(pick(maxHeight: 720), 720);
    expect(pick(maxBitrate: 100), 360);
    expect(M3u8QualityParser.choose([all.first], height: 480)?.height, 1080);
    expect(M3u8QualityParser.choose(const []), isNull);
  });
}
