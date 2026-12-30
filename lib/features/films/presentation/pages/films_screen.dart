import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../../core/entities/content_source.dart';
import '../../../../core/presentation/widgets/manual_focus_grid.dart';
import '../../../../core/presentation/widgets/poster_card.dart';
import '../../../../core/presentation/widgets/search_field.dart';
import '../../../../core/presentation/widgets/status_view.dart';
import '../../../../core/providers/navigation_provider.dart';
import '../../../episodes/presentation/providers/episodes_provider.dart';
import '../../../episodes/presentation/widgets/availability_banner.dart';
import '../../../episodes/presentation/widgets/episode_actions.dart';
import '../../../episodes/presentation/widgets/where_to_watch.dart';
import '../../../player/presentation/providers/downloads_provider.dart';
import '../../domain/film.dart';
import '../providers/films_provider.dart';

/// The films, in two lists: the ones that play here and the ones that open at
/// their provider's. Needs a [FilmsProvider] and an [EpisodesProvider] above.
class FilmsScreen extends StatefulWidget {
  const FilmsScreen({super.key});

  @override
  State<FilmsScreen> createState() => _FilmsScreenState();
}

class _FilmsScreenState extends State<FilmsScreen> {
  final _scrollController = ScrollController();
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  final _listsFocus = (here: FocusNode(debugLabel: 'FilmsHere'), outside: FocusNode(debugLabel: 'FilmsOutside'));
  final _gridKey = GlobalKey<ManualFocusGridState<Film>>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<FilmsProvider>().ensureLoaded();
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    _listsFocus.here.dispose();
    _listsFocus.outside.dispose();
    super.dispose();
  }

  void _toTop() {
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  void _search(String query) {
    context.read<FilmsProvider>().search(query);
    _toTop();
  }

  Future<void> _refresh() async {
    final films = context.read<FilmsProvider>();
    final messenger = ScaffoldMessenger.of(context);
    await films.load();
    // With films on screen there is nowhere else to say it.
    if (films.failure case final failure? when films.films.isNotEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  /// Between the search box and the films. Left and right change of button.
  KeyEventResult _onListsKey(FocusNode node, KeyEvent event) {
    final up = event.logicalKey == LogicalKeyboardKey.arrowUp;
    if (!up && event.logicalKey != LogicalKeyboardKey.arrowDown) return KeyEventResult.ignored;
    if (event is KeyDownEvent) up ? _searchFocus.requestFocus() : _gridKey.currentState?.restoreFocus();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final films = context.watch<FilmsProvider>();
    if (!films.isEnabled) {
      return Scaffold(
        body: SafeArea(
          child: StatusView(
            icon: Icons.tv_off,
            title: 'Las películas son de ${ContentSource.rtve.label}, que está desactivado',
            message: 'Puedes activarlo en Ajustes > Proveedores.',
            actionLabel: 'Ir a Ajustes',
            onAction: () => context.read<NavigationProvider>().setTab(AppTab.settings),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        titleSpacing: 12,
        title: SearchField(
          hint: 'Buscar películas',
          controller: _searchController,
          focusNode: _searchFocus,
          onSearch: _search,
          onFocusFirst: () => _gridKey.currentState?.resetFocus(),
          onFocusLast: () => _gridKey.currentState?.restoreFocus(),
        ),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), tooltip: 'Actualizar', onPressed: _refresh),
          const SizedBox(width: 8),
        ],
      ),
      body: _buildContent(films),
    );
  }

  Widget _buildContent(FilmsProvider films) {
    if (films.films.isEmpty) {
      if (films.isLoading) return const Center(child: CircularProgressIndicator());
      if (films.failure case final failure?) {
        return StatusView(
          icon: Icons.cloud_off,
          title: failure.message,
          message: 'Comprueba la conexión e inténtalo de nuevo.',
          onAction: films.load,
        );
      }
      if (films.query.isNotEmpty) {
        return StatusView(
          icon: Icons.search_off,
          title: 'Sin resultados para «${films.query}»',
          actionLabel: 'Borrar búsqueda',
          onAction: _searchController.clear,
        );
      }
      // Not asked for yet: it is, right after the first frame.
      return const SizedBox.shrink();
    }

    final navigation = context.read<NavigationProvider>();
    final barAtSide = context.select<NavigationProvider, bool>((n) => n.barAtSide);
    final canChoose = films.here.isNotEmpty && films.outside.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (films.outside.isNotEmpty)
          Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _onListsKey,
            child: WhereToWatch(
              provider: ContentSource.rtve.label,
              notice: 'Llevan DRM y se ven en la web o la app de RTVE Play. Al elegir una se abre allí.',
              here: films.here.length,
              outside: films.outside.length,
              showOutside: films.showOutside,
              focusNodes: _listsFocus,
              onChanged: (outside) {
                films.choose(outside: outside);
                _toTop();
              },
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: ManualFocusGrid<Film>(
              key: _gridKey,
              items: films.films,
              scrollController: _scrollController,
              onExitUp: (canChoose ? (films.showOutside ? _listsFocus.outside : _listsFocus.here) : _searchFocus)
                  .requestFocus,
              onExitDown: navigation.focusBar,
              onExitLeft: barAtSide ? navigation.focusBar : null,
              itemBuilder: (context, film, focusNode) {
                context.read<EpisodesProvider>().checkAvailability(film.video);
                return _FilmCard(key: ValueKey(film.video.id), film: film, focusNode: focusNode);
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _FilmCard extends StatelessWidget {
  final Film film;
  final FocusNode focusNode;

  const _FilmCard({super.key, required this.film, required this.focusNode});

  @override
  Widget build(BuildContext context) {
    final video = film.video;
    final downloaded = context.select<DownloadsProvider, bool>((d) => d.isDownloaded(video.id));
    // RTVE still lists a few old ones it no longer serves.
    final gone = context.select<EpisodesProvider, bool>(
        (episodes) => episodes.availabilityOf(video) == EpisodeAvailability.notAvailable);
    return PosterCard(
      title: video.title,
      imageUrl: video.imageUrl,
      source: video.source,
      focusNode: focusNode,
      state: downloaded ? 'descargada' : null,
      unavailable: gone && !downloaded ? 'No disponible' : null,
      onTap: () => EpisodeActions(film.cycle).open(context, video),
      onMenu: context.read<NavigationProvider>().focusBar,
      topLeft: downloaded ? const DownloadedRibbon() : null,
    );
  }
}
