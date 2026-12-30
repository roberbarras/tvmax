import 'dart:convert';
import 'dart:isolate';
import 'package:http/http.dart' as http;
import '../../../core/entities/content_source.dart';
import '../../../core/error/exceptions.dart';
import '../../../core/utils/constants.dart';
import '../../../core/utils/logger_service.dart';
import '../../episodes/data/datasources/rtve_episodes_remote_data_source.dart';
import '../../episodes/domain/entities/episode.dart';
import '../../programs/domain/entities/program.dart';
import '../domain/film.dart';

/// A film, and what is needed to put the list in order.
typedef ListedFilm = ({Film film, String? language});

/// The films of RTVE (public API, no account).
///
/// They are videos of its film cycles, each one a program of the catalog. There
/// is a query for all the films at once, but its pages repeat some and skip
/// others, so the cycles are read one by one.
///
/// The ones RTVE marks with DRM are never played here: they are listed with
/// their address in RTVE Play.
class RtveFilmsService {
  final http.Client client;

  RtveFilmsService({required this.client});

  static const pageSize = 60;
  static const _timeout = Duration(seconds: 20);

  /// Id and name of each cycle. In the ones with nothing but films all the
  /// videos are asked for, since the oldest films are not marked as such.
  static const _cycles = [
    (id: '61150', name: 'Somos cine', onlyFilms: true),
    (id: '77590', name: 'Cine internacional', onlyFilms: true),
    (id: '136150', name: 'Cine de siempre', onlyFilms: true),
    (id: '1001122', name: 'Cine en familia', onlyFilms: true),
    (id: '174770', name: 'Cinema en català', onlyFilms: true),
    (id: '1742', name: 'Versión española', onlyFilms: false),
    (id: '88070', name: 'Historia de nuestro cine', onlyFilms: false),
    (id: '1559', name: 'Cine de barrio', onlyFilms: false),
    (id: '1032309', name: 'Canal ARTE', onlyFilms: false),
  ];

  /// Every film, the last ones published first. A cycle that fails is left out,
  /// unless all of them do.
  Future<List<Film>> load() async {
    Object? error;
    final lists = await Future.wait(_cycles.map((cycle) async {
      try {
        return await _cycle(cycle.id, cycle.name, onlyFilms: cycle.onlyFilms);
      } catch (e) {
        LoggerService().warning('[Films] ${cycle.name}: $e');
        error = e;
        return const <ListedFilm>[];
      }
    }));
    final films = arrange([for (final list in lists) ...list]);
    if (films.isEmpty) throw error ?? ServerException(statusCode: 404);
    LoggerService().debug('[Films] ${films.length} películas');
    return films;
  }

  Future<List<ListedFilm>> _cycle(String id, String name, {required bool onlyFilms}) async {
    Future<({List<ListedFilm> films, int totalPages})> page(int number) async {
      final uri = Uri.parse('${AppConstants.rtveApiBaseUrl}/programas/$id/videos.json').replace(queryParameters: {
        'type': AppConstants.rtveFullEpisodeType,
        if (!onlyFilms) 'subType': AppConstants.rtveFilmSubType,
        'size': '$pageSize',
        'page': '$number',
      });
      final response = await client.get(uri, headers: AppConstants.rtveHeaders).timeout(_timeout);
      if (response.statusCode != 200) throw ServerException(statusCode: response.statusCode);
      return _parseInBackground(utf8.decode(response.bodyBytes), id, name);
    }

    final first = await page(1);
    final rest = await Future.wait([for (var i = 2; i <= first.totalPages; i++) page(i)]);
    return [...first.films, for (final next in rest) ...next.films];
  }

  // Half a megabyte per page. Static, so that the closure doesn't drag the client along.
  static Future<({List<ListedFilm> films, int totalPages})> _parseInBackground(String body, String id, String name) =>
      Isolate.run(() => parsePage(body, cycleId: id, cycleName: name), debugName: 'rtve-films');

  static ({List<ListedFilm> films, int totalPages}) parsePage(
    String body, {
    required String cycleId,
    required String cycleName,
  }) {
    final page = (jsonDecode(body) as Map<String, dynamic>)['page'] as Map<String, dynamic>? ?? const {};
    final cycle = Program(
      id: cycleId,
      title: cycleName,
      description: '',
      channel: ContentSource.rtve.label,
      source: ContentSource.rtve,
    );
    return (
      films: [
        for (final video in (page['items'] as List? ?? const []).whereType<Map<String, dynamic>>())
          if (_isFilm(video) && RtveEpisodesRemoteDataSource.isAvailable(video))
            (film: Film(cycle: cycle, video: _video(video)), language: video['language'] as String?),
      ],
      totalPages: page['totalPages'] as int? ?? 1,
    );
  }

  /// The cycles also have interviews and specials. The oldest films don't say
  /// what they are, but nothing else without a kind is this long.
  static bool _isFilm(Map<String, dynamic> video) => switch (video['subType']) {
        {'id': final Object id} => '$id' == AppConstants.rtveFilmSubType,
        _ => _minutes(video) >= 60,
      };

  static int _minutes(Map<String, dynamic> video) => switch (video['duration']) {
        final num milliseconds => (milliseconds / Duration.millisecondsPerMinute).round(),
        _ => 0,
      };

  static Episode _video(Map<String, dynamic> video) {
    final id = '${video['id']}';
    final minutes = _minutes(video);
    // The server scales the posters of this address; the originals are 300 KB each.
    final poster = (video['previews'] as Map?)?['vertical'] == null ? '' : '/vertical';
    return Episode(
      id: id,
      title: '${video['title'] ?? video['longTitle'] ?? ''}'.trim(),
      description: '${video['shortDescription'] ?? ''}'.trim(),
      imageUrl: 'https://img.rtve.es/v/$id$poster?w=400',
      duration: minutes > 0 ? '$minutes min' : null,
      publishDate: video['publicationDateTimestamp'] as int?,
      source: ContentSource.rtve,
      drmProtected: video['hasDRM'] == true,
      webUrl: video['htmlUrl'] as String?,
    );
  }

  /// Puts the last ones published first and tells apart the ones with the same
  /// title: the version in Catalan says so, and one published twice in the same
  /// language is listed once, the one that plays here if there is any.
  static List<Film> arrange(List<ListedFilm> films) {
    final sorted = [...films]
      ..sort((a, b) => (b.film.video.publishDate ?? 0).compareTo(a.film.video.publishDate ?? 0));
    String title(ListedFilm f) => f.film.video.title.toLowerCase();
    final languages = <String, Set<String?>>{};
    final chosen = <(String, String?), ListedFilm>{};
    for (final f in sorted) {
      languages.putIfAbsent(title(f), () => {}).add(f.language);
      final key = (title(f), f.language);
      final before = chosen[key];
      if (before == null || (before.film.video.drmProtected && !f.film.video.drmProtected)) chosen[key] = f;
    }
    return [
      for (final f in chosen.values)
        f.language == 'ca' && languages[title(f)]!.length > 1
            ? Film(cycle: f.film.cycle, video: f.film.video.withTitle('${f.film.video.title} (en catalán)'))
            : f.film,
    ];
  }
}
