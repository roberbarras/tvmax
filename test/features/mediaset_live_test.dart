import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tvflix/core/entities/content_source.dart';
import 'package:tvflix/core/error/exceptions.dart';
import 'package:tvflix/core/utils/constants.dart';
import 'package:tvflix/features/live/data/live_service.dart';

const _master = '''#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=1000000
low.m3u8?token=ok
#EXT-X-STREAM-INF:BANDWIDTH=4000000
high.m3u8?token=ok
''';
const _media = '#EXTM3U\n#EXTINF:4,\nseg-1.ts\n';
const _encryptedMedia = '#EXTM3U\n#EXT-X-KEY:METHOD=SAMPLE-AES,URI="skd://key"\n#EXTINF:4,\nseg-1.ts\n';

void main() {
  final telecinco = LiveService.channels.firstWhere((c) => c.id == 'telecinco');

  /// Signs for the user-agent that asks, like cerbero does.
  MockClient mediaset({String media = _media, int cerberoStatus = 200, bool hasGuide = true}) {
    String? signedFor;
    return MockClient((request) async {
      final agent = request.headers['user-agent'];
      http.Response json(Object body) => http.Response(jsonEncode(body), 200);
      switch (request.url.host) {
        case 'mab.mediaset.es':
          expect(request.url.queryParameters['eid'], endsWith('/telecinco'));
          if (request.url.queryParameters['oid'] == 'jero') return json({'gbx': 'g'});
          return hasGuide ? json({'name': 'Informativos'}) : http.Response('', 500);
        case 'caronte.mediaset.es':
          expect(request.url.path, contains('/telecinco/'));
          return json({
            'bbx': 'b',
            'cerbero': 'https://cerbero.test',
            'dls': [
              {'lid': 1, 'cdn': 'fastly', 'quality': 'hd', 'stream': 'https://fastly.test/ctv.m3u8'},
              {'lid': 2, 'cdn': 'akamai', 'quality': 'sd', 'stream': 'https://akamai.test/sd.m3u8'},
              {'lid': 3, 'cdn': 'akamai', 'quality': 'hd', 'stream': 'https://akamai.test/ctv.m3u8'},
            ],
          });
        case 'cerbero.test':
          expect(request.headers['origin'], 'https://www.mediaset.es');
          if (cerberoStatus != 200) return http.Response('{"code":4038}', cerberoStatus);
          signedFor = agent;
          return json({
            'tokens': {
              '1': {'cdn': 'token=ok'},
              '2': {'cdn': 'token=ok'},
              '3': {'cdn': 'token=ok'},
            },
          });
        default:
          if (agent == null || agent != signedFor) return http.Response('', 403);
          return http.Response(request.url.path == '/ctv.m3u8' ? _master : media, 200);
      }
    });
  }

  // mpv can't play the fastly deliveries: see LiveService.
  test('plays the best variant of the best akamai delivery, with the programme on air', () async {
    final client = mediaset();
    final stream = await LiveService(client: client).getStream(telecinco);
    expect(stream.url, 'https://akamai.test/high.m3u8?token=ok');
    expect(stream.programTitle, 'Informativos');

    // The player opens it with these headers: they must be the ones it was signed for.
    final headers = AppConstants.headersFor(ContentSource.mediaset, 'session');
    expect(headers.keys, isNot(contains('cookie')));
    expect((await client.get(Uri.parse(stream.url), headers: headers)).statusCode, 200);
  });

  test('it plays even if the guide does not answer', () async {
    final stream = await LiveService(client: mediaset(hasGuide: false)).getStream(telecinco);
    expect(stream.url, contains('high.m3u8'));
    expect(stream.programTitle, isNull);
  });

  test('an encrypted stream is refused', () async {
    await expectLater(
      LiveService(client: mediaset(media: _encryptedMedia)).getStream(telecinco),
      throwsA(isA<DrmProtectedException>()),
    );
  });

  test('outside Spain it reports the 403', () async {
    await expectLater(
      LiveService(client: mediaset(cerberoStatus: 403)).getStream(telecinco),
      throwsA(isA<ServerException>().having((e) => e.statusCode, 'statusCode', 403)),
    );
  });
}
