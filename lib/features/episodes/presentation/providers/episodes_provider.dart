import 'dart:collection';
import 'package:flutter/foundation.dart';
import '../../../../core/entities/content_source.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/utils/concurrency_helper.dart';
import '../../domain/entities/episode.dart';
import '../../domain/usecases/get_episodes.dart';
import '../../domain/usecases/get_streaming_url.dart';

/// Whether an episode can be watched.
enum EpisodeAvailability { available, premium, drmProtected, notAvailable, unknown }

/// Episodes of the program on screen.
///
/// Shows the first page as soon as it arrives and loads the rest in the
/// background. Whether an episode can be watched is only known by asking for its
/// stream, so it is checked for the ones that get to be on screen.
class EpisodesProvider extends ChangeNotifier {
  final GetEpisodes getEpisodes;
  final GetStreamingUrl getStreamingUrl;

  EpisodesProvider({required this.getEpisodes, required this.getStreamingUrl});

  List<Episode> episodes = const [];
  bool isLoading = false;
  Failure? failure;

  /// Why the last [fetchStreamingUrl] failed. Kept apart from [failure] so a
  /// failed play doesn't replace the episode list with an error.
  Failure? playbackFailure;

  final Map<String, EpisodeAvailability> _availability = {};
  final Queue<Episode> _toCheck = Queue();
  final Set<String> _requested = {};
  int _checking = 0;
  bool _disposed = false;

  Future<void> fetchEpisodes(String programId, {required ContentSource source}) async {
    isLoading = true;
    failure = null;
    notifyListeners();

    final result = await getEpisodes(GetEpisodesParams(formatId: programId, source: source));
    if (_disposed) return;
    isLoading = false;
    result.fold((f) => failure = f, _add);
    notifyListeners();
    if (episodes.isNotEmpty) await _fetchRest(programId, source);
  }

  Future<void> _fetchRest(String programId, ContentSource source) async {
    for (var page = 1; !_disposed; page++) {
      await Future<void>.delayed(ConcurrencyHelper.getBackgroundFetchDelay());
      if (_disposed) return;
      final result = await getEpisodes(GetEpisodesParams(formatId: programId, page: page, source: source));
      if (_disposed) return;
      final before = episodes.length;
      result.fold((_) {}, _add);
      // Also stops on a page with nothing new, in case the server repeats the last one.
      if (episodes.length == before) return;
      notifyListeners();
    }
  }

  void _add(List<Episode> page) {
    final known = {for (final e in episodes) e.id};
    episodes = [...episodes, ...page.where((e) => known.add(e.id))];
  }

  /// Null while it hasn't been checked.
  EpisodeAvailability? availabilityOf(Episode episode) {
    if (episode.needsSubscription) return EpisodeAvailability.premium;
    if (episode.drmProtected) return EpisodeAvailability.drmProtected;
    return _availability[episode.id];
  }

  /// Called for each episode that comes on screen.
  void checkAvailability(Episode episode) {
    if (episode.drmProtected || episode.needsSubscription || !_requested.add(episode.id)) return;
    _toCheck.add(episode);
    _checkNext();
  }

  void _checkNext() {
    while (!_disposed && _toCheck.isNotEmpty && _checking < ConcurrencyHelper.getDynamicBatchSize()) {
      _checking++;
      // The last ones added are the ones on screen now.
      _check(_toCheck.removeLast()).whenComplete(() {
        _checking--;
        _checkNext();
      });
    }
  }

  Future<void> _check(Episode episode) async {
    final result = await getStreamingUrl(GetStreamingUrlParams(contentId: episode.id, source: episode.source));
    if (_disposed) return;
    _setAvailability(episode.id, result.fold(availabilityFor, (_) => EpisodeAvailability.available));
  }

  void _setAvailability(String id, EpisodeAvailability value) {
    if (_availability[id] == value) return;
    _availability[id] = value;
    notifyListeners();
  }

  static EpisodeAvailability availabilityFor(Failure failure) => switch (failure) {
        DrmProtectedFailure() => EpisodeAvailability.drmProtected,
        PremiumContentFailure(statusCode: 404) || ServerFailure(statusCode: 404) => EpisodeAvailability.notAvailable,
        PremiumContentFailure() || ServerFailure(statusCode: 401) => EpisodeAvailability.premium,
        // A network problem says nothing about the episode.
        _ => EpisodeAvailability.unknown,
      };

  /// URL to play or download [episode], or null (see [playbackFailure]).
  Future<String?> fetchStreamingUrl(Episode episode) async {
    playbackFailure = null;
    final result = await getStreamingUrl(GetStreamingUrlParams(contentId: episode.id, source: episode.source));
    return result.fold((failure) {
      playbackFailure = failure;
      _setAvailability(episode.id, availabilityFor(failure));
      return null;
    }, (url) {
      _setAvailability(episode.id, EpisodeAvailability.available);
      return url;
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _toCheck.clear();
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }
}
