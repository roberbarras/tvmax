import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../../core/entities/content_source.dart';
import '../../../core/error/exceptions.dart';
import '../../../core/utils/constants.dart';
import '../../../core/utils/hls_utils.dart';
import '../../../core/utils/logger_service.dart';

/// A live TV channel offered by Atresplayer, RTVE or Mediaset.
class LiveChannel {
  final String id;
  final String name;
  final ContentSource source;

  const LiveChannel({required this.id, required this.name, this.source = ContentSource.atresplayer});
}

/// A resolved live stream: the playable HLS URL plus the programme on air.
class LiveStream {
  final String url;
  final String? programTitle;

  const LiveStream({required this.url, this.programTitle});
}

/// Resolves live streams from the public Atresplayer player API, from RTVE and
/// from Mediaset.
///
/// No account or cookie is needed. The returned URL embeds a token that
/// expires after several hours, so ask for a fresh one on every playback.
class LiveService {
  final http.Client client;

  LiveService({required this.client});

  // RTVE's five national channels play clear through the rtvesec feeds (ztnr
  // answers La 1 and Teledeporte with SAMPLE-AES variants). The regional La 1
  // feeds are DRM too, so they are not offered. Mediaset's ids are the channel
  // slugs; its eight channels play clear (no DRM) through cerbero-signed URLs.
  static const channels = [
    LiveChannel(id: '5a6a165a7ed1a834493ebf6a', name: 'Antena 3'),
    LiveChannel(id: '5a6a172c7ed1a834493ebf6b', name: 'laSexta'),
    LiveChannel(id: '1688877', name: 'La 1', source: ContentSource.rtve),
    LiveChannel(id: '1688885', name: 'La 2', source: ContentSource.rtve),
    LiveChannel(id: '1712295', name: 'Teledeporte', source: ContentSource.rtve),
    LiveChannel(id: '1694255', name: '24h', source: ContentSource.rtve),
    LiveChannel(id: '5466990', name: 'Clan', source: ContentSource.rtve),
    LiveChannel(id: 'telecinco', name: 'Telecinco', source: ContentSource.mediaset),
    LiveChannel(id: 'cuatro', name: 'Cuatro', source: ContentSource.mediaset),
    LiveChannel(id: 'energy', name: 'Energy', source: ContentSource.mediaset),
    LiveChannel(id: 'fdf', name: 'FDF', source: ContentSource.mediaset),
    LiveChannel(id: 'divinity', name: 'Divinity', source: ContentSource.mediaset),
    LiveChannel(id: 'boing', name: 'Boing', source: ContentSource.mediaset),
    LiveChannel(id: 'bemad', name: 'Be Mad', source: ContentSource.mediaset),
    LiveChannel(id: 'mtmad-24h', name: 'mtmad 24h', source: ContentSource.mediaset),
  ];

  // RTVE's idAsset of each national channel. The clear feeds are unified at
  // rtvelivestream.rtve.es/rtvesec/{slug}/{slug}_main.m3u8 (no token needed).
  static const _rtveSlugs = {
    '1688877': 'la1',
    '1688885': 'la2',
    '1712295': 'tdp',
    '1694255': '24h',
    '5466990': 'clan',
  };

  // Mediaset's per-channel config (mab.mediaset.es). It points to the EPG
  // (programme on air), caronte (the stream list) and gbx, needed to sign a
  // stream URL through cerbero. All of them live under the "cuatro" namespace;
  // Cuatro itself is not in the multi-EPG, so it uses its own config like the
  // rest. Five is not in the multichannel listing either.
  static const _mediasetConfigs = {
    'telecinco':
        'https://mab.mediaset.es/1.0.0/get?oid=bitban_api&eid=%2Fapi%2Fcms%2Fcuatro%2Fvideos%2FMDSVST20210525_0002%2Fconfig%2Ffinal.json%3Fplatform%3Dmultisite',
    'cuatro':
        'https://mab.mediaset.es/1.0.0/get?oid=bitban_api&eid=%2Fapi%2Fcms%2Fcuatro%2Fvideos%2FMDSVST20210525_0003%2Fconfig%2Ffinal.json%3Fplatform%3Dmultisite',
    'energy':
        'https://mab.mediaset.es/1.0.0/get?oid=bitban_api&eid=%2Fapi%2Fcms%2Fcuatro%2Fvideos%2FMDSVST20210525_0013%2Fconfig%2Ffinal.json%3Fplatform%3Dmultisite',
    'fdf':
        'https://mab.mediaset.es/1.0.0/get?oid=bitban_api&eid=%2Fapi%2Fcms%2Fcuatro%2Fvideos%2FMDSVST20210525_0014%2Fconfig%2Ffinal.json%3Fplatform%3Dmultisite',
    'divinity':
        'https://mab.mediaset.es/1.0.0/get?oid=bitban_api&eid=%2Fapi%2Fcms%2Fcuatro%2Fvideos%2FMDSVST20210525_0012%2Fconfig%2Ffinal.json%3Fplatform%3Dmultisite',
    'boing':
        'https://mab.mediaset.es/1.0.0/get?oid=bitban_api&eid=%2Fapi%2Fcms%2Fcuatro%2Fvideos%2FMDSVST20210525_0021%2Fconfig%2Ffinal.json%3Fplatform%3Dmultisite',
    'bemad':
        'https://mab.mediaset.es/1.0.0/get?oid=bitban_api&eid=%2Fapi%2Fcms%2Fcuatro%2Fvideos%2FMDSVST20210525_0018%2Fconfig%2Ffinal.json%3Fplatform%3Dmultisite',
    'mtmad-24h':
        'https://mab.mediaset.es/1.0.0/get?oid=bitban_api&eid=%2Fapi%2Fcms%2Fcuatro%2Fvideos%2FMDSVST20210525_0016%2Fconfig%2Ffinal.json%3Fplatform%3Dmultisite',
  };

