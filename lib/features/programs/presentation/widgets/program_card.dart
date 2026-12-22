import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../../core/presentation/theme/app_theme.dart';
import '../../../../core/presentation/widgets/source_badge.dart';
import '../../../../core/presentation/widgets/tv_focus_wrapper.dart';
import '../../../../core/providers/navigation_provider.dart';
import '../../../episodes/presentation/widgets/availability_banner.dart';
import '../../../favorites/presentation/providers/favorites_provider.dart';
import '../../../player/presentation/providers/downloads_provider.dart';
import '../../domain/entities/program.dart';

/// Poster of a program. Tap opens it; long press (or holding OK) adds it to
/// favorites, since a remote can't reach the heart.
class ProgramCard extends StatelessWidget {
  final Program program;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  const ProgramCard({super.key, required this.program, required this.onTap, this.focusNode});

  Future<void> _toggleFavorite(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final added = await context.read<FavoritesProvider>().toggleFavorite(program);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(added ? '${program.title}: añadido a favoritos' : '${program.title}: quitado de favoritos'),
        duration: const Duration(seconds: 2),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final hasDownloads = context.select<DownloadsProvider, bool>(
      (downloads) => downloads.programHasDownloads(program.id, program.title),
    );
    final isFavorite = context.select<FavoritesProvider, bool>((favorites) => favorites.isFavorite(program.id));
    final image = program.imageUrlVertical ?? program.imageUrlHorizontal;

    return TvFocusWrapper(
      focusNode: focusNode,
      semanticLabel: '${program.title}, ${program.source.label}${isFavorite ? ', favorito' : ''}',
      onTap: onTap,
      onLongPress: () => _toggleFavorite(context),
      onMenu: context.read<NavigationProvider>().focusBar,
      child: Card(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (image == null || image.isEmpty)
              const _PosterPlaceholder()
            else
              CachedNetworkImage(
                imageUrl: image,
                fit: BoxFit.cover,
                memCacheHeight: 480, // enough for a grid item; the originals are much larger
                fadeInDuration: const Duration(milliseconds: 200),
                placeholder: (_, _) => const ColoredBox(color: AppColors.surfaceHigh),
                errorWidget: (_, _, _) => const _PosterPlaceholder(),
              ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                width: double.infinity,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [Color(0xF0000000), Color(0xB0000000), Colors.transparent],
                    stops: [0, 0.55, 1],
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(8, 28, 8, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SourceBadge(program.source),
                    const SizedBox(height: 4),
                    Text(
                      program.title,
                      style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.2, fontWeight: FontWeight.w600),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
            if (hasDownloads)
              const Align(
                alignment: Alignment.topLeft,
                child: AvailabilityBanner(
                  text: 'DESCARGADO',
                  color: AppColors.downloaded,
                  corner: BannerCorner.topLeft,
                  size: 64,
                  bannerHeight: 14,
                  fontSize: 8,
                ),
              ),
            Align(
              alignment: Alignment.topRight,
              // ExcludeFocus keeps the D-pad on the card.
              child: ExcludeFocus(
                child: IconButton(
                  tooltip: isFavorite ? 'Quitar de favoritos' : 'Añadir a favoritos',
                  icon: Icon(
                    isFavorite ? Icons.favorite : Icons.favorite_border,
                    size: 22,
                    color: isFavorite ? AppColors.danger : Colors.white,
                    shadows: const [Shadow(blurRadius: 4)],
                  ),
                  onPressed: () => context.read<FavoritesProvider>().toggleFavorite(program),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PosterPlaceholder extends StatelessWidget {
  const _PosterPlaceholder();

  @override
  Widget build(BuildContext context) => const ColoredBox(
        color: AppColors.surfaceHigh,
        child: Center(child: Icon(Icons.movie_outlined, size: 40, color: Colors.white38)),
      );
}
