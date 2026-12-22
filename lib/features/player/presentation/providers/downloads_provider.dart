import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../../domain/usecases/download_video.dart';
import '../../domain/entities/download_item.dart';
import '../../data/download_paths.dart';
import '../../data/datasources/downloads_local_data_source.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:tvflix/core/utils/ffmpeg_shim.dart';
import '../../../../core/entities/content_source.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/utils/constants.dart';
import '../../../../core/utils/m3u8_parser.dart';
import '../../../episodes/domain/entities/episode.dart';
import '../../../episodes/domain/usecases/get_streaming_url.dart';

import '../../../settings/presentation/providers/settings_provider.dart';

/// Downloads list, kept in the database so it survives app restarts.
///
/// Finished downloads are checked against the disk ([refresh]): a deleted file
/// shows as [DownloadStatus.missing], and episodes whose file is there are
/// played from it instead of the network.
class DownloadsProvider extends ChangeNotifier with WidgetsBindingObserver {
  final DownloadVideo downloadVideoUseCase;
  final SettingsProvider settingsProvider;
  final DownloadsLocalDataSource store;
  /// Gets a fresh stream URL to retry an interrupted download (stored URLs expire).
  final GetStreamingUrl? getStreamingUrl;

  DownloadsProvider({
    required this.downloadVideoUseCase, 
    required this.settingsProvider,
    required this.store,
    this.getStreamingUrl,
    bool enableNotifications = true,
  }) : _notificationsEnabled = enableNotifications {
    if (enableNotifications) _initNotifications();
    WidgetsBinding.instance.addObserver(this);
    ready = load();
  }

  /// Completes once the saved downloads have been loaded and checked on disk.
  late final Future<void> ready;

  /// Newest first.
  List<DownloadItem> downloads = [];

  /// Media files in the download folder, by name without extension. Used to
  /// recognise files downloaded before the list was saved.
  Map<String, String> _folderFiles = {};

  bool _disposed = false;
  final bool _notificationsEnabled;

  // Stream for errors
  final _errorController = StreamController<String>.broadcast();
  Stream<String> get errorStream => _errorController.stream;

  final FlutterLocalNotificationsPlugin _notificationsPlugin = FlutterLocalNotificationsPlugin();

  Future<void> _initNotifications() async {
    try {
      // Android
      const androidSettings = AndroidInitializationSettings('@drawable/ic_stat_tvmax');
      
      // Linux
      final linuxSettings = LinuxInitializationSettings(
        defaultActionName: 'Open',
        defaultIcon: AssetsLinuxIcon('icons/app_icon.png'),
      );
      
      // macOS / iOS
      const darwinSettings = DarwinInitializationSettings();

      final settings = InitializationSettings(
        android: androidSettings,
        linux: linuxSettings,
        iOS: darwinSettings,
        macOS: darwinSettings,
      );
      
      await _notificationsPlugin.initialize(
         settings: settings,
         onDidReceiveNotificationResponse: (details) {
            // Handle click
         },
      );
      
      // Request permissions for Android 13+
      if (Platform.isAndroid) {
        await _notificationsPlugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
      }
    } catch (e) {
      print('Notification Init Error: $e');
    }
  }