  // Preferred first: the "legacy" HLS ladder (audio+video muxed, no separate audio/subtitle
  // renditions). The standard master playlist, with EXT-X-MEDIA groups, is not recognised as HLS
  // by the libmpv build shipped for Android (mpv falls back to "plaintext playlist" and never plays).
  // The remaining entries are DASH/4K/SSAI variants we don't need.
  static const _preferredTypes = ['application/hls+legacy', 'application/vnd.apple.mpegurl'];

  /// Country Atresplayer sees for this device (live TV is geo-restricted to Spain).
  Future<void> _logIpLocation() async {
    try {
      final response = await client
          .get(Uri.parse('${AppConstants.apiBaseUrl}/client/v1/ipLocation'), headers: AppConstants.liveHeaders)
          .timeout(const Duration(seconds: 8));
      LoggerService().log('[Live] ipLocation: ${response.statusCode} ${response.body}');
    } catch (e) {
      LoggerService().warning('[Live] ipLocation falló: $e');
    }
  }

  Future<LiveStream> getStream(LiveChannel channel) {
    switch (channel.source) {
      case ContentSource.atresplayer:
        return _getAtresplayerStream(channel);
      case ContentSource.rtve:
        return _getRtveStream(channel);
      case ContentSource.mediaset:
        return _getMediasetStream(channel);
    }
  }

  Future<LiveStream> _getAtresplayerStream(LiveChannel channel) async {
    unawaited(_logIpLocation()); // only for the log: don't delay the channel
    final uri = Uri.parse('${AppConstants.apiBaseUrl}/player/v1/live/${channel.id}');
    final response = await client.get(uri, headers: AppConstants.liveHeaders).timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw ServerException(statusCode: response.statusCode);
    }

