import 'dart:collection';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'package:http/http.dart' as http;
import '../../../../core/entities/content_source.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/utils/constants.dart';
import '../../../../core/utils/hls_utils.dart';
import '../../../../core/utils/logger_service.dart';
import '../../../../core/utils/next_data.dart';
import '../models/episode_model.dart';
import 'episodes_remote_data_source.dart';

/// A page of a program: its videos and the addresses of its other seasons.
typedef MediasetProgramPage = ({List<EpisodeModel> episodes, List<String> otherSeasons});

/// Videos and stream URLs of Mediaset Infinity's programs (no account needed;
/// see docs/mediaset_content_research.md).
///
/// Only the episodes are listed: the site also publishes clips and advances of
/// them, which are left out where they are read. A few episodes are served in
/// the clear and play here. The rest are DRM-protected: DRM is never played or
/// circumvented, so they are listed with the address where Mediaset offers
/// them. Whatever the site says a video is, its stream is checked and an
/// encrypted one raises [DrmProtectedException].
class MediasetEpisodesRemoteDataSource implements EpisodesRemoteDataSource {
  final http.Client client;

  /// How long a page can wait to know which of its videos play here.
  final Duration checksTimeout;

  MediasetEpisodesRemoteDataSource({required this.client, this.checksTimeout = const Duration(seconds: 6)});

  static const _timeout = Duration(seconds: 20);
  static const _site = AppConstants.mediasetInfinityBaseUrl;
  static const _services = AppConstants.mediasetServicesBaseUrl;

  /// Kinds of video that are not episodes, as the site calls them.
  static const _notEpisodes = {'Clip', 'Promo', 'Trailer'};

  /// Of each program opened, the seasons still to read and the videos already
  /// given.
  final Map<String, ({List<String> seasonsLeft, Set<String> seen})> _opened = {};

  /// Pass of an anonymous visitor, like the one the site gives to anybody who
  /// opens it. Kept as a future so that the episodes on screen share one.
  Future<({String session, String token})>? _visitor;

  /// The first page is the season the site opens the program with; each of the
  /// next ones, another season.
  @override
  Future<List<EpisodeModel>> getEpisodes(String formatId, {int page = 0}) async {
    if (page == 0) {
      final first = await _programPage('$_site/$formatId/', formatId);
      _opened[formatId] = (seasonsLeft: [...first.otherSeasons], seen: {for (final e in first.episodes) e.id});
      if (first.episodes.isNotEmpty) return first.episodes;
    }
    // A page with nothing new would look like the end, and there are seasons
    // with nothing but clips and others with the videos of the season before.
    if (_opened[formatId] case (:final seasonsLeft, :final seen)) {
      while (seasonsLeft.isNotEmpty) {
        final season = await _programPage(seasonsLeft.removeAt(0), formatId);
        final unseen = [for (final e in season.episodes) if (seen.add(e.id)) e];
        if (unseen.isNotEmpty) return unseen;
      }
    }
    return [];
  }

  Future<MediasetProgramPage> _programPage(String address, String programId) async {
    final response = await client.get(Uri.parse(address), headers: AppConstants.mediasetHeaders).timeout(_timeout);
    if (response.statusCode != 200) throw ServerException(statusCode: response.statusCode);
    final (:episodes, :otherSeasons) = await _parseInBackground(utf8.decode(response.bodyBytes), programId);
    return (episodes: await _markEncrypted(episodes), otherSeasons: otherSeasons);
  }

  /// Asks for the videos the page doesn't say enough about, so that each one is
  /// listed where it can be watched. One without an answer is left as it was:
  /// it is asked for again when it comes on screen.
  Future<List<EpisodeModel>> _markEncrypted(List<EpisodeModel> episodes) async {
    final toAsk = Queue.of([for (final e in episodes) if (!e.isWatchedOutside) e.id]);
    final encrypted = <String>{};
    Future<void> ask() async {
      while (toAsk.isNotEmpty) {
        final id = toAsk.removeFirst();
        try {
          await getStreamingUrl(id);
        } on DrmProtectedException {
          encrypted.add(id);
        } catch (_) {
          // Says nothing about its encryption.
        }
      }
    }

    await Future.wait([for (var i = 0; i < 6; i++) ask()]).timeout(checksTimeout, onTimeout: () {
      toAsk.clear();
      return const [];
    });
    return [for (final e in episodes) encrypted.contains(e.id) ? e.asDrmProtected() : e];
  }

