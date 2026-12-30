import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tvflix/core/entities/content_source.dart';
import 'package:tvflix/core/error/exceptions.dart';
import 'package:tvflix/core/utils/next_data.dart';
import 'package:tvflix/features/episodes/data/datasources/mediaset_episodes_remote_data_source.dart';
import 'package:tvflix/features/episodes/data/models/episode_model.dart';
import 'package:tvflix/features/programs/data/datasources/mediaset_programs_remote_data_source.dart';
import 'package:tvflix/features/programs/data/models/program_model.dart';
import 'package:tvflix/features/programs/domain/entities/program_category.dart';

// Fixtures: rows cut from pages of Mediaset Infinity captured on 2026-12-29.
String fixture(String name) => File('test/fixtures/mediaset/$name').readAsStringSync();

const _site = 'https://www.mediasetinfinity.es';
const _images = 'https://img-prod-api2.mediasetplay.mediaset.it/api/images';

/// A page of the site with these rows of data.
String page(List<String> rows) =>
    '<html><script>self.__next_f.push(${jsonEncode([1, rows.join()])})</script></html>';

String row(Object data) => '1a:${jsonEncode(data)}\n';

http.Response utf8Response(String body, [int status = 200]) => http.Response.bytes(utf8.encode(body), status);

void main() {
  group('Data of a page', () {
    List<Object?> names(String html) {
      final found = <Object?>[];
      NextData.visitObjects(html, (o) => found.add(o['name']));
      return found;
    }

    test('joins the pieces, wherever they were cut', () {
      final data = row({'name': 'uno', 'in': [{'name': 'dos'}]}) + row([{'name': 'tres «ñ»'}]);
      final html = [
        for (final piece in [data.substring(0, 9), data.substring(9, 30), data.substring(30)])
          '<script>self.__next_f.push(${jsonEncode([1, piece])})</script>',
      ].join();
      expect(names(html), ['uno', 'dos', 'tres «ñ»']);
    });

    test('a long text ends where its length says, without a new line', () {
      const text = 'Año nuevo\n2b:{"name":"no es un dato"}\n';
      final length = utf8.encode(text).length.toRadixString(16);
      expect(names(page([row({'name': 'uno'}), '2a:T$length,$text', row({'name': 'dos'})])), ['uno', 'dos']);
    });

    test('whatever is not data is skipped', () {
      expect(names('<p>hola</p>'), isEmpty);
      expect(names('<script>self.__next_f.push([0])</script><script>self.__next_f.push(roto)</script>'), isEmpty);
      expect(names(page(['sin separador\n', '1b:I["modulo"]\n', '1c:{roto\n', '1d:Txyz,\n', row({'name': 'uno'})])), ['uno']);
    });
  });

  group('Mediaset programs', () {
    final programs = MediasetProgramsRemoteDataSource.parseCollection(fixture('collection.html'));
    ProgramModel named(String id) => programs.firstWhere((p) => p.id == id);

    test('lists the programs of a collection, in its order', () {
      expect(programs.map((p) => p.id).take(3),
          ['programas-tv/supervivientes', 'programas-tv/la-mirada-critica', 'programas-tv/callejeros']);
    });

    test('with their title, description and pictures', () {
      final program = named('programas-tv/supervivientes');
      expect(program.title, 'Supervivientes');
      expect(program.description, startsWith('Jorge Javier Vázquez'));
      expect(program.imageUrlHorizontal, '$_images/mse/v5/esp/MS000000111672/image_header_poster/640/336');
      expect(program.imageUrlVertical, '$_images/mse/v5/esp/MS000000111672/image_vertical/400/600');
      expect(program.source, ContentSource.mediaset);
    });

    test('each one in its section', () {
      expect({for (final p in programs) p.id.split('/').last: ProgramCategory.of(p)}, {
        'supervivientes': ProgramCategory.programs,
        'la-mirada-critica': ProgramCategory.news,
        'callejeros': ProgramCategory.documentaries,
        'la-que-se-avecina': ProgramCategory.series,
        'hospital-central': ProgramCategory.series,
        'informativos-telecinco': ProgramCategory.news,
      });
    });

    test('the ones that need a subscription as a whole are left out', () {
      expect(fixture('collection.html'), contains('AContraPlus'));
      expect(programs, hasLength(6));
    });

    test('the section of the site says more than the genre', () {
      ProgramCategory of(String section, String? genre) => ProgramCategory.fromMediaset(section: section, genre: genre);
      expect(of('series-online', 'Actualidad'), ProgramCategory.series);
      expect(of('mtmad', 'Actualidad'), ProgramCategory.programs);
      expect(of('informativos', null), ProgramCategory.news);
      expect(of('programas-tv', 'reportajes'), ProgramCategory.documentaries);
      expect(of('programas-tv', 'Dating Show'), ProgramCategory.programs);
      expect(of('programas-tv', null), ProgramCategory.programs);
    });

    test('survives the database round trip with its source', () {
      for (final p in programs) {
        expect(ProgramModel.fromDb(p.toJson()), p);
      }
    });

    /// Serves a sitemap with two collections and one that is of no use.
    MediasetProgramsRemoteDataSource catalog(Map<String, int> requests, {bool Function(String path)? fails}) =>
        MediasetProgramsRemoteDataSource(client: MockClient((request) async {
          final path = request.url.path;
          requests.update(path, (n) => n + 1, ifAbsent: () => 1);
          if (fails?.call(path) ?? false) return http.Response('', 503);
          return switch (path) {
            '/sitemapListingPages_0.xml' => utf8Response('<urlset>'
                '<url><loc>$_site/explorar/cine-en-alquiler_e1</loc></url>'
                '<url><loc>$_site/explorar/todas-las-series_e2</loc></url>'
                '<url><loc>$_site/explorar/todos-los-programas_e3</loc></url>'
                '<url><loc>$_site/explorar/todos-los-programas_e3</loc></url></urlset>'),
            '/explorar/todos-los-programas_e3' || '/explorar/todas-las-series_e2' => utf8Response(fixture('collection.html')),
            _ => http.Response('', 404),
          };
        }));

    test('the whole catalog is read once, also when every section asks at the same time', () async {
      final requests = <String, int>{};
      final source = catalog(requests);
      final sections = await Future.wait(ProgramCategory.values.map((c) => source.getPrograms(category: c)));
      expect(sections.map((s) => s.programs.length), [1, 2, 2, 1]);
      expect(sections.every((s) => s.isLast), isTrue);
      expect(requests, {
        '/sitemapListingPages_0.xml': 1,
        '/explorar/todos-los-programas_e3': 1,
        '/explorar/todas-las-series_e2': 1,
      });
      expect((await source.getPrograms(category: ProgramCategory.news, page: 1)).programs, isEmpty);

      await source.getPrograms(category: ProgramCategory.news, refresh: true);
      expect(requests['/sitemapListingPages_0.xml'], 2);
    });

    test('a collection that fails does not take the others with it', () async {
      final source = catalog({}, fails: (path) => path.contains('todas-las-series'));
      expect((await source.getPrograms(category: ProgramCategory.news)).programs, hasLength(2));
    });

    test('a failure reaches the repository and is not remembered', () async {
      var down = true;
      final source = catalog({}, fails: (_) => down);
      await expectLater(source.getPrograms(category: ProgramCategory.news), throwsA(isA<ServerException>()));
      down = false;
      expect((await source.getPrograms(category: ProgramCategory.news)).programs, hasLength(2));
    });

    test('with nothing readable in the collections, the saved catalog has to stand in', () async {
      final source = catalog({}, fails: (path) => path.startsWith('/explorar'));
      await expectLater(source.getPrograms(category: ProgramCategory.news), throwsA(isA<ServerException>()));
    });
  });

  group('Mediaset videos', () {
    const program = 'programas-tv/first-dates';
    final (:episodes, :otherSeasons) = MediasetEpisodesRemoteDataSource.parseProgramPage(fixture('program.html'), program);

    test('only the episodes, and of this program', () {
      expect(fixture('program.html'), contains('Clip'));
      expect(episodes.map((e) => (e.isWatchedOutside, e.needsSubscription, e.drmProtected)), [
        (true, true, true), // Next week's, for subscribers.
        (true, false, true), // One for anyone.
      ]);
    });

    test('the kind of video decides, not how long it is', () {
      final kinds = {'Full Episode': 80, 'Extra': 300, 'Clip': 2400, 'Promo': 20, 'Trailer': 1200, null: 60};
      final listed = MediasetEpisodesRemoteDataSource.parseProgramPage(
        page([
          for (final MapEntry(key: kind, value: seconds) in kinds.entries)
            row({'__typename': 'VideoItem', 'guid': 'MD$kind', 'url': '$_site/s/x/t1/v/player/', 'cardTitle': 'Uno',
              'editorialType': ?kind, 'duration': seconds}),
        ]),
        's/x',
      ).episodes;
      expect(listed.map((e) => e.id), ['MDFull Episode', 'MDExtra', 'MDnull']);
    });

    test('each video comes with everything the list shows', () {
      final e = episodes.last;
      expect(e.id, startsWith('M'));
      expect(e.title, isNotEmpty);
      expect(e.description, isNotEmpty);
      expect(e.duration, endsWith('min'));
      expect(DateTime.fromMillisecondsSinceEpoch(e.publishDate!).year, 2026);
      expect(e.imageUrl, '$_images/mp/v5/esp/${e.id}/image_keyframe_poster/640/360');
      expect(e.webUrl, allOf(startsWith('$_site/$program/'), endsWith('/player/')));
      expect(e.source, ContentSource.mediaset);
    });

    test('numbers and dates of the description are only text', () {
      final e = MediasetEpisodesRemoteDataSource.parseProgramPage(
        page([row({'__typename': 'VideoItem', 'guid': 'MD1', 'url': '$_site/s/x/t1/v/player/', 'cardTitle': 'Cap. 3',
          'editorialType': 'Full Episode', 'duration': 45, 'description': 'Tras 20 minutos, el 23/02/1981 cambia todo.'})]),
        's/x',
      ).episodes.single;
      expect((e.title, e.duration, e.publishDate), ('Cap. 3', '45 s', null));
      expect(e.description, 'Tras 20 minutos, el 23/02/1981 cambia todo.');
    });

    test('survives the database round trip', () {
      for (final e in episodes) {
        expect(EpisodeModel.fromDb(e.toJson()), e);
      }
    });

    test('knows the other seasons', () {
      expect(otherSeasons, ['$_site/$program/temporada-7']);
    });

    /// The page of a season, with these videos. The ones called "C…" are clips.
    String season(String name, List<String> guids) => page([
          row({'__typename': 'SeriesItem', 'seasons': [
            for (final s in ['t4', 't3', 't2', 't1']) {'cardLink': {'value': '$_site/s/x/$s'}},
          ]}),
          for (final g in guids)
            row({'__typename': 'VideoItem', 'guid': g, 'url': '$_site/s/x/$name/v-$g/player/', 'cardTitle': g,
              'editorialType': g.startsWith('C') ? 'Clip' : 'Full Episode'}),
        ]);

    test('reads a season per page, skipping the ones with nothing new', () async {
      final asked = <String>[];
      final source = MediasetEpisodesRemoteDataSource(client: MockClient((request) async {
        asked.add(request.url.path);
        return utf8Response(switch (request.url.path) {
          '/s/x/' => season('t4', ['M4']),
          '/s/x/t3' => season('t3', ['C3']),
          '/s/x/t2' => season('t4', ['M4']), // Repeats the videos of another one.
          _ => season('t1', ['M1', 'M4']),
        });
      }));
      expect((await source.getEpisodes('s/x')).map((e) => e.id), ['M4']);
      expect((await source.getEpisodes('s/x', page: 1)).map((e) => e.id), ['M1']);
      expect(await source.getEpisodes('s/x', page: 2), isEmpty);
      expect(asked, ['/s/x/', '/s/x/t3', '/s/x/t2', '/s/x/t1']);
    });

    test('a program that opens in a season with only clips starts with the next one', () async {
      final asked = <String>[];
      final source = MediasetEpisodesRemoteDataSource(client: MockClient((request) async {
        asked.add(request.url.path);
        return utf8Response(switch (request.url.path) {
          '/s/x/' => season('t4', ['C4']),
          '/s/x/t3' => season('t3', ['C3', 'M3']),
          '/s/x/t2' => season('t2', ['M2']),
          _ => season('t1', ['C1']),
        });
      }));
      expect((await source.getEpisodes('s/x')).map((e) => e.id), ['M3']);
      expect(asked, ['/s/x/', '/s/x/t3']);
      expect((await source.getEpisodes('s/x', page: 1)).map((e) => e.id), ['M2']);
      expect(await source.getEpisodes('s/x', page: 2), isEmpty);
    });

    test('a program with nothing but clips is empty', () async {
      final source = MediasetEpisodesRemoteDataSource(client: MockClient((_) async => utf8Response(season('t4', ['C4']))));
      expect(await source.getEpisodes('s/x'), isEmpty);
    });
  });

  group('Mediaset streams', () {
    const clear = '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=100,RESOLUTION=640x360\nv1.m3u8\n';
    const encrypted = '#EXT-X-KEY:METHOD=SAMPLE-AES,URI="skd://x"\n';

    String smil({String attributes = '', String src = 'https://cdn.test/a/web.m3u8?t=1&amp;u=2'}) =>
        '<smil><body><seq><video src="$src" title="x"$attributes/></seq></body></smil>';

    /// The services of the site. [check] answers for a pass, by its number.
    (MediasetEpisodesRemoteDataSource, List<String>) services({
      http.Response Function(String pass)? check,
      String? manifest,
      String master = clear,
      String media = '#EXTM3U\n#EXTINF:4,\na.ts\n',
    }) {
      final asked = <String>[];
      var passes = 0;
      final source = MediasetEpisodesRemoteDataSource(client: MockClient((request) async {
        final path = request.url.path;
        asked.add(path.split('/').last);
        if (path.endsWith('/anonymous/login')) {
          return utf8Response(jsonEncode({'response': {'sid': 's${++passes}', 'beToken': 'pass$passes'}}));
        }
        if (path.endsWith('/check')) {
          final pass = request.headers['authorization']!.replaceFirst('Bearer ', '');
          return check?.call(pass) ??
              utf8Response(jsonEncode({'isOk': true, 'response': {'mediaSelector': {
                'url': 'https://link.test/smil', 'formats': 'MPEG-DASH', 'balance': true, 'publicUrl': 'https://p.test/m1',
              }}}));
        }
        if (path == '/smil') {
          expect(request.url.queryParameters, {'formats': 'M3U', 'balance': 'true', 'publicUrl': 'https://p.test/m1'});
          return utf8Response(manifest ?? smil());
        }
        return utf8Response(path.endsWith('web.m3u8') ? master : media);
      }));
      return (source, asked);
    }

    test('each episode is listed where it can be watched', () async {
      final asked = <String>[];
      final never = Completer<http.Response>();
      final source = MediasetEpisodesRemoteDataSource(
        checksTimeout: const Duration(milliseconds: 300),
        client: MockClient((request) async {
          final path = request.url.path;
          if (path == '/s/x/') {
            return utf8Response(page([
              for (final g in ['M1', 'MDsecret', 'MDclear', 'MDgone', 'MDslow'])
                row({'__typename': 'VideoItem', 'guid': g, 'url': '$_site/s/x/t1/v-$g/player/', 'cardTitle': g,
                  'editorialType': 'Full Episode'}),
            ]));
          }
          if (path.endsWith('/anonymous/login')) return utf8Response('{"response":{"sid":"s","beToken":"b"}}');
          if (path.endsWith('/check')) {
            final id = (jsonDecode(request.body) as Map)['contentId'] as String;
            asked.add(id);
            if (id == 'MDslow') return never.future;
            if (id == 'MDgone') return utf8Response('{"isOk":false,"error":{"code":"PL304"}}');
            return utf8Response(jsonEncode({'isOk': true, 'response': {'mediaSelector': {'url': 'https://link.test/$id'}}}));
          }
          if (path == '/MDsecret') return utf8Response(smil(attributes: ' security="commonEncryption"'));
          return utf8Response(path == '/MDclear' ? smil() : clear);
        }),
      );
      final episodes = await source.getEpisodes('s/x');
      expect({for (final e in episodes) e.id: e.isWatchedOutside},
          {'M1': true, 'MDsecret': true, 'MDclear': false, 'MDgone': false, 'MDslow': false});
      expect(asked, isNot(contains('M1')));
    });

    http.Response refused(String code) => utf8Response(jsonEncode({'isOk': false, 'error': {'code': code}}));

    test('a video in the clear gives its playlist', () async {
      expect(await services().$1.getStreamingUrl('MD1'), 'https://cdn.test/a/web.m3u8?t=1&u=2');
    });

    test('nothing encrypted is ever given, whoever says so', () async {
      for (final source in [
        services(manifest: smil(attributes: ' security="fairplay"')).$1,
        services(manifest: smil(attributes: ' security="commonEncryption"')).$1,
        services(master: '$clear$encrypted').$1,
        services(media: '#EXTM3U\n$encrypted').$1,
      ]) {
        await expectLater(source.getStreamingUrl('M1'), throwsA(isA<DrmProtectedException>()));
      }
    });

    test('says why a video is refused', () async {
      Matcher status(int? code) => throwsA(isA<ServerException>().having((e) => e.statusCode, 'statusCode', code));
      await expectLater(services(check: (_) => refused('PL022')).$1.getStreamingUrl('M1'), throwsA(isA<PremiumContentException>()));
      await expectLater(services(check: (_) => refused('PL304')).$1.getStreamingUrl('M1'), status(404));
      await expectLater(services(check: (_) => http.Response('<html>', 500)).$1.getStreamingUrl('M1'), status(500));
      await expectLater(
        services(manifest: '<smil><video src="https://x.test/Unavailable.flv"/><param name="isException" value="true"/>'
                '<param name="exception" value="GeoLocationBlocked"/><param name="responseCode" value="403"/></smil>')
            .$1.getStreamingUrl('M1'),
        status(403),
      );
      await expectLater(services(manifest: smil(src: 'https://x.test/Unavailable.flv')).$1.getStreamingUrl('M1'), status(404));
    });

    test('the videos on screen share a pass, and an expired one is changed once', () async {
      http.Response? expired(String pass) => pass == 'pass1' ? http.Response('{}', 401) : null;
      final ok = utf8Response(jsonEncode({'isOk': true, 'response': {'mediaSelector': {
        'url': 'https://link.test/smil', 'balance': true, 'publicUrl': 'https://p.test/m1',
      }}}));
      final (source, asked) = services(check: (pass) => expired(pass) ?? ok);
      await Future.wait([for (var i = 0; i < 4; i++) source.getStreamingUrl('MD$i')]);
      expect(asked.where((a) => a == 'login'), hasLength(2));

      // One that keeps being refused is not asked for forever.
      final (refusing, tries) = services(check: (_) => http.Response('{}', 401));
      await expectLater(refusing.getStreamingUrl('MD1'), throwsA(isA<ServerException>()));
      expect(tries.where((a) => a == 'check'), hasLength(2));
    });
  });
}
