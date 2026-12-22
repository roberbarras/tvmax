import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/utils/constants.dart';
import '../../../../core/utils/logger_service.dart';
import '../models/episode_model.dart';

/// Episodes of a provider.
abstract class EpisodesRemoteDataSource {
  /// Episodes of the program [formatId], newest first. [page] starts at 0; a
  /// page past the last one is empty.
  Future<List<EpisodeModel>> getEpisodes(String formatId, {int page = 0});

  /// URL to play an episode. Throws [PremiumContentException] or
  /// [DrmProtectedException] when it can't be watched.
  Future<String> getStreamingUrl(String contentId);
}

class AtresplayerEpisodesRemoteDataSource implements EpisodesRemoteDataSource {
  final http.Client client;
  final SharedPreferences sharedPreferences;

  AtresplayerEpisodesRemoteDataSource({required this.client, required this.sharedPreferences});

  static const _timeout = Duration(seconds: 20);

  /// Best first. HLS is what the quality picker and the downloads understand.
  static const _preferredTypes = [
    'application/vnd.apple.mpegurl',
    'application/hls+legacy',
    'application/dash+xml',
  ];

  @override
  Future<List<EpisodeModel>> getEpisodes(String formatId, {int page = 0}) async {
    // Browsing needs no account, so the cookie is not sent.
    final uri = Uri.parse(
      '${AppConstants.apiBaseUrl}/client/v1/row/search?entityType=ATPEpisode&formatId=$formatId&size=100&page=$page',
    );
    final json = _decode(await client.get(uri).timeout(_timeout));
    return [
      for (final row in (json['itemRows'] as List? ?? const []).whereType<Map<String, dynamic>>())
        EpisodeModel.fromJson(row),
    ];
  }

  @override
  Future<String> getStreamingUrl(String contentId) async {
    final uri = Uri.parse('${AppConstants.apiBaseUrl}/player/v1/episode/$contentId');
    final headers = AppConstants.getHeaders(sharedPreferences.getString('auth_cookie'));
    final json = _decode(await client.get(uri, headers: headers).timeout(_timeout));
    final url = pickSource(json['sources'] as List? ?? const []);
    if (url == null) throw ServerException(statusCode: 404);
    return url;
  }

  /// The preferred one of the player API's sources, or null if there is none.
  static String? pickSource(List<dynamic> sources) {
    final usable = [
      for (final source in sources.whereType<Map>())
        if (source['src'] case final String src when src.isNotEmpty) (type: source['type'], src: src),
    ];
    for (final type in _preferredTypes) {
      for (final source in usable) {
        if (source.type == type) return source.src;
      }
    }
    return usable.firstOrNull?.src;
  }

  Map<String, dynamic> _decode(http.Response response) {
    final status = response.statusCode;
    if (status == 200) return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    LoggerService().debug('[Atresplayer] $status en ${response.request?.url}');
    if (status == 403 || status == 404) throw PremiumContentException(statusCode: status);
    throw ServerException(statusCode: status);
  }
}
