import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../../core/presentation/theme/app_theme.dart';
import '../../../../core/presentation/widgets/source_badge.dart';
import '../../../../core/presentation/widgets/status_view.dart';
import '../../../favorites/presentation/providers/favorites_provider.dart';
import '../../../player/presentation/providers/downloads_provider.dart';
import '../../../programs/domain/entities/program.dart';
import '../../domain/entities/episode.dart';
import '../providers/episodes_provider.dart';
import '../widgets/episode_actions.dart';
import '../widgets/episode_tile.dart';

class EpisodesScreen extends StatefulWidget {
  final Program program;

  const EpisodesScreen({super.key, required this.program});

  @override
  State<EpisodesScreen> createState() => _EpisodesScreenState();
}

class _EpisodesScreenState extends State<EpisodesScreen> {
  late final _actions = EpisodeActions(widget.program);

  Program get _program => widget.program;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final episodes = context.read<EpisodesProvider>();
    final downloads = context.read<DownloadsProvider>();
    await Future.wait([
      episodes.fetchEpisodes(_program.id, source: _program.source),
      downloads.refresh(), // files may have been deleted since the last check
    ]);
    // Files downloaded by older versions have no entry yet: find them by name.
    await downloads.adoptExistingFiles(
      programId: _program.id,
      programTitle: _program.title,
      episodes: episodes.episodes,
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<EpisodesProvider>();
    final isFavorite = context.select<FavoritesProvider, bool>((f) => f.isFavorite(_program.id));

    return Scaffold(
      appBar: AppBar(
        title: Text(_program.title),
        actions: [
          IconButton(
            tooltip: isFavorite ? 'Quitar de favoritos' : 'Añadir a favoritos',
            icon: Icon(isFavorite ? Icons.favorite : Icons.favorite_border, color: isFavorite ? AppColors.danger : null),
            onPressed: () => context.read<FavoritesProvider>().toggleFavorite(_program),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _ProgramHeader(_program)),
          if (provider.episodes.isNotEmpty)
            _buildEpisodes(provider)
          else
            SliverFillRemaining(
              hasScrollBody: false,
              child: provider.failure != null
                  ? StatusView(icon: Icons.cloud_off, title: provider.failure!.message, onAction: _load)
                  : provider.isLoading
                      ? const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))
                      : const StatusView(icon: Icons.video_library_outlined, title: 'No hay episodios disponibles'),
            ),
        ],
      ),
    );
  }

  Widget _buildEpisodes(EpisodesProvider provider) {
    final downloads = context.watch<DownloadsProvider>();
    return SliverSafeArea(
      top: false,
      sliver: SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        sliver: SliverGrid.builder(
          // One column on phones, two on tablets and TVs, more on wide windows.
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 620,
            mainAxisExtent: EpisodeTile.heightFor(context),
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
          ),
          itemCount: provider.episodes.length,
          itemBuilder: (context, index) {
            final Episode episode = provider.episodes[index];
            final download = downloads.downloadFor(episode.id);
            provider.checkAvailability(episode);
            return EpisodeTile(
              key: ValueKey(episode.id),
              episode: episode,
              availability: provider.availabilityOf(episode),
              download: download?.status,
              progress: (download?.isActive ?? false) ? downloads.progressOf(episode.id) : null,
              autofocus: index == 0,
              onTap: () => _actions.open(context, episode),
            );
          },
        ),
      ),
    );
  }
}

class _ProgramHeader extends StatefulWidget {
  final Program program;

  const _ProgramHeader(this.program);

  @override
  State<_ProgramHeader> createState() => _ProgramHeaderState();
}

class _ProgramHeaderState extends State<_ProgramHeader> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final program = widget.program;
    final theme = Theme.of(context);
    final image = program.imageUrlVertical ?? program.imageUrlHorizontal;
    final description = program.description.trim();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (image != null && image.isNotEmpty) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: CachedNetworkImage(
                imageUrl: image,
                width: 84,
                height: 120,
                fit: BoxFit.cover,
                memCacheHeight: 360,
                errorWidget: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
            const SizedBox(width: 16),
          ],
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SourceBadge(program.source),
                  const SizedBox(height: 8),
                  if (description.isEmpty)
                    Text(program.title, style: theme.textTheme.titleLarge)
                  else ...[
                    // Not focusable: with a remote the focus goes straight to the episodes.
                    GestureDetector(
                      onTap: () => setState(() => _expanded = !_expanded),
                      child: AnimatedSize(
                        duration: const Duration(milliseconds: 200),
                        alignment: Alignment.topLeft,
                        child: Text(
                          description,
                          maxLines: _expanded ? null : 4,
                          overflow: _expanded ? null : TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
