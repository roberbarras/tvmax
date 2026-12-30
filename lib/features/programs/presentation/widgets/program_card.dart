import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../../core/presentation/theme/app_theme.dart';
import '../../../../core/presentation/widgets/poster_card.dart';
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

    return PosterCard(
      title: program.title,
      imageUrl: program.imageUrlVertical ?? program.imageUrlHorizontal,
      source: program.source,
      focusNode: focusNode,
      state: isFavorite ? 'favorito' : null,
      onTap: onTap,
      onLongPress: () => _toggleFavorite(context),
      onMenu: context.read<NavigationProvider>().focusBar,
      topLeft: hasDownloads ? const DownloadedRibbon() : null,
      // ExcludeFocus keeps the D-pad on the card.
      topRight: ExcludeFocus(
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
    );
  }
}
