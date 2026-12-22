import 'package:cached_network_image/cached_network_image.dart' hide DownloadProgress;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../../core/presentation/layout.dart';
import '../../../../core/presentation/theme/app_theme.dart';
import '../../../../core/presentation/widgets/adaptive_sheet.dart';
import '../../../../core/presentation/widgets/status_view.dart';
import '../../../../core/presentation/widgets/tv_focus_wrapper.dart';
import '../../domain/entities/download_item.dart';
import '../../domain/entities/download_task.dart';
import '../providers/downloads_provider.dart';
import '../widgets/download_actions.dart';

class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DownloadsProvider>();
    final pending = provider.downloads.where((d) => d.isActive || d.canRetry).toList();
    final finished = provider.downloads.where((d) => !d.isActive && !d.canRetry).toList();
    final stopped = pending.where((d) => d.canRetry).toList();
    final size = finished.fold(0, (sum, d) => sum + (d.fileSize ?? 0));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Descargas'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), tooltip: 'Comprobar ficheros', onPressed: provider.refresh),
          const SizedBox(width: 8),
        ],
      ),
      body: provider.downloads.isEmpty
          ? const StatusView(
              icon: Icons.download_outlined,
              title: 'No hay descargas',
              message: 'Abre un episodio y elige «Descargar» para verlo sin conexión.',
            )
          : ContentWidth(
              maxWidth: 960,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  if (pending.isNotEmpty) ...[
                    _Header(
                      'En curso',
                      trailing: stopped.length < 2
                          ? null
                          : TextButton.icon(
                              onPressed: () {
                                for (final item in stopped.reversed) {
                                  provider.retryDownload(item.id);
                                }
                              },
                              icon: const Icon(Icons.play_arrow),
                              label: const Text('Reanudar todo'),
                            ),
                    ),
                    for (final item in pending) _DownloadCard(item, autofocus: item == pending.first),
                  ],
                  if (finished.isNotEmpty) ...[
                    _Header('En el dispositivo', trailing: size > 0 ? Text(formatFileSize(size)) : null),
                    for (final item in finished)
                      _DownloadCard(item, autofocus: pending.isEmpty && item == finished.first),
                  ],
                ],
              ),
            ),
    );
  }
}

class _Header extends StatelessWidget {
  final String title;
  final Widget? trailing;

  const _Header(this.title, {this.trailing});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
      // Goes to a second line when both don't fit.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [Text(title, style: theme.titleMedium), ?trailing],
      ),
    );
  }
}

class _DownloadCard extends StatelessWidget {
  final DownloadItem item;
  final bool autofocus;

  _DownloadCard(this.item, {required this.autofocus}) : super(key: ValueKey(item.id));

