import 'dart:io';
import 'package:flutter/material.dart';
import '../../domain/entities/download_item.dart';
import '../pages/video_player_screen.dart';
import '../providers/downloads_provider.dart';

/// Plays a finished download from its file. Returns false (after telling the
/// user) when the file is no longer on disk.
Future<bool> playDownloadedFile(BuildContext context, DownloadsProvider provider, DownloadItem item) async {
  final path = item.filePath;
  if (path == null || !await File(path).exists()) {
    await provider.refresh();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('El fichero descargado ya no está en el disco.')),
      );
    }
    return false;
  }
  if (!context.mounted) return false;
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => VideoPlayerScreen(
        url: path,
        title: item.episodeTitle,
        // Same id as when streaming, so the watched position is shared.
        episodeId: item.id,
        source: item.source,
      ),
    ),
  );
  return true;
}

/// Asks before deleting the file of a download, then deletes it.
Future<void> confirmDeleteDownload(BuildContext context, DownloadsProvider provider, DownloadItem item) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Borrar descarga'),
      content: Text('Se borrará del disco el fichero de "${item.episodeTitle}".'),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancelar'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
          child: const Text('Borrar'),
        ),
      ],
    ),
  );
  if (confirmed == true) await provider.deleteDownload(item.id);
}

String formatFileSize(int bytes) {
  if (bytes >= 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  if (bytes >= 1024 * 1024) return '${(bytes / (1024 * 1024)).round()} MB';
  return '${(bytes / 1024).round()} KB';
}