    final json = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final sources = ((json['sourcesLive'] as List?) ?? const []).whereType<Map>().toList();
    for (final type in _preferredTypes) {
      for (final source in sources) {
        final src = source['src'] as String?;
        if (source['type'] == type && src != null && src.isNotEmpty) {
          LoggerService().log('[Live] ${channel.name} ($type): ${Uri.parse(src).host} -> ${json['titulo']}');
          return LiveStream(url: src, programTitle: json['titulo'] as String?);
        }
      }
    }
    throw ServerException(statusCode: response.statusCode);
  }

  Future<LiveStream> _getRtveStream(LiveChannel channel) async {
    final slug = _rtveSlugs[channel.id]!;
    // ztnr answers La 1 and Teledeporte with DRM feeds (_dvr_drm), so the
    // clear rtvesec ones are used directly. Relative variant URLs resolve
    // against the final URL of redirects.
    final url = await _resolvePlaylist(
      Uri.parse('https://rtvelivestream.rtve.es/rtvesec/$slug/${slug}_main.m3u8'),
      AppConstants.rtveHeaders,
    );
    LoggerService().debug('[Live] ${channel.name}: ${url.host}');
    return LiveStream(url: url.toString());
  }

  /// Mediaset signs every stream through cerbero. The per-channel config
  /// points to the EPG (the programme on air, best-effort; the config title is
  /// the fallback), caronte (the delivery list) and gbx; a POST to cerbero
  /// with bbx+gbx returns one token per delivery. Outside Spain cerbero and
  /// the streams answer 403 (codes 4031/4036/4038/40313), which surfaces as
  /// ServerException(403) and the "¿fuera de España?" message.
  ///
  /// The fastly tokens last ~4h while the akamai ones expire in 3 min, hence
  /// the preference below; every playback resolves a fresh URL anyway, so no
  /// StreamExpiredException is needed here.
  Future<LiveStream> _getMediasetStream(LiveChannel channel) async {
    final config = await _mediasetJson(_mediasetConfigs[channel.id]!);
    final services = (config['services'] as Map?) ?? const {};
    final infoTitle = ((config['info'] as Map?)?['title']) as String?;

    // EPG: the programme on air. Best-effort — any failure falls back to the
    // config title ("Directo Telecinco").
    final programUrl = services['program'] as String?;
    final epgName = programUrl == null ? null : await _mediasetProgramName(programUrl);

    final caronteUrl = services['caronte'] as String?;
    final gbxUrl = services['gbx'] as String?;
    if (caronteUrl == null || gbxUrl == null) throw ServerException();
    final [caronte, gbxJson] = await Future.wait([_mediasetJson(caronteUrl), _mediasetJson(gbxUrl)]);
    final bbx = caronte['bbx'] as String?;
    final gbx = gbxJson['gbx'] as String?;
    if (bbx == null || gbx == null) throw ServerException();

    // Cerbero rejects a wrong Origin with 403 {"code":4031}.
    final cerberoUrl = (caronte['cerbero'] as String?) ?? 'https://cerbero.mediaset.es';
    final tokensResponse = await client
        .post(Uri.parse(cerberoUrl),
            headers: {...AppConstants.mediasetHeaders, 'content-type': 'application/json'},
            body: jsonEncode({'bbx': bbx, 'gbx': gbx}))
        .timeout(const Duration(seconds: 15));
    if (tokensResponse.statusCode != 200) throw ServerException(statusCode: tokensResponse.statusCode);
    final tokens = ((jsonDecode(utf8.decode(tokensResponse.bodyBytes)) as Map)['tokens'] as Map?) ?? const {};

    // Pick the best delivery that has a token. Fastly first (its tokens live
    // 4h vs akamai's 3 min), then HD, linear ads (the ctv.m3u8 streams; the
    // csai.m3u8 ones are client-side ads) and peninsula location. DRM sinks to
    // the bottom. Ties keep caronte's order (stable sort).
    final dls = ((caronte['dls'] as List?) ?? const []).whereType<Map>().toList();
    final ranked = [
      for (final (index, dl) in dls.indexed) (_dlScore(dl), index, dl),
    ]..sort((a, b) {
        final byScore = b.$1.compareTo(a.$1);
        return byScore != 0 ? byScore : a.$2.compareTo(b.$2);
      });

    for (final (_, _, dl) in ranked) {
      final token = ((tokens['${dl['lid']}'] as Map?)?['cdn']) as String?;
      final stream = dl['stream'] as String?;
      if (token == null || token.isEmpty || stream == null || stream.isEmpty) continue;
      final url = await _resolvePlaylist(Uri.parse('$stream?$token'), AppConstants.mediasetHeaders);
      LoggerService().debug('[Live] ${channel.name}: ${url.host}');
      return LiveStream(url: url.toString(), programTitle: epgName ?? infoTitle);
    }
    throw ServerException();
  }

  static int _dlScore(Map dl) {
    var score = 0;
    if (dl['cdn'] == 'fastly') score += 8;
    if (dl['quality'] == 'hd') score += 4;
    if (dl['adtype'] == 'linear') score += 2;
    if (dl['location'] == 'peninsula') score += 1;
    if (dl['drm'] == true) score -= 8;
    return score;
  }

  /// The programme on air, or null when the EPG says nothing usable.
  Future<String?> _mediasetProgramName(String url) async {
    try {
      final name = (await _mediasetJson(url))['name'] as String?;
      return (name == null || name.trim().isEmpty) ? null : name;
    } catch (_) {
      return null; // best-effort: the config title is used instead
    }
  }

  Future<Map<String, dynamic>> _mediasetJson(String url) async {
    final response =
        await client.get(Uri.parse(url), headers: AppConstants.mediasetHeaders).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw ServerException(statusCode: response.statusCode);
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  /// The playlist to play behind [masterUri]: when it is a master, its best
  /// variant (highest bandwidth first; audio-only renditions end up last), so
  /// its segments carry both audio and video. RTVE's masters have EXT-X-MEDIA
  /// audio/subtitle groups that the libmpv build shipped for Android does not
  /// recognise (see [_preferredTypes]). Both playlists are checked for
  /// encryption.
  Future<Uri> _resolvePlaylist(Uri masterUri, Map<String, String> headers) async {
    final (finalUri, master) = await _getPlaylist(masterUri, headers);
    if (HlsUtils.isEncrypted(master)) throw DrmProtectedException();

    final variants = HlsUtils.variants(master, finalUri);
    if (variants.isEmpty) return finalUri;

    final (_, media) = await _getPlaylist(variants.first, headers);
    if (HlsUtils.isEncrypted(media)) throw DrmProtectedException();
    return variants.first;
  }

  Future<(Uri, String)> _getPlaylist(Uri uri, Map<String, String> headers) async {
    final response = await client.get(uri, headers: headers).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw ServerException(statusCode: response.statusCode);
    final finalUri = response is http.BaseResponseWithUrl ? (response as http.BaseResponseWithUrl).url : uri;
    return (finalUri, response.body);
  }
}