  // Over a megabyte of data. Static, so that the closure doesn't drag the client along.
  static Future<MediasetProgramPage> _parseInBackground(String html, String programId) =>
      Isolate.run(() => parseProgramPage(html, programId), debugName: 'mediaset-program');

  /// Reads the page of a program or of one of its seasons, in the order of the
  /// site. [programId] is its 'section/slug': the page also has videos of other
  /// programs.
  static MediasetProgramPage parseProgramPage(String html, String programId) {
    final episodes = <String, EpisodeModel>{};
    final seasons = <String>{};
    // 'section/slug/season/…': the season on this page needn't be read again.
    final here = <String>{};
    NextData.visitObjects(html, (object) {
      if (object case {'__typename': 'VideoItem', 'guid': final String guid, 'url': final String url}
          when url.startsWith('$_site/$programId/')) {
        here.add(Uri.parse(url).pathSegments[2]);
        if (!_notEpisodes.contains(object['editorialType'])) {
          episodes.putIfAbsent(guid, () => _episode(guid, url, object));
        }
      } else if (object case {'__typename': 'SeriesItem', 'seasons': final List<dynamic> found}) {
        for (final season in found) {
          if (season case {'cardLink': {'value': final String address}} when address.startsWith('$_site/$programId/')) {
            seasons.add(address);
          }
        }
      }
    });

    return (
      episodes: [...episodes.values],
      otherSeasons: [
        for (final address in seasons)
          if (!here.contains(Uri.parse(address).pathSegments.where((s) => s.isNotEmpty).last)) address,
      ],
    );
  }

  static EpisodeModel _episode(String guid, String url, Map<String, dynamic> item) {
    final description = (item['description'] ?? item['cardText'] ?? '') as String;
    final published = DateTime.tryParse('${item['lastPublishDate']}');
    return EpisodeModel(
      id: guid,
      title: '${item['cardTitle'] ?? 'Vídeo'}'.trim(),
      // Long texts are a reference ("$1a") to another row.
      description: description.startsWith(r'$') ? '' : description,
      imageUrl: '${AppConstants.mediasetImagesBaseUrl}/mp/v5/esp/$guid/image_keyframe_poster/640/360',
      duration: _duration(item['duration']),
      publishDate: published?.millisecondsSinceEpoch,
      source: ContentSource.mediaset,
      webUrl: url,
      // Complete episodes are always protected, so there is no need to ask for
      // each one. "MD" is what the web team uploads: extras, interviews and a
      // few short web series, some of them in the clear.
      drmProtected: item['editorialType'] == 'Full Episode' && !guid.startsWith('MD'),
      // The label of the subscription that includes it.
      needsSubscription: item['channelLabels'] != null,
    );
  }

  static String? _duration(Object? seconds) => switch (seconds) {
        final num s when s >= 60 => '${(s / 60).round()} min',
        final num s when s > 0 => '${s.round()} s',
        _ => null,
      };

  /// [contentId] is the guid of the video.
  @override
  Future<String> getStreamingUrl(String contentId) async {
    final selector = await _selector(contentId);
    final address = Uri.parse('${selector.remove('url')}');
    final manifest = await _get(address.replace(queryParameters: {
      for (final MapEntry(:key, :value) in selector.entries) key: '$value',
      'formats': 'M3U', // HLS: the player, the quality picker and the downloads all handle it.
    }));

    final stream = parseManifest(manifest);
    final master = await _get(stream);
    if (HlsUtils.isEncrypted(master)) throw DrmProtectedException();
    if (HlsUtils.variants(master, stream).firstOrNull case final variant?) {
      if (HlsUtils.isEncrypted(await _get(variant))) throw DrmProtectedException();
    }
    return stream.toString();
  }

