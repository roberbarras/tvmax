import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../../../core/entities/content_source.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/utils/concurrency_helper.dart';
import '../../../../core/utils/logger_service.dart';
import '../../../../core/utils/text_search.dart';
import '../../../favorites/presentation/providers/favorites_provider.dart';
import '../../../settings/presentation/providers/settings_provider.dart';
import '../../domain/entities/program.dart';
import '../../domain/entities/program_category.dart';
import '../../domain/usecases/get_programs.dart';

/// A section of the catalog (a tab), mixing every enabled provider.
///
/// The first page of each provider is shown as soon as it arrives and the rest
/// is loaded in the background. Searching covers the other sections too.
class CatalogProvider extends ChangeNotifier {
  final ProgramCategory category;
  final GetPrograms getPrograms;
  final FavoritesProvider favoritesProvider;
  final SettingsProvider settingsProvider;

  /// Pause between background pages.
  final Duration pageDelay;

  CatalogProvider({
    required this.category,
    required this.getPrograms,
    required this.favoritesProvider,
    required this.settingsProvider,
    Duration? pageDelay,
  }) : pageDelay = pageDelay ?? ConcurrencyHelper.getBackgroundFetchDelay() {
    _sources = settingsProvider.enabledSources;
    favoritesProvider.addListener(_updateVisible);
    settingsProvider.addListener(_onSettingsChanged);
  }

  late Set<ContentSource> _sources;

  /// Loaded programs in catalog order. Only ever added to at the end, so the
  /// list doesn't jump under the user while the rest is loading.
  final List<Program> _loaded = [];
  final Set<String> _loadedIds = {};

  /// Programs of the other sections, loaded with the first search: each provider
  /// sorts its programs in its own way, so nobody knows where to look for one.
  final List<Program> _elsewhere = [];
  int _elsewhereGeneration = -1;
  bool _isLoadingElsewhere = false;

  /// Grows with every reload; a load that is no longer the current one stops.
  int _generation = 0;
  bool _started = false;
  bool _disposed = false;
  String _query = '';

  /// What the screen shows: favorites first, filtered by the search.
  List<Program> programs = const [];
  bool isLoading = false;

  /// Providers that could not be loaded. The others are shown anyway.
  final Map<ContentSource, Failure> failures = {};

  String get query => _query;

  /// There may be more results than the ones on screen.
  bool get isSearching => _query.isNotEmpty && (isLoading || _isLoadingElsewhere);

  /// Loads the section the first time its tab is opened.
  Future<void> ensureLoaded() async {
    if (!_started) await load();
  }

  Future<void> load({bool refresh = false}) async {
    _started = true;
    final generation = ++_generation;
    final sources = _sources;
    isLoading = true;
    failures.clear();
    if (!refresh) {
      _loaded.clear();
      _loadedIds.clear();
    }
    _updateVisible();
    if (_query.isNotEmpty) unawaited(_loadElsewhere());

    var total = 0;
    await for (final batch in _pages(category, generation, refresh: refresh, onFailure: _setFailure)) {
      if (_isStale(generation)) return;
      if (isLoading) {
        // On a refresh the old list stays on screen until there is a new one.
        if (refresh && batch.isNotEmpty) {
          _loaded.clear();
          _loadedIds.clear();
        }
        isLoading = false;
      }
      total += batch.length;
      _loaded.addAll(batch.where((p) => _loadedIds.add(p.id)));
      _updateVisible();
    }
    LoggerService().debug('[Catalog] ${category.name}: $total programas de ${sources.length} proveedores');
  }

  void _setFailure(ContentSource source, Failure failure) => failures[source] = failure;

  Future<void> _loadElsewhere() async {
    final generation = _generation;
    if (_elsewhereGeneration == generation) return;
    _elsewhereGeneration = generation;
    _elsewhere.clear();
    _isLoadingElsewhere = true;
    await Future.wait([
      for (final section in ProgramCategory.values)
        if (section != category)
          _pages(section, generation).forEach((batch) {
            if (_isStale(generation)) return;
            _elsewhere.addAll(batch);
            _updateVisible();
          }),
    ]);
    if (_isStale(generation)) return;
    _isLoadingElsewhere = false;
    _updateVisible();
  }

  /// The pages of a section, each one mixing the providers that still have any.
  Stream<List<Program>> _pages(
    ProgramCategory section,
    int generation, {
    bool refresh = false,
    void Function(ContentSource source, Failure failure)? onFailure,
  }) async* {
    var pending = _sources;
    for (var page = 0; pending.isNotEmpty; page++) {
      if (page > 0) await Future<void>.delayed(pageDelay);
      final unfinished = <ContentSource>{};
      final lists = await Future.wait(pending.map((source) async {
        final result = await getPrograms(
            GetProgramsParams(source: source, category: section, page: page, refresh: refresh));
        return result.fold((failure) {
          if (!_isStale(generation)) onFailure?.call(source, failure);
          return const <Program>[];
        }, (page) {
          if (!page.isLast) unfinished.add(source);
          return page.programs;
        });
      }));
      if (_isStale(generation)) return;
      yield _interleave(lists);
      pending = unfinished;
    }
  }

  bool _isStale(int generation) => _disposed || generation != _generation;

  /// Merges the lists keeping the order of each one and spreading the short
  /// ones along the long one, so that no provider is left at the end.
  static List<Program> _interleave(List<List<Program>> lists) {
    final ranked = [
      for (final (order, list) in lists.indexed)
        for (final (index, program) in list.indexed) ((index + 0.5) / list.length, order, program),
    ]..sort((a, b) {
        final byPosition = a.$1.compareTo(b.$1);
        return byPosition != 0 ? byPosition : a.$2.compareTo(b.$2);
      });
    return [for (final item in ranked) item.$3];
  }

  void search(String text) {
    final query = text.trim();
    if (query == _query) return;
    _query = query;
    if (_started && query.isNotEmpty) unawaited(_loadElsewhere());
    _updateVisible();
  }

  void _onSettingsChanged() {
    if (setEquals(_sources, settingsProvider.enabledSources)) return;
    _sources = settingsProvider.enabledSources;
    if (_started) load();
  }

  /// "Programas" is the home tab and puts every favorite first; the others,
  /// only the ones of their section.
  bool _isPinned(Program favorite) =>
      _sources.contains(favorite.source) &&
      (category == ProgramCategory.programs ||
          ProgramCategory.of(favorite) == category ||
          _loadedIds.contains(favorite.id));

  void _updateVisible() {
    if (_disposed) return;
    final favorites = favoritesProvider.favorites.where(_isPinned).toList();
    final favoriteIds = {for (final p in favorites) p.id};
    final search = TextSearch(_query);
    final found = [
      ...favorites,
      ..._loaded.where((p) => !favoriteIds.contains(p.id)),
      if (_query.isNotEmpty) ..._elsewhere.where((p) => !favoriteIds.contains(p.id) && !_loadedIds.contains(p.id)),
    ].where((p) => search.matches(p.title)).toList();
    // Who types the whole title wants that program, wherever it is.
    programs = [
      ...found.where((p) => search.isExactly(p.title)),
      ...found.where((p) => !search.isExactly(p.title)),
    ];
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    favoritesProvider.removeListener(_updateVisible);
    settingsProvider.removeListener(_onSettingsChanged);
    super.dispose();
  }
}
