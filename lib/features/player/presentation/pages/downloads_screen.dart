import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../providers/downloads_provider.dart';
import '../../domain/entities/download_item.dart';
import '../widgets/download_actions.dart';

class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Descargas'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Comprobar ficheros',
            onPressed: () => context.read<DownloadsProvider>().refresh(),
          ),
        ],
      ),
      body: Consumer<DownloadsProvider>(
        builder: (context, provider, child) {
          if (provider.downloads.isEmpty) {
            return const Center(child: Text('No hay descargas.'));
          }

          return ListView.builder(
            itemCount: provider.downloads.length,
            itemBuilder: (context, index) {
              final item = provider.downloads[index];
              return ListTile(
                autofocus: index == 0,
                leading: _buildThumbnail(item),
                title: Text(item.episodeTitle, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  [
                    if (item.programTitle != null) item.programTitle!,
                    _getStatusText(item),
                  ].join('\n'),
                  style: TextStyle(color: _statusColor(item.status)),
                ),
                isThreeLine: item.programTitle != null,
                onTap: () => _onTap(context, item, provider),
                onLongPress: () => _showOptions(context, item, provider),
                trailing: _buildTrailing(context, item, provider),
              );
            },
          );
        },
      ),
    );
  }

  void _onTap(BuildContext context, DownloadItem item, DownloadsProvider provider) {
    switch (item.status) {
      case DownloadStatus.completed:
        playDownloadedFile(context, provider, item);
      case DownloadStatus.failed:
      case DownloadStatus.interrupted:
        provider.retryDownload(item.id);
      case DownloadStatus.missing:
      case DownloadStatus.queued:
      case DownloadStatus.downloading:
        _showOptions(context, item, provider);
    }
  }

  /// Every action for an entry; on TV this is the way to reach "Borrar".
  void _showOptions(BuildContext context, DownloadItem item, DownloadsProvider provider) {
    showDialog(
      context: context,
      builder: (dialogContext) {
        void run(VoidCallback action) {
          Navigator.pop(dialogContext);
          action();
        }

        return AlertDialog(
          title: Text(item.episodeTitle),
          content: Text(_getStatusText(item)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cerrar'),
            ),
            if (item.status == DownloadStatus.completed)
              ElevatedButton(
                autofocus: true,
                onPressed: () => run(() => playDownloadedFile(context, provider, item)),
                child: const Text('Reproducir'),
              ),
            if (item.canRetry)
              ElevatedButton(
                autofocus: true,
                onPressed: () => run(() => provider.retryDownload(item.id)),
                child: const Text('Reintentar'),
              ),
            if (item.isActive)
              TextButton(
                onPressed: () => run(() => provider.cancelDownload(item.id)),
                child: const Text('Cancelar descarga'),
              ),
            if (item.status == DownloadStatus.missing)
              ElevatedButton(
                autofocus: true,
                onPressed: () => run(() => provider.removeFromList(item.id)),
                child: const Text('Quitar de la lista'),
              ),
            if (item.status == DownloadStatus.completed || item.canRetry)
              TextButton(
                onPressed: () => run(() => confirmDeleteDownload(context, provider, item)),
                style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
                child: const Text('Borrar'),
              ),
          ],
        );
      },
    );
  }

  Widget _buildThumbnail(DownloadItem item) {
    final image = item.imageUrl;
    return SizedBox(
      width: 100,
      height: 56,
      child: image == null
          ? const Icon(Icons.movie)
          : CachedNetworkImage(
              imageUrl: image,
              fit: BoxFit.cover,
              memCacheWidth: 300,
              placeholder: (context, url) => Container(color: Colors.grey),
              errorWidget: (context, url, err) => const Icon(Icons.movie),
            ),
    );
  }

  Widget? _buildTrailing(BuildContext context, DownloadItem item, DownloadsProvider provider) {
    // ExcludeFocus: on TV the D-pad stays on the row and OK / long-press open the actions.
    switch (item.status) {
      case DownloadStatus.queued:
      case DownloadStatus.downloading:
        return ExcludeFocus(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: const Icon(Icons.close, color: Colors.red),
                tooltip: 'Cancelar',
                onPressed: () => provider.cancelDownload(item.id),
              ),
              const SizedBox(width: 8),
              const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ),
        );
      case DownloadStatus.failed:
      case DownloadStatus.interrupted:
        return ExcludeFocus(
          child: IconButton(
            icon: const Icon(Icons.refresh, color: Colors.orange),
            tooltip: 'Reintentar',
            onPressed: () => provider.retryDownload(item.id),
          ),
        );
      case DownloadStatus.completed:
        return ExcludeFocus(
          child: IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Borrar',
            onPressed: () => confirmDeleteDownload(context, provider, item),
          ),
        );
      case DownloadStatus.missing:
        return ExcludeFocus(
          child: IconButton(
            icon: const Icon(Icons.playlist_remove),
            tooltip: 'Quitar de la lista',
            onPressed: () => provider.removeFromList(item.id),
          ),
        );
    }
  }

  Color? _statusColor(DownloadStatus status) {
    switch (status) {
      case DownloadStatus.missing:
      case DownloadStatus.failed:
        return Colors.redAccent;
      case DownloadStatus.interrupted:
        return Colors.orange;
      default:
        return null;
    }
  }

  String _getStatusText(DownloadItem item) {
    switch (item.status) {
      case DownloadStatus.queued:
        return 'En cola...';
      case DownloadStatus.downloading:
        return 'Descargando...';
      case DownloadStatus.completed:
        final date = item.completedAt ?? item.createdAt;
        final size = item.fileSize;
        return [
          'Descargado el ${DateFormat('dd/MM/yyyy').format(date)}',
          if (size != null) formatFileSize(size),
        ].join(' · ');
      case DownloadStatus.failed:
        return 'Error al descargar';
      case DownloadStatus.interrupted:
        return 'Interrumpida al cerrar la app';
      case DownloadStatus.missing:
        return 'Borrado del disco';
    }
  }
}
