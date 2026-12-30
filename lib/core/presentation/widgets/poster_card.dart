import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../entities/content_source.dart';
import '../theme/app_theme.dart';
import 'source_badge.dart';
import 'tv_focus_wrapper.dart';

/// Poster with its title and provider, for the grids.
class PosterCard extends StatelessWidget {
  final String title;
  final String? imageUrl;
  final ContentSource source;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onMenu;
  final FocusNode? focusNode;

  /// Read aloud after the title and the provider.
  final String? state;

  /// It can't be watched: the poster is dimmed, with this text over it.
  final String? unavailable;

  /// Over the top corners of the poster.
  final Widget? topLeft;
  final Widget? topRight;

  const PosterCard({
    super.key,
    required this.title,
    required this.imageUrl,
    required this.source,
    required this.onTap,
    this.onLongPress,
    this.onMenu,
    this.focusNode,
    this.state,
    this.unavailable,
    this.topLeft,
    this.topRight,
  });

  @override
  Widget build(BuildContext context) {
    final image = imageUrl;
    return TvFocusWrapper(
      focusNode: focusNode,
      semanticLabel: [title, source.label, ?state, ?unavailable].join(', '),
      onTap: onTap,
      onLongPress: onLongPress,
      onMenu: onMenu,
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
                    SourceBadge(source),
                    const SizedBox(height: 4),
                    Text(
                      title,
                      style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.2, fontWeight: FontWeight.w600),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
            if (unavailable case final text?)
              ColoredBox(
                color: Colors.black54,
                child: Center(
                  child: Text(
                    text,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            if (topLeft case final corner?) Align(alignment: Alignment.topLeft, child: corner),
            if (topRight case final corner?) Align(alignment: Alignment.topRight, child: corner),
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