  @override
  Widget build(BuildContext context) {
    final provider = context.read<DownloadsProvider>();
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TvFocusWrapper(
        autofocus: autofocus,
        scaleFactor: 1.01,
        onTap: () => _onTap(context, provider),
        onLongPress: () => _showOptions(context, provider),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(width: 104, height: 60, child: _thumbnail()),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.episodeTitle,
                          maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                      if (item.programTitle != null)
                        Text(item.programTitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
                      const SizedBox(height: 4),
                      if (item.status == DownloadStatus.downloading)
                        ValueListenableBuilder(
                          valueListenable: provider.progressOf(item.id),
                          builder: (_, progress, _) => _Progress(progress, muted),
                        )
                      else
                        Text(_statusText(item), style: muted?.copyWith(color: _statusColor(item.status))),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                // On TV the D-pad stays on the row: OK and long press open the actions.
                ExcludeFocus(child: _button(context, provider)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _onTap(BuildContext context, DownloadsProvider provider) {
    switch (item.status) {
      case DownloadStatus.completed:
        playDownloadedFile(context, provider, item);
      case DownloadStatus.failed:
      case DownloadStatus.interrupted:
        provider.retryDownload(item.id);
      case DownloadStatus.missing:
      case DownloadStatus.queued:
      case DownloadStatus.downloading:
        _showOptions(context, provider);
    }
  }

  /// Every action for an entry; on TV this is the way to reach "Borrar".
  void _showOptions(BuildContext context, DownloadsProvider provider) {
    final actions = <(String, IconData, VoidCallback)>[
      if (item.status == DownloadStatus.completed)
        ('Reproducir', Icons.play_arrow, () => playDownloadedFile(context, provider, item)),
      if (item.canRetry) ('Reanudar', Icons.play_arrow, () => provider.retryDownload(item.id)),
      if (item.isActive) ('Cancelar descarga', Icons.close, () => provider.cancelDownload(item.id)),
      if (item.status == DownloadStatus.missing)
        ('Quitar de la lista', Icons.playlist_remove, () => provider.removeFromList(item.id)),
      if (item.status == DownloadStatus.completed || item.canRetry)
        ('Borrar', Icons.delete_outline, () => confirmDeleteDownload(context, provider, item)),
    ];

    showAdaptiveSheet<void>(
      context,
      maxWidth: 460,
      builder: (sheet) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 16, 8, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(item.episodeTitle, style: Theme.of(sheet).textTheme.titleMedium),
              subtitle: Text([_statusText(item), if (item.filePath != null) item.filePath!].join('\n')),
            ),
            for (final (index, (label, icon, action)) in actions.indexed)
              ListTile(
                autofocus: index == 0,
                leading: Icon(icon),
                title: Text(label),
                onTap: () {
                  Navigator.pop(sheet);
                  action();
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _thumbnail() {
    const fallback = ColoredBox(color: AppColors.surfaceHigh, child: Icon(Icons.movie_outlined, color: Colors.white38));
    final image = item.imageUrl;
    if (image == null || image.isEmpty) return fallback;
    return CachedNetworkImage(
      imageUrl: image,
      fit: BoxFit.cover,
      memCacheWidth: 300,
      placeholder: (_, _) => const ColoredBox(color: AppColors.surfaceHigh),
      errorWidget: (_, _, _) => fallback,
    );
  }

  Widget _button(BuildContext context, DownloadsProvider provider) => switch (item.status) {
        DownloadStatus.queued || DownloadStatus.downloading => IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Cancelar',
            onPressed: () => provider.cancelDownload(item.id),
          ),
        DownloadStatus.failed || DownloadStatus.interrupted => IconButton(
            icon: const Icon(Icons.play_arrow, color: AppColors.accent),
            tooltip: 'Reanudar',
            onPressed: () => provider.retryDownload(item.id),
          ),
        DownloadStatus.completed => IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Borrar',
            onPressed: () => confirmDeleteDownload(context, provider, item),
          ),
        DownloadStatus.missing => IconButton(
            icon: const Icon(Icons.playlist_remove),
            tooltip: 'Quitar de la lista',
            onPressed: () => provider.removeFromList(item.id),
          ),
      };

  static Color? _statusColor(DownloadStatus status) => switch (status) {
        DownloadStatus.missing || DownloadStatus.failed => const Color(0xFFFF8A80),
        DownloadStatus.interrupted => AppColors.accent,
        _ => null,
      };

  static String _statusText(DownloadItem item) => switch (item.status) {
        DownloadStatus.queued => 'En cola',
        DownloadStatus.downloading => 'Descargando',
        DownloadStatus.completed => [
            DateFormat('dd/MM/yyyy').format(item.completedAt ?? item.createdAt),
            if (item.fileSize != null) formatFileSize(item.fileSize!),
            if (item.quality != 'Auto') '${item.quality.split('x').last}p',
          ].join(' · '),
        DownloadStatus.failed => item.error ?? 'Error al descargar',
        DownloadStatus.interrupted => 'Se interrumpió al cerrar la app. Toca para continuar',
        DownloadStatus.missing => 'El fichero ya no está en el dispositivo',
      };
}

class _Progress extends StatelessWidget {
  final DownloadProgress progress;
  final TextStyle? style;

  const _Progress(this.progress, this.style);

  @override
  Widget build(BuildContext context) {
    final fraction = progress.fraction;
    final text = progress.finishing
        ? 'Preparando el vídeo…'
        : [
            if (fraction != null) '${(fraction * 100).floor()} %',
            if (progress.bytes > 0) formatFileSize(progress.bytes),
            if (progress.bytesPerSecond > 0) '${formatFileSize(progress.bytesPerSecond.round())}/s',
          ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(value: progress.finishing ? null : fraction, minHeight: 5),
        ),
        const SizedBox(height: 4),
        Text(text.isEmpty ? 'Conectando…' : text, style: style),
      ],
    );
  }
}
