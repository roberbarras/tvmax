import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tvflix/core/utils/m3u8_parser.dart';
import 'package:tvflix/core/utils/single_file_stream.dart';

// Cut from a film of Canal ARTE at RTVE, 2026-12-30.
const _master = '''
#EXTM3U
#EXT-X-VERSION:7
#EXT-X-STREAM-INF:BANDWIDTH=5122480,CODECS="avc1.4D001F,mp4a.40.2",RESOLUTION=1280x720,AUDIO="audio_0",SUBTITLES="subtitle_0"
https://arte.test/medias/film_v720.m3u8
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio_0",LANGUAGE="it",NAME="italiano (originale)",AUTOSELECT=YES,DEFAULT=YES,URI="https://arte.test/medias/film_aud.m3u8"
#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subtitle_0",LANGUAGE="es",NAME="español",AUTOSELECT=YES,FORCED=NO,DEFAULT=YES,URI="https://arte.test/medias/film_st.m3u8"
''';

String _pieces(String file) => '''
#EXTM3U
#EXT-X-MAP:URI="$file",BYTERANGE="34034@0"
#EXTINF:6.000,
#EXT-X-BYTERANGE:803678@34034
$file
#EXTINF:6.000,
#EXT-X-BYTERANGE:28686@837712
$file
#EXT-X-ENDLIST
''';

void main() {
  Future<SingleFileStream?> find({String master = _master, Map<String, String> changes = const {}}) {
    final pages = {
      '/film.m3u8': master,
      '/medias/film_v720.m3u8': _pieces('film_v720.mp4'),
      '/medias/film_aud.m3u8': _pieces('film_aud.mp4'),
      '/medias/film_st.m3u8': '#EXTM3U\n#EXTINF:5530,\nfilm_st.vtt\n#EXT-X-ENDLIST\n',
      ...changes,
    };
    const url = 'https://arte.test/film.m3u8';
    return SingleFileStream.find(
      url,
      M3u8QualityParser.parse(master, url).single,
      client: MockClient((request) async {
        final page = pages[request.url.path];
        return page == null || page.isEmpty ? http.Response('', 404) : http.Response.bytes(utf8.encode(page), 200);
      }),
    );
  }

  test('finds the file of each track, with the subtitles shown from the start', () async {
    final files = (await find())!;
    expect(files.video, 'https://arte.test/medias/film_v720.mp4');
    expect(files.audio, 'https://arte.test/medias/film_aud.mp4');
    expect(files.subtitles.single.url, 'https://arte.test/medias/film_st.vtt');
    expect((files.defaultSubtitles?.language, files.defaultSubtitles?.name), ('es', 'español'));
  });

  test('in Spanish they are there, but not shown', () async {
    final files = (await find(master: _master.replaceFirst('LANGUAGE="it"', 'LANGUAGE="es"')))!;
    expect(files.subtitles, hasLength(1));
    expect(files.defaultSubtitles, isNull);
  });

  test('ordinary streams are opened as always', () async {
    const ordinary = '#EXTM3U\n#EXTINF:6,\na.m4s\n#EXTINF:6,\nb.m4s\n';
    expect(await find(changes: {'/medias/film_v720.m3u8': ordinary}), isNull);
    expect(await find(changes: {'/medias/film_aud.m3u8': ordinary}), isNull);
    expect(await find(changes: {'/medias/film_v720.m3u8': _pieces('a.mp4') + _pieces('b.mp4')}), isNull);
  });

  test('neither does a playlist that fails get in the way', () async {
    expect(await find(changes: {'/medias/film_aud.m3u8': ''}), isNull);
  });
}
