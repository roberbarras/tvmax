import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/presentation/theme/app_theme.dart';
import '../../../../core/presentation/widgets/adaptive_sheet.dart';
import '../../../../core/providers/navigation_provider.dart';
import '../../../../core/utils/constants.dart';
import '../../../../core/utils/external_link.dart';
import '../../../../core/utils/m3u8_parser.dart';
import '../../../player/domain/entities/download_item.dart';
import '../../../player/presentation/pages/video_player_screen.dart';
import '../../../player/presentation/providers/downloads_provider.dart';
import '../../../player/presentation/widgets/download_actions.dart';
import '../../../programs/domain/entities/program.dart';
import '../../domain/entities/episode.dart';
import '../providers/episodes_provider.dart';

enum _Action { play, playOnline, download, cancelDownload, deleteDownload }

/// What can be done with an episode of [program]: watch, download, delete.
class EpisodeActions {
  final Program program;

  const EpisodeActions(this.program);

  /// Shows the details of the episode and does what the user chooses.
  Future<void> open(BuildContext context, Episode episode) async {
    final downloads = context.read<DownloadsProvider>();
    final availability = context.read<EpisodesProvider>().availabilityOf(episode);
    final download = downloads.downloadFor(episode.id);
    if (!downloads.isDownloaded(episode.id)) {
      if (availability == EpisodeAvailability.drmProtected) return _explainDrm(context, episode);
      if (episode.isWatchedOutside) return _explainPremium(context, episode);
    }

    final action = await showAdaptiveSheet<_Action>(
      context,
      builder: (context) => _EpisodeDetails(
        episode: episode,
        downloaded: downloads.isDownloaded(episode.id),
        downloading: download?.isActive ?? false,
        resumable: download?.canRetry ?? false,
      ),
    );
    if (action == null || !context.mounted) return;

    switch (action) {
      case _Action.play:
        await _play(context, episode);
      case _Action.playOnline:
        await _play(context, episode, online: true);
      case _Action.download:
        download != null && download.canRetry
            ? await _resumeDownload(context, downloads, download)
            : await _download(context, episode);
      case _Action.cancelDownload:
        await downloads.cancelDownload(episode.id);
      case _Action.deleteDownload:
        await confirmDeleteDownload(context, downloads, download!);
    }
  }

  /// Plays the downloaded file when there is one, otherwise (or with [online])
  /// streams the episode.
  Future<void> _play(BuildContext context, Episode episode, {bool online = false}) async {
    final downloads = context.read<DownloadsProvider>();
    final download = downloads.downloadFor(episode.id);
    if (!online && download != null && downloads.isDownloaded(episode.id)) {
      if (await playDownloadedFile(context, downloads, download)) return;
      // The file was deleted meanwhile: stream it instead.
    }
    if (!context.mounted) return;

    final episodes = context.read<EpisodesProvider>();
    final url = await _whileLoading(context, () => episodes.fetchStreamingUrl(episode));
    if (!context.mounted) return;
    if (url == null) return _explainFailure(context, episode, episodes.playbackFailure);
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => VideoPlayerScreen(url: url, title: episode.title, episodeId: episode.id, source: episode.source),
      ),
    );
  }

  Future<void> _download(BuildContext context, Episode episode) async {
    final episodes = context.read<EpisodesProvider>();
    final downloads = context.read<DownloadsProvider>();
    final found = await _whileLoading(context, () async {
      final url = await episodes.fetchStreamingUrl(episode);
      if (url == null) return null;
      final qualities =
          await M3u8QualityParser.getQualities(url, headers: AppConstants.publicHeadersFor(episode.source));
      return (url: url, qualities: qualities);
    });
    if (!context.mounted) return;
    if (found == null) return _explainFailure(context, episode, episodes.playbackFailure);

    VideoQuality? quality;
    if (found.qualities.isNotEmpty) {
      quality = await showOptions<VideoQuality>(
        context,
        title: 'Calidad de la descarga',
        options: found.qualities,
        labelOf: (q) => '${q.height}p',
        detailOf: (q) => '${q.description} · unos ${formatFileSize(q.sizeFor(const Duration(hours: 1)))} por hora',
      );
      if (quality == null || !context.mounted) return;
    }

    final label = quality?.label ?? 'Auto';
    await downloads.addDownload(DownloadItem(
      id: episode.id,
      title: '${program.title} - ${episode.title} [$label]',
      url: quality?.url ?? found.url,
      audioUrl: quality?.audioUrl,
      episodeTitle: episode.title,
      programId: program.id,
      programTitle: program.title,
      source: episode.source,
      imageUrl: episode.imageUrl ?? program.imageUrlHorizontal,
      quality: label,
    ));
    if (context.mounted) _confirmStarted(context, episode.title);
  }

  Future<void> _resumeDownload(BuildContext context, DownloadsProvider downloads, DownloadItem download) async {
    await downloads.retryDownload(download.id);
    if (context.mounted) _confirmStarted(context, download.episodeTitle);
  }

  void _confirmStarted(BuildContext context, String title) {
    final navigation = context.read<NavigationProvider>();
    final navigator = Navigator.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Descargando «$title»', maxLines: 2, overflow: TextOverflow.ellipsis),
        duration: const Duration(seconds: 4),
        persist: false, // with a button they stay forever by default
        action: SnackBarAction(
          label: 'Ver descargas',
          onPressed: () {
            navigation.setTab(AppTab.downloads);
            navigator.popUntil((route) => route.isFirst);
          },
        ),
      ));
  }

  /// Runs [task] behind a spinner, which also prevents a second tap.
  Future<T> _whileLoading<T>(BuildContext context, Future<T> Function() task) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final spinner = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(canPop: false, child: Center(child: CircularProgressIndicator())),
    );
    navigator.push(spinner);
    try {
      return await task();
    } finally {
      if (spinner.isActive) navigator.removeRoute(spinner);
    }
  }

  void _explainFailure(BuildContext context, Episode episode, Failure? failure) {
    if (failure is DrmProtectedFailure) {
      _explainDrm(context, episode);
    } else if (failure is PremiumContentFailure) {
      _explainPremium(context, episode);
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure?.message ?? 'No se pudo abrir el vídeo')));
    }
  }

  /// Offers to watch [episode] where its provider has it, and says [why] it
  /// isn't here.
  Future<void> _offerOutside(BuildContext context, Episode episode, {required String why}) async {
    final messenger = ScaffoldMessenger.of(context);
    final open = await showAdaptiveSheet<bool>(
      context,
      builder: (context) => _OutsideEpisodeDetails(episode: episode, why: why),
    );
    if (open != true || await openExternally(episode.webUrl!)) return;
    messenger.showSnackBar(SnackBar(
      content: Text('No hay ninguna app para abrirlo. Búscalo en ${Uri.parse(episode.webUrl!).host}'),
      duration: const Duration(seconds: 6),
    ));
  }

  // TVMax never plays or works around DRM: the episode is listed but skipped.
  Future<void> _explainDrm(BuildContext context, Episode episode) {
    if (episode.webUrl != null) {
      return _offerOutside(context, episode, why: 'Está protegido con DRM: no se puede ver ni descargar en TVMax.');
    }
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Contenido protegido'),
        content: const Text('Este vídeo está protegido con DRM y no está disponible en TVMax.\n\n'
            'Prueba con otro episodio.'),
        actions: [
          TextButton(autofocus: true, onPressed: () => Navigator.pop(context), child: const Text('Entendido')),
        ],
      ),
    );
  }

  Future<void> _explainPremium(BuildContext context, Episode episode) async {
    if (episode.webUrl != null) {
      return _offerOutside(context, episode, why: 'Necesita una suscripción a ${episode.source.label} Infinity.');
    }
    final navigation = context.read<NavigationProvider>();
    final navigator = Navigator.of(context);
    final goToSettings = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Contenido premium'),
        content: const Text('Este episodio necesita una suscripción de Atresplayer, o la cookie guardada ha caducado.\n\n'
            'Puedes actualizar la cookie en Ajustes, o probar con los últimos episodios, que suelen ser gratuitos.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Ir a Ajustes')),
          TextButton(autofocus: true, onPressed: () => Navigator.pop(context), child: const Text('Entendido')),
        ],
      ),
    );
    if (goToSettings != true) return;
    navigation.setTab(AppTab.settings);
    navigator.popUntil((route) => route.isFirst);
  }
}

