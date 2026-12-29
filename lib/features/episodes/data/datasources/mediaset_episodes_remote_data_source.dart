import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../../../core/entities/content_source.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/utils/constants.dart';
import '../../../../core/utils/json_ld.dart';
import '../models/episode_model.dart';
import 'episodes_remote_data_source.dart';

/// Episodes and stream URLs of Mediaset Infinity programs.
///
/// A program's page lists its videos as cards with everything the episode list
/// needs (description, thumbnail, and for daily programs date, channel and
/// duration). The player page of each episode carries the stream URL as JSON-LD
/// (`VideoObject.contentUrl`), the same one the site's `<video>` uses.
class MediasetEpisodesRemoteDataSource implements EpisodesRemoteDataSource {
  final http.Client client;

  MediasetEpisodesRemoteDataSource({required this.client});

  static const _timeout = Duration(seconds: 20);

  @override
  Future<List<EpisodeModel>> getEpisodes(String formatId, {int page = 0}) async {
    // The program page lists every episode at once; there is no paging behind it.
    if (page > 0) return [];
    final uri = Uri.parse('${AppConstants.mediasetInfinityBaseUrl}/$formatId/');
    final response = await client.get(uri, headers: AppConstants.mediasetHeaders).timeout(_timeout);
    if (response.statusCode != 200) throw ServerException(statusCode: response.statusCode);
    return parseEpisodes(utf8.decode(response.bodyBytes));
  }

  @override
  Future<String> getStreamingUrl(String contentId) async {
    final uri = Uri.parse('${AppConstants.mediasetInfinityBaseUrl}/$contentId');
    final response = await client.get(uri, headers: AppConstants.mediasetHeaders).timeout(_timeout);
    if (response.statusCode != 200) throw ServerException(statusCode: response.statusCode);
    final video = parseVideoObject(utf8.decode(response.bodyBytes));
    // No VideoObject (or no stream in it): the episode was withdrawn.
    if (video == null || video.url.isEmpty) throw ServerException(statusCode: 404);
    if (video.premium) throw PremiumContentException();
    return video.url;
  }

  /// The videos of a program page, in the order the site lists them (daily
  /// programs newest first, series in season order). Full episodes come first;
  /// programs without any list all their videos instead, like RTVE's.
  static List<EpisodeModel> parseEpisodes(String html) {
    // The same episode can appear as a rich card and as a «Último episodio»
    // promo with the same href: keep whichever carries more (the one with an image).
    final cards = <String, String>{};
    for (final anchor in _anchor.allMatches(html)) {
      final href = anchor.group(1)!.replaceAll('&amp;', '&');
      final inner = anchor.group(2)!;
      final saved = cards[href];
      if (saved == null || (!saved.contains('img-prod') && inner.contains('img-prod'))) cards[href] = inner;
    }

    final full = cards.entries.where((e) => e.key.contains('/episodios/')).toList();
    return [
      for (final card in (full.isNotEmpty ? full : cards.entries.toList()))
        if (_episode(card.key, _unescape(card.value)) case final episode when episode.id.isNotEmpty) episode,
    ];
  }

  static final _anchor = RegExp(r'<a\b[^>]*href="(/[^"]*?/player/)"[^>]*>(.*?)</a>', dotAll: true);

  static EpisodeModel _episode(String href, String inner) {
    final text = _text(inner);
    final date = RegExp(r'(\d{1,2})/(\d{1,2})/(\d{4})').firstMatch(text);
    final duration = RegExp(r'(\d+)\s*MIN', caseSensitive: false).firstMatch(text);

    // Cards carry no title. The date is the best one there is; failing that the
    // episode number («episodio-2-…»), failing that the legible slug of clips.
    final number = RegExp(r'episodio-(\d+)-').firstMatch(href);
    final title = date != null
        ? date.group(0)!
        : number != null
            ? 'Episodio ${number.group(1)}'
            : _prettify(href);

    return EpisodeModel(
      id: href.replaceFirst(RegExp(r'^/'), ''),
      title: title,
      description: _description(text),
      imageUrl: _image(RegExp(r'https://img-prod[^"\s<>]+').firstMatch(inner)?.group(0)),
      duration: duration == null ? null : '${duration.group(1)} min',
      publishDate: date == null
          ? null
          : DateTime(int.parse(date.group(3)!), int.parse(date.group(2)!), int.parse(date.group(1)!)
          ).millisecondsSinceEpoch,
      source: ContentSource.mediaset,
    );
  }

  /// Card text is the description plus buttons and metadata («Mi lista», the
  /// date, «Episodio completo», «18 dic | Telecinco», «132 MIN»): the
  /// description is what comes before all of them.
  static String _description(String text) {
    final boilerplate = RegExp(r'Mi lista|Último episodio|Primer episodio|\d{1,2}/\d{1,2}/\d{4}|\d+\s*MIN', caseSensitive: false);
    final cut = boilerplate.firstMatch(text);
    return (cut == null ? text : text.substring(0, cut.start)).trim();
  }

  /// 'ada-colau-critica-a-cayetana' → 'Ada colau critica a cayetana'.
  static String _prettify(String href) {
    // The slug is the segment before «player»: '/…/top-videos/ada-colau-…/'.
    final path = href.replaceFirst(RegExp(r'/player/$'), '');
    final slug = Uri.parse(path).pathSegments.where((s) => s.isNotEmpty).last;
    // Drops the trailing «-40_020990906» guid and any «programa-1033» part.
    final words = slug.replaceFirst(RegExp(r'-\d+_[0-9A-Za-z]+$'), '').split('-');
    if (words.isEmpty || words.last.isEmpty) return 'Vídeo';
    final title = words.join(' ');
    return title[0].toUpperCase() + title.substring(1);
  }

  /// Keyframe posters come sized for the card grid; the image API scales on the
  /// server, so ask for one fit for the episode list.
  static String? _image(String? url) => url?.replaceFirstMapped(
        RegExp(r'image_keyframe_poster/\d+/\d+.*$'),
        (_) => 'image_keyframe_poster/640/360',
      );

  static String _text(String html) => _unescape(html.replaceAll(RegExp(r'<[^>]+>'), ' ')).replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _unescape(String text) => text
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#x27;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&');

  /// The [VideoObject] of an episode's player page: the stream URL and whether
  /// it needs a subscription. Null when the page has none.
  static ({String url, bool premium})? parseVideoObject(String html) {
    for (final object in jsonLdObjects(html)) {
      if (jsonLdIsType(object, 'VideoObject')) {
        return (url: '${object['contentUrl'] ?? ''}', premium: object['requiresSubscription'] == true);
      }
    }
    return null;
  }
}