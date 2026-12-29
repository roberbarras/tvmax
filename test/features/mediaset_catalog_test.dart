import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tvflix/core/entities/content_source.dart';
import 'package:tvflix/core/error/exceptions.dart';
import 'package:tvflix/features/episodes/data/datasources/mediaset_episodes_remote_data_source.dart';
import 'package:tvflix/features/episodes/data/models/episode_model.dart';
import 'package:tvflix/features/programs/data/datasources/mediaset_programs_remote_data_source.dart';
import 'package:tvflix/features/programs/data/models/program_model.dart';
import 'package:tvflix/features/programs/domain/entities/program_category.dart';

// Fixtures: trimmed pages of Mediaset Infinity captured on 2026-12-28.
String fixture(String name) => File('test/fixtures/mediaset/$name').readAsStringSync();

const _base = 'https://img-prod-api2.mediasetplay.mediaset.it/api/images';

void main() {
  group('Mediaset programs (program page JSON-LD)', () {
    final program = MediasetProgramsRemoteDataSource.parseProgramPage(
      fixture('program.html'),
      id: 'programas-tv/el-programa-de-ana-rosa',
    )!;

    test('maps the TVSeries block, minus the site suffix', () {
      expect(program.title, 'El programa de Ana Rosa 2026');
      expect(program.channel, 'Mediaset');
      expect(program.source, ContentSource.mediaset);
      expect(program.description, startsWith('Espacio que analiza cada mañana'));
    });

    test('the genre decides the section', () {
      // «Actualidad» is news.
      expect(program.categoryId, ProgramCategory.news.idFor(ContentSource.mediaset));
    });

    test('rebuilds both posters from the id of the image API', () {
      expect(
        program.imageUrlHorizontal,
        '$_base/mse/v5/esp/MS000000111888/image_header_poster/640/336',
      );
      expect(
        program.imageUrlVertical,
        '$_base/mse/v5/esp/MS000000111888/image_vertical/400/600',
      );
    });

    test('a page without a TVSeries yields no program', () {
      expect(MediasetProgramsRemoteDataSource.parseProgramPage('<p>hola</p>', id: 'x/y'), isNull);
    });

    test('genres map to sections, and unknown ones fall back to the section of the page', () {
      ProgramCategory? categoryOf(String? genre, {String id = 'programas-tv/x'}) => ProgramCategory.of(
            MediasetProgramsRemoteDataSource.parseProgramPage(
              '<script type="application/ld+json">{"@type":"TVSeries","name":"X | Mediaset Infinity",'
              '"genre":${genre == null ? 'null' : '"$genre"'}}</script>',
              id: id,
            )!,
          );

      expect(categoryOf('Actualidad'), ProgramCategory.news);
      expect(categoryOf('Telenovela'), ProgramCategory.series);
      expect(categoryOf('Reportajes'), ProgramCategory.documentaries);
      // «Reality» maps to nothing: the section of the page decides.
      expect(categoryOf('Reality', id: 'series-online/x'), ProgramCategory.series);
      expect(categoryOf(null, id: 'informativos/x'), ProgramCategory.news);
      expect(categoryOf('Reality'), ProgramCategory.programs);
    });

    test('a program without a poster has no images', () {
      final p = MediasetProgramsRemoteDataSource.parseProgramPage(
        '<script type="application/ld+json">{"@type":"TVSeries","name":"Sin póster"}</script>',
        id: 'programas-tv/x',
      )!;
      expect(p.imageUrlHorizontal, isNull);
      expect(p.imageUrlVertical, isNull);
    });

    test('survives the database round trip with its source', () {
      expect(ProgramModel.fromDb(program.toJson()), program);
    });
  });

  group('Mediaset episodes (program page cards)', () {
    final episodes = MediasetEpisodesRemoteDataSource.parseEpisodes(fixture('program.html'));

    test('lists the full episodes, in the order the site shows them', () {
      expect(
        episodes.map((e) => e.id),
        [
          'programas-tv/el-programa-de-ana-rosa/2026/episodios/programa-5082-40_021024429/player/',
          'programas-tv/el-programa-de-ana-rosa/2026/episodios/programa-5080-40_020984537/player/',
          'programas-tv/el-programa-de-ana-rosa/2026/episodios/programa-5081-40_020993989/player/',
        ],
      );
      expect(episodes.every((e) => e.source == ContentSource.mediaset), isTrue);
    });

    test('the «Último episodio» promo does not duplicate its episode', () {
      // The same href appears twice on the page: the card with the image wins.
      final latest = episodes.first;
      expect(latest.title, '28/12/2026');
      expect(latest.description, startsWith('Donald Trump ha lanzado varios misiles'));
      expect(latest.duration, '128 min');
      expect(latest.publishDate, DateTime(2026, 12, 28).millisecondsSinceEpoch);
      expect(latest.imageUrl, contains('image_keyframe_poster/640/360'));
      expect(latest.imageUrl, isNot(contains('?r=')));
    });

    test('cards carry their date, channel and duration as metadata', () {
      final older = episodes[1];
      expect(older.title, '23/12/2026');
      expect(older.description, startsWith('‘El programa de Ana Rosa’ analiza'));
      expect(older.duration, '132 min');
      expect(older.publishDate, DateTime(2026, 12, 23).millisecondsSinceEpoch);

      expect(episodes[2].title, '24/12/2026');
    });

    test('cards without a date fall back to the episode number', () {
      const html = '<a href="/series-online/x/temporada-1/episodios/episodio-3-abc/player/">'
          '<span>Sin fecha en la tarjeta</span></a>';
      final e = MediasetEpisodesRemoteDataSource.parseEpisodes(html).single;
      expect(e.title, 'Episodio 3');
      expect(e.publishDate, isNull);
      expect(e.duration, isNull);
    });

    test('programs without full episodes list all their videos', () {
      const html = '<a href="/programas-tv/x/2026/top-videos/ada-colau-critica-a-cayetana-40_020990906/player/">'
          '<img src="https://img-prod-api2.mediasetplay.mediaset.it/api/images/mp/v5/esp/MD1/image_keyframe_poster/240/136?r=a"/></a>';
      final videos = MediasetEpisodesRemoteDataSource.parseEpisodes(html);
      expect(videos, hasLength(1));
      expect(videos.single.title, 'Ada colau critica a cayetana');
    });

    test('survives the database round trip', () {
      for (final e in episodes) {
        expect(EpisodeModel.fromDb(e.toJson()), e);
      }
    });
  });

  group('Mediaset streams (player page VideoObject)', () {
    test('reads the stream URL and the subscription flag', () {
      final video = MediasetEpisodesRemoteDataSource.parseVideoObject(fixture('player.html'))!;
      expect(video.url, 'https://link-ott-prod.mediaset.net/finder/esp/M510006700505900');
      expect(video.premium, isFalse);
    });

    test('a page without a VideoObject has no stream', () {
      expect(MediasetEpisodesRemoteDataSource.parseVideoObject('<p>hola</p>'), isNull);
    });

    MediasetEpisodesRemoteDataSource client(Map<String, Object>? video, {int status = 200}) =>
        MediasetEpisodesRemoteDataSource(
          client: MockClient((request) async {
            if (status != 200) return http.Response('', status);
            final body = video == null ? '<p>nada</p>' : '<script type="application/ld+json">${jsonEncode(video)}</script>';
            return http.Response(body, 200);
          }),
        );

    test('getStreamingUrl returns the finder URL of the episode', () async {
      final url = await client({'@type': 'VideoObject', 'contentUrl': 'https://finder.test/esp/M1'}).getStreamingUrl('programas-tv/x/2026/episodios/e1/player');
      expect(url, 'https://finder.test/esp/M1');
    });

    test('a premium episode is refused', () async {
      await expectLater(
        client({'@type': ['VideoObject'], 'contentUrl': 'https://finder.test/esp/M1', 'requiresSubscription': true})
            .getStreamingUrl('e1'),
        throwsA(isA<PremiumContentException>()),
      );
    });

    test('a withdrawn episode or a broken page is a server error', () async {
      await expectLater(client(null).getStreamingUrl('e1'), throwsA(isA<ServerException>()));
      await expectLater(client({'@type': 'VideoObject'}, status: 500).getStreamingUrl('e1'),
          throwsA(isA<ServerException>().having((e) => e.statusCode, 'statusCode', 500)));
    });

    test('the program page lists every episode at once: there is no second page', () async {
      final source = MediasetEpisodesRemoteDataSource(
        client: MockClient((_) async => http.Response.bytes(utf8.encode(fixture('program.html')), 200)),
      );
      expect(await source.getEpisodes('programas-tv/el-programa-de-ana-rosa'), hasLength(3));
      expect(await source.getEpisodes('programas-tv/el-programa-de-ana-rosa', page: 1), isEmpty);
    });
  });

  group('Mediaset catalog (sitemaps and batching)', () {
    const index = '<sitemapindex>'
        '<url><loc>https://www.mediasetinfinity.es/sitemapPrograms_0.xml</loc></url>'
        '<url><loc>https://www.mediasetinfinity.es/sitemapSeries_0.xml</loc></url>'
        '<url><loc>https://www.mediasetinfinity.es/sitemapVideos_0.xml</loc></url>'
        '</sitemapindex>';

    String sitemap(Iterable<String> urls) =>
        '<urlset>${urls.map((u) => '<url><loc>$u</loc></url>').join()}</urlset>';

    String programPage(String genre) =>
        '<script type="application/ld+json">{"@type":"TVSeries","name":"$genre | Mediaset Infinity",'
        '"genre":"$genre"}</script>';

    /// Serves the sitemaps and one page per program. [programs] maps a slug to
    /// its genre; every requested page is counted.
    MediasetProgramsRemoteDataSource catalog({
      required Map<String, String> programs,
      int sitemapStatus = 200,
      int pageStatus = 200,
      required Map<String, int> fetched,
    }) {
      final seriesSitemap = sitemap([for (final slug in programs.keys) 'https://www.mediasetinfinity.es/$slug/']);
      return MediasetProgramsRemoteDataSource(
        client: MockClient((request) async {
          final path = request.url.path;
          if (path == '/sitemap.xml') {
            fetched['index'] = (fetched['index'] ?? 0) + 1;
            return http.Response(index, sitemapStatus);
          }
          if (path == '/sitemapSeries_0.xml') {
            return http.Response(seriesSitemap, sitemapStatus);
          }
          if (path == '/sitemapPrograms_0.xml') {
            // Episode URLs only: no program page hides here.
            return http.Response(sitemap(['https://www.mediasetinfinity.es/programas-tv/x/2026/episodios/e1/player/']), sitemapStatus);
          }
          final slug = request.url.pathSegments.where((s) => s.isNotEmpty).join('/');
          if (programs.containsKey(slug)) {
            fetched[slug] = (fetched[slug] ?? 0) + 1;
            return http.Response(programPage(programs[slug]!), pageStatus);
          }
          return http.Response('', 404);
        }),
      );
    }

    test('finds the program pages of the sitemaps, once each', () async {
      final fetched = <String, int>{};
      final source = catalog(programs: {
        'programas-tv/a1': 'Actualidad',
        'series-online/b1': 'Telenovela',
      }, fetched: fetched);

      final news = await source.getPrograms(category: ProgramCategory.news);
      expect(news.programs.map((p) => p.id), ['programas-tv/a1']);
      expect(news.isLast, isTrue);

      final series = await source.getPrograms(category: ProgramCategory.series);
      expect(series.programs.map((p) => p.id), ['series-online/b1']);

      // The sitemaps and each program page were read once for both sections.
      expect(fetched['index'], 1);
      expect(fetched.values.every((n) => n == 1), isTrue);
    });

    test('a section page reads a window of programs and paginates past it', () async {
      final fetched = <String, int>{};
      final source = catalog(
        programs: {for (var i = 0; i < 250; i++) 'programas-tv/p$i': 'Actualidad'},
        fetched: fetched,
      );

      final first = await source.getPrograms(category: ProgramCategory.news);
      expect(first.programs, hasLength(200));
      expect(first.isLast, isFalse);

      final second = await source.getPrograms(category: ProgramCategory.news, page: 1);
      expect(second.programs, hasLength(50));
      expect(second.isLast, isTrue);

      // Every program page was fetched exactly once across the three calls.
      final again = await source.getPrograms(category: ProgramCategory.news);
      expect(again.programs.map((p) => p.id), first.programs.map((p) => p.id));
      expect(fetched.values.every((n) => n == 1), isTrue);
    });

    test('when no page can be read the repository hears about it', () async {
      final source = catalog(programs: {'programas-tv/a1': 'Actualidad'}, pageStatus: 500, fetched: {});
      await expectLater(
        source.getPrograms(category: ProgramCategory.news),
        throwsA(isA<ServerException>().having((e) => e.statusCode, 'statusCode', 503)),
      );
    });

    test('a failed sitemap is not remembered', () async {
      final fetched = <String, int>{};
      final source = catalog(programs: {'programas-tv/a1': 'Actualidad'}, sitemapStatus: 500, fetched: fetched);
      await expectLater(source.getPrograms(category: ProgramCategory.news), throwsA(isA<ServerException>()));
      // The failure is not cached: the next call reads the index again.
      await expectLater(
        source.getPrograms(category: ProgramCategory.news, refresh: true),
        throwsA(isA<ServerException>()),
      );
      expect(fetched['index'], 2);
    });

    test('reads the <loc> of a sitemap in order', () {
      expect(
        MediasetProgramsRemoteDataSource.parseSitemap('<urlset><url><loc>https://a/1</loc></url><url><loc>https://a/2</loc></url></urlset>'),
        ['https://a/1', 'https://a/2'],
      );
    });
  });
}