  Future<void> _showNotification(int id, String title, String body) async {
    if (!_notificationsEnabled) return;
    const androidDetails = AndroidNotificationDetails(
      'downloads_channel',
      'Descargas',
      channelDescription: 'Notificaciones de estado de descargas',
      importance: Importance.high,
      priority: Priority.high,
    );
    const details = NotificationDetails(android: androidDetails);
    try {
      await _notificationsPlugin.show(id: id, title: title, body: body, notificationDetails: details);
    } catch (e) {
      print('Notification Error: $e');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _errorController.close();
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Files may have been deleted or moved while the app was in the background.
    if (state == AppLifecycleState.resumed) refresh();
  }

  // ---------------------------------------------------------------------------
  // Loading and checking the disk
  // ---------------------------------------------------------------------------

  Future<void> load() async {
    try {
      final saved = await store.getAll();
      for (final item in saved) {
        // Still "downloading" in the database: the app was closed halfway.
        if (item.isActive) {
          item.status = DownloadStatus.interrupted;
          await store.save(item);
        }
        if (!downloads.any((d) => d.id == item.id)) downloads.add(item);
      }
      _sort();
    } catch (e) {
      print('[Downloads] Could not load saved downloads: $e');
    }
    await refresh();
  }

  /// Re-checks which finished downloads are still on disk.
  Future<void> refresh() async {
    for (final item in downloads) {
      if (item.status == DownloadStatus.completed || item.status == DownloadStatus.missing) {
        final path = item.filePath;
        final exists = path != null && await File(path).exists();
        item.status = exists ? DownloadStatus.completed : DownloadStatus.missing;
        item.fileSize = exists ? await File(path).length() : null;
      }
    }
    _folderFiles = await _listFolder();
    notifyListeners();
  }

  Future<Map<String, String>> _listFolder() async {
    final files = <String, String>{};
    try {
      final dir = Directory(await DownloadPaths.directory(settingsProvider.downloadPath));
      if (!await dir.exists()) return files;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File && DownloadPaths.isMediaFile(entity.path)) {
          files[p.basenameWithoutExtension(entity.path)] = entity.path;
        }
      }
    } catch (e) {
      print('[Downloads] Could not list the download folder: $e');
    }
    return files;
  }

  void _sort() => downloads.sort((a, b) => b.createdAt.compareTo(a.createdAt));

  // ---------------------------------------------------------------------------
  // Queries used by the episode and program screens
  // ---------------------------------------------------------------------------

  DownloadItem? downloadFor(String episodeId) {
    for (final item in downloads) {
      if (item.id == episodeId) return item;
    }
    return null;
  }

  /// The downloaded file for this episode, if it is on disk.
  String? localFileFor(String episodeId) {
    final item = downloadFor(episodeId);
    return item?.status == DownloadStatus.completed ? item!.filePath : null;
  }

  bool isDownloaded(String episodeId) => localFileFor(episodeId) != null;

  bool isDownloading(String episodeId) => downloadFor(episodeId)?.isActive ?? false;

  /// True when at least one episode of the program is downloaded and on disk.
  bool programHasDownloads(String programId, String programTitle) {
    if (downloads.any((d) => d.programId == programId && d.status == DownloadStatus.completed)) {
      return true;
    }
    final prefix = DownloadPaths.programFilePrefix(programTitle);
    return prefix.isNotEmpty && _folderFiles.keys.any((name) => name.startsWith(prefix));
  }

  /// Adds to the list the episodes of this program whose file is in the
  /// download folder but have no entry yet (downloaded by an older version).
  Future<void> adoptExistingFiles({
    required String programId,
    required String programTitle,
    required List<Episode> episodes,
  }) async {
    await ready;
    // Files that already belong to a download are not up for grabs.
    final claimed = {for (final d in downloads) if (d.filePath != null) d.filePath!};
    final matches = <String, List<Episode>>{};
    for (final episode in episodes) {
      if (downloadFor(episode.id) != null) continue;
      final path = DownloadPaths.matchEpisodeFile(_folderFiles, programTitle, episode.title);
      if (path == null || claimed.contains(path)) continue;
      matches.putIfAbsent(path, () => []).add(episode);
    }
    var changed = false;
    for (final entry in matches.entries) {
      // Programs repeat episode titles (a guest who comes back): the name
      // alone can't tell which episode the file is, so leave it alone.
      if (entry.value.length != 1) continue;
      final episode = entry.value.single;
      final path = entry.key;
      final stat = await File(path).stat();
      final item = DownloadItem(
        id: episode.id,
        title: p.basenameWithoutExtension(path),
        url: '',
        episodeTitle: episode.title,
        programId: programId,
        programTitle: programTitle,
        source: episode.source,
        imageUrl: episode.imageUrl,
        quality: DownloadPaths.qualityFromFileName(path),
        createdAt: stat.modified,
        status: DownloadStatus.completed,
        progress: 1.0,
        filePath: path,
        completedAt: stat.modified,
      )..fileSize = stat.size;
      downloads.add(item);
      await store.save(item);
      changed = true;
    }
    if (changed) {
      _sort();
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  void addDownload(
    String id,
    String title,
    String url, {
    String? audioUrl,
    String? episodeTitle,
    String? programId,
    String? programTitle,
    ContentSource source = ContentSource.atresplayer,
    String? imageUrl,
    String quality = 'Auto',
  }) {
    final existing = downloadFor(id);
    if (existing != null && (existing.isActive || existing.status == DownloadStatus.completed)) {
      return; 
    }
    
    // Replace a failed, interrupted or deleted-from-disk entry
    downloads.removeWhere((d) => d.id == id);

    final item = DownloadItem(
      id: id,
      title: title,
      url: url,
      audioUrl: audioUrl,
      episodeTitle: episodeTitle,
      programId: programId,
      programTitle: programTitle,
      source: source,
      imageUrl: imageUrl,
      quality: quality,
      status: DownloadStatus.queued,
    );
    downloads.insert(0, item);
    notifyListeners();
    _replaceAndStart(existing, item);
  }

  Future<void> _replaceAndStart(DownloadItem? previous, DownloadItem item) async {
    // A failed or interrupted attempt leaves a partial file behind.
    final leftover = previous?.filePath;
    if (leftover != null && previous!.status != DownloadStatus.missing) {
      await DownloadPaths.deleteWithLeftovers(leftover);
    }
    await _startDownload(item);
  }

  Future<void> retryDownload(String id) async {
    final item = downloadFor(id);
    if (item == null || !item.canRetry) return;
    item.status = DownloadStatus.queued;
    notifyListeners();
    await _refreshUrls(item);
    _startDownload(item);
  }

  /// New stream URLs in the same quality: the saved ones have a token that
  /// expires after a few hours. Keeps the saved URLs when that fails.
  Future<void> _refreshUrls(DownloadItem item) async {
    final resolver = getStreamingUrl;
    if (resolver == null) return;
    try {
      final result = await resolver(GetStreamingUrlParams(contentId: item.id, source: item.source));
      final master = result.fold((_) => null, (url) => url);
      if (master == null) return;
      final qualities = await M3u8QualityParser.getQualities(
        master,
        headers: item.source == ContentSource.rtve ? AppConstants.rtveHeaders : null,
      );
      if (item.quality == 'Auto' || qualities.isEmpty) {
        item.url = master;
        item.audioUrl = null;
        return;
      }
      final quality = qualities.firstWhere((q) => q.label == item.quality, orElse: () => qualities.first);
      item.url = quality.url;
      item.audioUrl = quality.audioUrl;
    } catch (e) {
      print('[Downloads] Could not refresh the URL of ${item.id}: $e');
    }
  }

  Future<void> cancelDownload(String id) async {
    try {
      final item = downloads.firstWhere((d) => d.id == id);
      if (item.status == DownloadStatus.downloading && item.sessionId != null) {
         if (Platform.isAndroid || Platform.isIOS) {
            await FFmpegKit.cancel(item.sessionId!);
         } else {
            Process.killPid(item.sessionId!);
         }
         // The Exception('Cancelled') will be thrown in _startDownload and caught there.
      } else if (item.status == DownloadStatus.queued) {
         downloads.removeWhere((d) => d.id == id);
         await store.delete(id);
         notifyListeners();
      }
    } catch (e) {
      print('Error cancelling download: $e');
    }
  }

  /// Deletes the file (if it is still there) and removes the entry.
  Future<void> deleteDownload(String id) async {
    final item = downloadFor(id);
    if (item == null) return;
    if (item.isActive) await cancelDownload(id);
    final path = item.filePath ?? await _expectedPath(item);
    await DownloadPaths.deleteWithLeftovers(path);
    _folderFiles.remove(p.basenameWithoutExtension(path));
    await removeFromList(id);
  }

  /// Removes the entry and leaves the disk alone (for files already deleted).
  Future<void> removeFromList(String id) async {
    downloads.removeWhere((d) => d.id == id);
    await store.delete(id);
    notifyListeners();
  }

  Future<String> _expectedPath(DownloadItem item) async {
    final dir = await DownloadPaths.directory(settingsProvider.downloadPath);
    return p.join(dir, '${DownloadPaths.sanitize(item.title)}.mp4');
  }

  /// File name for a download. Programs repeat episode titles (a guest who
  /// comes back), so a name another episode already uses gets the episode id.
  /// A retried download keeps the name it started with.
  Future<String> _fileNameFor(DownloadItem item, String dir) async {
    final started = item.filePath;
    if (started != null) return p.basenameWithoutExtension(started);
    final name = DownloadPaths.sanitize(item.title);
    final takenByOther = downloads.any((d) =>
            d.id != item.id && d.filePath != null && p.basenameWithoutExtension(d.filePath!) == name) ||
        await DownloadPaths.findFile(dir, name) != null;
    return takenByOther ? '$name ${DownloadPaths.sanitize(item.id)}' : name;
  }

  Future<void> _save(DownloadItem item) async {
    try {
      await store.save(item);
    } catch (e) {
      print('[Downloads] Could not save ${item.id}: $e');
    }
  }

  Future<void> _startDownload(DownloadItem item) async {
    item.status = DownloadStatus.downloading;
    await _save(item);
    notifyListeners();

    try {
      // Get path from settings
      final customPath = settingsProvider.downloadPath;
      final dir = await DownloadPaths.directory(customPath);
      final fileName = await _fileNameFor(item, dir);
      // Known from the start, so cancelling or deleting finds the partial file.
      item.filePath = p.join(dir, '$fileName.mp4');
      await _save(item);
      
      // Use Case execution
      final result = await downloadVideoUseCase(DownloadVideoParams(
        url: item.url,
        audioUrl: item.audioUrl,
        fileName: fileName,
        customPath: customPath,
        onStart: (sessionId) {
           item.sessionId = sessionId;
        }
      ));
      
      await result.fold(
        (failure) async {
          // Handle Failure
          if (failure.message.contains('Cancelled')) {
             print('Download cancelled by user');
             downloads.removeWhere((d) => d.id == item.id);
             await store.delete(item.id);
             await DownloadPaths.deleteWithLeftovers(item.filePath ?? await _expectedPath(item));
          } else if (failure is DownloadStuckFailure) {
             print('Download stuck. Auto-retrying silently...');
             // Recursive silent retry
             Future.delayed(const Duration(seconds: 1), () {
                 _startDownload(item);
             });
          } else {
             item.status = DownloadStatus.failed;
             item.sessionId = null;
             await _save(item);
             print('Download failed: ${failure.message}');
             _errorController.add(failure.message);
             _showNotification(item.id.hashCode, 'Error de descarga', failure.message);
          }
        },
        (filePath) async {
          // Handle Success
          item.status = DownloadStatus.completed;
          item.progress = 1.0;
          item.sessionId = null;
          item.filePath = filePath;
          item.completedAt = DateTime.now();
          item.fileSize = await File(filePath).length();
          _folderFiles[p.basenameWithoutExtension(filePath)] = filePath;
          await _save(item);
          _showNotification(item.id.hashCode, 'Descarga completada', '"${item.title}" se ha descargado correctamente.');
        }
      );
    } catch (e) {
       // Catch unexpected errors not handled by Failure
       print('Unexpected Error: $e');
    }
    
    notifyListeners();
  }
}