class _EpisodeTitle extends StatelessWidget {
  final Episode episode;

  const _EpisodeTitle(this.episode);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(episode.title, style: theme.textTheme.titleLarge),
        if (episode.duration case final duration? when duration.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(duration, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ],
    );
  }
}

/// An episode that can only be watched at its provider's.
class _OutsideEpisodeDetails extends StatelessWidget {
  final Episode episode;
  final String why;

  const _OutsideEpisodeDetails({required this.episode, required this.why});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _EpisodeTitle(episode),
          if (episode.description.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(episode.description, style: muted),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Icon(Icons.info_outline, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(child: Text(why)),
            ],
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            autofocus: true,
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.open_in_new),
            label: Text('Abrir en ${episode.source.label}'),
          ),
        ],
      ),
    );
  }
}

class _EpisodeDetails extends StatelessWidget {
  final Episode episode;
  final bool downloaded;
  final bool downloading;
  final bool resumable;

  const _EpisodeDetails({
    required this.episode,
    required this.downloaded,
    required this.downloading,
    required this.resumable,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    void choose(_Action action) => Navigator.pop(context, action);

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _EpisodeTitle(episode),
          if (episode.description.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              episode.description,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
          if (downloaded) ...[
            const SizedBox(height: 16),
            const Row(
              children: [
                Icon(Icons.download_done, color: AppColors.downloaded),
                SizedBox(width: 8),
                Expanded(child: Text('Descargado: se reproducirá desde el dispositivo.')),
              ],
            ),
          ],
          const SizedBox(height: 20),
          FilledButton.icon(
            autofocus: true,
            onPressed: () => choose(_Action.play),
            icon: const Icon(Icons.play_arrow),
            label: const Text('Ver ahora'),
          ),
          const SizedBox(height: 8),
          if (downloaded) ...[
            OutlinedButton.icon(
              onPressed: () => choose(_Action.playOnline),
              icon: const Icon(Icons.wifi),
              label: const Text('Ver online'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => choose(_Action.deleteDownload),
              style: OutlinedButton.styleFrom(foregroundColor: theme.colorScheme.error),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Borrar descarga'),
            ),
          ] else if (downloading)
            OutlinedButton.icon(
              onPressed: () => choose(_Action.cancelDownload),
              icon: const Icon(Icons.close),
              label: const Text('Cancelar descarga'),
            )
          else
            OutlinedButton.icon(
              onPressed: () => choose(_Action.download),
              icon: const Icon(Icons.download),
              label: Text(resumable ? 'Reanudar descarga' : 'Descargar'),
            ),
        ],
      ),
    );
  }
}
