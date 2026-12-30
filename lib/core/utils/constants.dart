import '../entities/content_source.dart';

class AppConstants {
  static const String apiBaseUrl = 'https://api.atresplayer.com';

  // Headers to mimic browser behavior. No accept-encoding: neither Dart nor mpv
  // can read brotli, and Dart asks for gzip on its own.
  static const Map<String, String> _baseApiHeaders = {
    'accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8',
    'accept-language': 'es-ES,es;q=0.8,en-US;q=0.5,en;q=0.3',
    'upgrade-insecure-requests': '1',
    'sec-fetch-dest': 'document',
    'sec-fetch-mode': 'navigate',
    'sec-fetch-site': 'none',
    'sec-fetch-user': '?1',
    'connection': 'keep-alive',
    'referer': 'https://www.atresplayer.com/',
    'user-agent': 'Mozilla/5.0 (X11; Linux x86_64; rv:106.0) Gecko/20100101 Firefox/106.0',
  };

  // Live streams are public: no cookie, so never send the user's session to the CDN.
  static const Map<String, String> liveHeaders = {
    'referer': 'https://www.atresplayer.com/',
    'user-agent': 'Mozilla/5.0 (X11; Linux x86_64; rv:106.0) Gecko/20100101 Firefox/106.0',
  };

  // RTVE needs no account. ztnr.rtve.es rejects requests without a browser user-agent.
  static const Map<String, String> rtveHeaders = {
    'referer': 'https://www.rtve.es/',
    'user-agent': 'Mozilla/5.0 (X11; Linux x86_64; rv:128.0) Gecko/20100101 Firefox/128.0',
  };

  // Mediaset needs no account and no cookie. cerbero answers 403 {"code":4031}
  // when the Origin is not mediaset.es, and the stream it signs only opens with
  // the user-agent that asked for it: without one here, Dart and mpv would each
  // send their own and the player would get a 403.
  static const Map<String, String> mediasetHeaders = {
    'origin': 'https://www.mediaset.es',
    'referer': 'https://www.mediaset.es/',
    'user-agent': 'Mozilla/5.0 (X11; Linux x86_64; rv:128.0) Gecko/20100101 Firefox/128.0',
  };

  // Mediaset Infinity, the on-demand site. The catalog and the videos of each
  // program come in the data of its pages, and the streams from the service its
  // player asks (see docs/mediaset_content_research.md).
  static const String mediasetInfinityBaseUrl = 'https://www.mediasetinfinity.es';
  static const String mediasetServicesBaseUrl = 'https://services-ott-prod-fe.mediaset.net/esp';
  static const String mediasetImagesBaseUrl = 'https://img-prod-api2.mediasetplay.mediaset.it/api/images';

  static const String rtveApiBaseUrl = 'https://www.rtve.es/api';
  // "Medio" 850 is television: it leaves out the radio and podcast programs.
  static const String rtveTvMedioId = '850';
  // Video type of full episodes (the rest are clips, trailers, extras...).
  static const String rtveFullEpisodeType = '39816';
  // Of the full episodes, the ones that are films.
  static const String rtveFilmSubType = '130734';

  /// Headers for media and API requests of [source]. The Atresplayer cookie
  /// is never sent to the other providers' hosts.
  static Map<String, String> headersFor(ContentSource source, String? cookie) {
    switch (source) {
      case ContentSource.atresplayer:
        return getHeaders(cookie);
      case ContentSource.rtve:
        return rtveHeaders;
      case ContentSource.mediaset:
        return mediasetHeaders;
    }
  }

  /// Headers for the media servers, which need no account: the stream URL is
  /// already signed. Used for downloads.
  static Map<String, String> publicHeadersFor(ContentSource source) => switch (source) {
        ContentSource.atresplayer => liveHeaders,
        ContentSource.rtve => rtveHeaders,
        ContentSource.mediaset => mediasetHeaders,
      };

  static Map<String, String> getHeaders(String? cookie) => {
        ..._baseApiHeaders,
        if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
      };

  // Atresplayer channel the catalog is listed from. The sections are in
  // ProgramCategory.
  static const String mainChannelId = '5a6b32667ed1a834493ec03b';
}
