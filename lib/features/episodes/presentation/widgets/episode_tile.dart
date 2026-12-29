import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart' hide DownloadProgress;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../core/presentation/theme/app_theme.dart';
import '../../../../core/presentation/widgets/tv_focus_wrapper.dart';
import '../../../player/domain/entities/download_item.dart';
import '../../../player/domain/entities/download_task.dart';
import '../../domain/entities/episode.dart';
import '../providers/episodes_provider.dart';

/// Row of the episode list: picture, title, details, and whether it can be
/// watched or is downloaded.
class EpisodeTile extends StatelessWidget {
  final Episode episode;
  final EpisodeAvailability? availability;
  final DownloadStatus? download;
  final ValueListenable<DownloadProgress>? progress;
  final bool autofocus;
  final VoidCallback onTap;

  const EpisodeTile({
    super.key,
    required this.episode,
    required this.availability,
    required this.download,
    this.progress,
    this.autofocus = false,
    required this.onTap,
  });

  /// Room for two lines of title and two of description at the user's text size.
  static double heightFor(BuildContext context) => 28 + MediaQuery.textScalerOf(context).scale(76);

  bool get _downloading => download == DownloadStatus.queued || download == DownloadStatus.downloading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final blocked = switch (availability) {
      null || EpisodeAvailability.available || EpisodeAvailability.unknown => false,
      // It opens at the provider's.
      EpisodeAvailability.drmProtected when episode.webUrl != null => false,
      _ => download != DownloadStatus.completed,
    };
    final details = [
      if (episode.publishDate case final date?)
        DateFormat('dd/MM/yyyy').format(DateTime.fromMillisecondsSinceEpoch(date)),
      if (episode.duration case final duration? when duration.isNotEmpty) duration,
    ].join(' · ');

    return TvFocusWrapper(
      autofocus: autofocus,
      scaleFactor: 1.01,
      onTap: onTap,
      child: Card(
        child: Opacity(
          opacity: blocked ? 0.6 : 1,
          child: LayoutBuilder(
            builder: (context, constraints) => Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  // 16:9 where it fits; on narrow phones the text needs the room.
                  width: (constraints.maxHeight * 16 / 9).clamp(0, constraints.maxWidth * 0.38),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _Thumbnail(episode.imageUrl),
                      if (_downloading && progress != null)
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: ValueListenableBuilder(
                            valueListenable: progress!,
                            builder: (_, value, _) => LinearProgressIndicator(value: value.fraction, minHeight: 4),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          episode.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(height: 1.2),
                        ),
                        if (episode.description.isNotEmpty)
                          Flexible(
                            child: Text(
                              episode.description,
                              maxLines: details.isEmpty ? 2 : 1,
                              overflow: TextOverflow.ellipsis,
                              style: muted,
                            ),
                          ),
                        const SizedBox(height: 4),
                        LayoutBuilder(
                          builder: (context, row) => Row(
                            children: [
                              // On a narrow phone with large text the label alone can be too wide.
                              if (_status() case final status?) ...[
                                ConstrainedBox(
                                  constraints: BoxConstraints(maxWidth: math.max(0, row.maxWidth - 8)),
                                  child: status,
                                ),
                                const SizedBox(width: 8),
                              ],
                              Expanded(
                                child: Text(details, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget? _status() {
    if (download == DownloadStatus.completed) {
      return const StatusChip('Descargado', AppColors.downloaded, icon: Icons.download_done);
    }
    if (_downloading) return const StatusChip('Descargando', AppColors.neutral, icon: Icons.downloading);
    return switch (availability) {
      EpisodeAvailability.available => const StatusChip('Disponible', AppColors.success),
      EpisodeAvailability.premium => const StatusChip('Premium', AppColors.danger, icon: Icons.lock_outline),
      EpisodeAvailability.drmProtected when episode.webUrl != null =>
        const StatusChip('Web', AppColors.neutral, icon: Icons.open_in_new),
      EpisodeAvailability.drmProtected => const StatusChip('Protegido', AppColors.neutral, icon: Icons.lock_outline),
      EpisodeAvailability.notAvailable => const StatusChip('No disponible', AppColors.neutral),
      EpisodeAvailability.unknown || null => null,
    };
  }
}

class StatusChip extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;

  const StatusChip(this.label, this.color, {super.key, this.icon});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 12, color: Colors.white), const SizedBox(width: 4)],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
}

class _Thumbnail extends StatelessWidget {
  final String? url;

  const _Thumbnail(this.url);

  @override
  Widget build(BuildContext context) {
    const fallback = ColoredBox(
      color: AppColors.surfaceHigh,
      child: Center(child: Icon(Icons.movie_outlined, color: Colors.white38)),
    );
    final url = this.url;
    if (url == null || url.isEmpty) return fallback;
    return CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      memCacheWidth: 400,
      placeholder: (_, _) => const ColoredBox(color: AppColors.surfaceHigh),
      errorWidget: (_, _, _) => fallback,
    );
  }
}
