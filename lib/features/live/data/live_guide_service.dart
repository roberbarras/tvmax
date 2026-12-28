import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/entities/content_source.dart';
import '../../../core/error/exceptions.dart';
import '../../../core/utils/constants.dart';
import 'live_service.dart';

/// What a channel is showing right now. Any of it can be missing: a channel
/// can be watched without knowing what is on.
class LiveProgram {
  final String? title;
  final String? imageUrl;

  /// The image is a frame of the broadcast, so it is out of date in minutes.
  final bool isFrame;
  final DateTime? start;
  final DateTime? end;

  const LiveProgram({this.title, this.imageUrl, this.isFrame = false, this.start, this.end});

  bool hasEnded(DateTime now) => end != null && !now.isBefore(end!);

  /// How much of it has been broadcast, from 0 to 1.
  double? progress(DateTime now) {
    final (start, end) = (this.start, this.end);
    if (start == null || end == null || !end.isAfter(start)) return null;
    return (now.difference(start).inSeconds / end.difference(start).inSeconds).clamp(0, 1).toDouble();
  }
}

/// Asks each provider what its channels are showing. No account is needed.
class LiveGuideService {
  final http.Client client;

  LiveGuideService({required this.client});

  /// Programmes on air by channel id. Channels without information are left out.
  Future<Map<String, LiveProgram>> load(ContentSource source) => switch (source) {
        ContentSource.atresplayer => _loadAtresplayer(),
        ContentSource.rtve => _loadRtve(),
        ContentSource.mediaset => _loadMediaset(),
      };

  Future<Map<String, LiveProgram>> _loadAtresplayer() async {
    final row = await _json('${AppConstants.apiBaseUrl}/client/v1/row/live', AppConstants.liveHeaders);
    return {
      for (final item in (row['itemRows'] as List? ?? const []).whereType<Map>())
        '${item['contentId']}': LiveProgram(
          title: _text(item['title']),
          imageUrl: _atresplayerImage(item['image']),
          start: _date(item['startTime']),
          end: _date(item['endTime']),
        ),
    };
  }

  /// The clean one has no title drawn on it: the card already writes it.
  static String? _atresplayerImage(Object? image) {
    if (image is! Map) return null;
    final images = image['images'];
    final clean = images is Map ? images['HORIZONTAL_CLEAN'] : null;
    final path = _text(clean is Map ? clean['path'] : null) ?? _text(image['pathHorizontal']);
    return path != null && path.endsWith('/') ? '${path}640x360.jpg' : path;
  }

  /// RTVE publishes a frame of every channel, renewed each minute, but its
  /// guide has nothing for the national ones.
  Future<Map<String, LiveProgram>> _loadRtve() async {
    // Another address each time: Flutter does not ask again for one it knows,
    // not even if it failed.
    final time = DateTime.now().millisecondsSinceEpoch;
    return {
      for (final channel in _channels(ContentSource.rtve))
        channel.id: LiveProgram(
          imageUrl: 'https://img.rtve.es/resources/thumbslive/H_${channel.id}.jpg?t=$time',
          isFrame: true,
        ),
    };
  }

  /// One request per channel; those that fail are left out.
  Future<Map<String, LiveProgram>> _loadMediaset() async {
    Object? error;
    final entries = await Future.wait(_channels(ContentSource.mediaset).map((channel) async {
      try {
        final event = await _json(LiveService.mediasetEventUrl(channel.id), AppConstants.mediasetHeaders);
        return MapEntry(
          channel.id,
          LiveProgram(
            title: _text(event['name']),
            imageUrl: _text(event['image_url']),
            start: _date(event['init']),
            end: _date(event['end']),
          ),
        );
      } catch (e) {
        error = e;
        return null;
      }
    }));
    final programs = Map.fromEntries(entries.nonNulls);
    if (programs.isEmpty && error != null) throw error!;
    return programs;
  }

  static Iterable<LiveChannel> _channels(ContentSource source) => LiveService.channels.where((c) => c.source == source);

  static String? _text(Object? value) => value is String && value.trim().isNotEmpty ? value.trim() : null;

  static DateTime? _date(Object? value) => value is int ? DateTime.fromMillisecondsSinceEpoch(value) : null;

  Future<Map<String, dynamic>> _json(String url, Map<String, String> headers) async {
    final response = await client.get(Uri.parse(url), headers: headers).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw ServerException(statusCode: response.statusCode);
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }
}