  Future<String> _get(Uri address) async {
    final response = await client.get(address, headers: AppConstants.mediasetHeaders).timeout(_timeout);
    if (response.statusCode != 200) throw ServerException(statusCode: response.statusCode);
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }

  /// The stream in the SMIL [manifest] of a video.
  static Uri parseManifest(String manifest) {
    String? param(String name) => RegExp('<param name="$name" value="([^"]*)"').firstMatch(manifest)?.group(1);
    if (param('isException') == 'true') {
      LoggerService().warning('[Mediaset] ${param('exception')}: ${param('responseCode')}');
      throw ServerException(statusCode: int.tryParse(param('responseCode') ?? ''));
    }
    // "commonEncryption" or "fairplay".
    if (RegExp(r'\ssecurity="[^"]+"').hasMatch(manifest)) throw DrmProtectedException();
    final src = RegExp(r'<(?:video|ref)\b[^>]*\ssrc="([^"]+)"').firstMatch(manifest)?.group(1)?.replaceAll('&amp;', '&');
    final stream = src == null ? null : Uri.tryParse(src);
    if (stream == null || !stream.path.endsWith('.m3u8')) throw ServerException(statusCode: 404);
    return stream;
  }

  /// Asks whether the video can be watched, and with it, where to ask for it.
  Future<Map<String, dynamic>> _selector(String guid, {bool retry = true}) async {
    final asking = _visitor ??= _enter();
    final ({String session, String token}) visitor;
    try {
      visitor = await asking;
    } catch (_) {
      if (identical(_visitor, asking)) _visitor = null;
      rethrow;
    }
    final (status, answer) = await _post(
      '$_services/playback/v3.0/check?sid=${Uri.encodeQueryComponent(visitor.session)}',
      {'contentId': guid, 'streamType': 'VOD', 'delivery': 'Streaming', 'createDevice': true},
      token: visitor.token,
    );
    if (status == 401 && retry) {
      // The pass expired: get another one, unless somebody else already did.
      if (identical(_visitor, asking)) _visitor = null;
      return _selector(guid, retry: false);
    }
    if (answer case {'isOk': true, 'response': {'mediaSelector': final Map<String, dynamic> selector}}) {
      return {...selector};
    }
    final code = switch (answer) { {'error': {'code': final String code}} => code, _ => null };
    LoggerService().debug('[Mediaset] $guid: $status ${code ?? ''}');
    throw switch (code) {
      'PL022' => PremiumContentException(), // Needs a subscription.
      'PL304' => ServerException(statusCode: 404), // No such video.
      _ => ServerException(statusCode: status),
    };
  }

  Future<({String session, String token})> _enter() async {
    final random = Random.secure();
    final (status, answer) = await _post('$_services/idm/v3.0/anonymous/login', {
      // Made up each time: it says nothing about the device.
      'client_id': [for (var i = 0; i < 16; i++) random.nextInt(256).toRadixString(16).padLeft(2, '0')].join(),
      'appName': 'web//tvmax',
    });
    if (answer case {'response': {'sid': final String session, 'beToken': final String token}}) {
      return (session: session, token: token);
    }
    throw ServerException(statusCode: status);
  }

  Future<(int, Object?)> _post(String address, Map<String, Object> body, {String? token}) async {
    final response = await client
        .post(Uri.parse(address),
            headers: {
              ...AppConstants.mediasetHeaders,
              'content-type': 'application/json',
              if (token != null) 'authorization': 'Bearer $token',
            },
            body: jsonEncode(body))
        .timeout(_timeout);
    try {
      return (response.statusCode, jsonDecode(utf8.decode(response.bodyBytes)));
    } on FormatException {
      return (response.statusCode, null);
    }
  }
}
