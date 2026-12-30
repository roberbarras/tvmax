import 'package:flutter/foundation.dart';
import '../../../../core/entities/content_source.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/utils/logger_service.dart';
import '../../../../core/utils/text_search.dart';
import '../../../settings/presentation/providers/settings_provider.dart';
import '../../data/rtve_films_service.dart';
import '../../domain/film.dart';

/// The films tab: the ones that play here and the ones that only do at RTVE's.
class FilmsProvider extends ChangeNotifier {
  final RtveFilmsService service;
  final SettingsProvider settingsProvider;

  FilmsProvider({required this.service, required this.settingsProvider}) {
    _enabled = isEnabled;
    settingsProvider.addListener(_onSettingsChanged);
  }

  late bool _enabled;
  List<Film> _all = const [];
  String _query = '';
  bool _choseOutside = false;
  bool _opened = false;
  bool _started = false;
  bool _disposed = false;

  /// What the search leaves of each list.
  List<Film> here = const [];
  List<Film> outside = const [];
  bool isLoading = false;
  Failure? failure;

  String get query => _query;

  /// All the films are RTVE's, and it can be turned off.
  bool get isEnabled => settingsProvider.isSourceEnabled(ContentSource.rtve);

  /// Which list is on screen. When the search only finds films in one, that one.
  bool get showOutside => here.isEmpty != outside.isEmpty ? here.isEmpty : _choseOutside;

  List<Film> get films => showOutside ? outside : here;

  void choose({required bool outside}) {
    _choseOutside = outside;
    notifyListeners();
  }

  /// Loads the films the first time the tab is opened.
  Future<void> ensureLoaded() async {
    _opened = true;
    if (!_started && isEnabled) await load();
  }

  /// Also to refresh: the films on screen stay until there are new ones.
  Future<void> load() async {
    if (isLoading) return;
    _started = true;
    isLoading = true;
    failure = null;
    notifyListeners();
    try {
      _all = await service.load();
    } catch (e) {
      LoggerService().warning('[Films] $e');
      failure = const NetworkFailure('No se pudieron cargar las películas');
    }
    isLoading = false;
    _update();
  }

  void search(String text) {
    final query = text.trim();
    if (query == _query) return;
    _query = query;
    _update();
  }

  void _update() {
    final search = TextSearch(_query);
    final found = [for (final film in _all) if (search.matches(film.video.title)) film];
    here = [for (final film in found) if (!film.video.isWatchedOutside) film];
    outside = [for (final film in found) if (film.video.isWatchedOutside) film];
    notifyListeners();
  }

  void _onSettingsChanged() {
    if (_enabled == isEnabled) return;
    _enabled = isEnabled;
    notifyListeners();
    // The tab was opened with nothing to show.
    if (_opened) ensureLoaded();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    settingsProvider.removeListener(_onSettingsChanged);
    super.dispose();
  }
}
