import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import '../../../../core/error/failures.dart';
import '../../../../core/utils/constants.dart';
import '../../../../core/utils/logger_service.dart';
import '../../../../core/utils/m3u8_parser.dart';
import '../../../episodes/domain/entities/episode.dart';
import '../../../episodes/domain/usecases/get_streaming_url.dart';
import '../../../settings/presentation/providers/settings_provider.dart';
import '../../data/datasources/downloads_local_data_source.dart';
import '../../data/download/download_notifications.dart';
import '../../data/download_paths.dart';
import '../../domain/entities/download_item.dart';
import '../../domain/entities/download_task.dart';
import '../../domain/usecases/download_video.dart';

/// Downloads list and queue. The list is kept in the database so it survives
/// app restarts.
///
/// Finished downloads are checked against the disk ([refresh]): a deleted file
/// shows as [DownloadStatus.missing], and episodes whose file is there are
/// played from it instead of the network.
class DownloadsProvider extends ChangeNotifier with WidgetsBindingObserver {
  final DownloadVideo downloadVideo;
  final SettingsProvider settingsProvider;
  final DownloadsLocalDataSource store;

  /// Gets a fresh stream URL to continue a download (stored URLs expire).
  final GetStreamingUrl? getStreamingUrl;

  /// Null in tests.
  final DownloadNotifications? notifications;

  /// Wait before trying again a download the network cut.
  final Duration retryDelay;

  DownloadsProvider({
    required this.downloadVideo,
    required this.settingsProvider,
    required this.store,
    this.getStreamingUrl,
    this.notifications,
    this.retryDelay = const Duration(seconds: 10),
  }) {
    WidgetsBinding.instance.addObserver(this);
    ready = _load();
  }

  /// How many run at once; the rest wait in the queue.
  static const maxSimultaneous = 2;

  /// Attempts per download, each one resuming the previous one.
  static const maxAttempts = 5;

  /// Completes once the saved downloads have been loaded and checked on disk.
  late final Future<void> ready;

  /// Newest first.
  final List<DownloadItem> downloads = [];

  /// Downloads being run, by episode id.
  final Map<String, _Running> _running = {};

  final Map<String, ValueNotifier<DownloadProgress>> _progress = {};

  /// Media files in the download folder, by name without extension. Used to
  /// recognise files downloaded before the list was saved.
  Map<String, String> _folderFiles = {};

  bool _disposed = false;

  final _errorController = StreamController<String>.broadcast();

  /// Failed downloads, as text for the user.
  Stream<String> get errorStream => _errorController.stream;

  bool get hasActiveDownloads => downloads.any((d) => d.isActive);

  int get activeCount => downloads.where((d) => d.isActive).length;

  /// Progress of a running download. Apart from [notifyListeners] because it
  /// changes twice per second and most screens don't show it.
  ValueListenable<DownloadProgress> progressOf(String id) => _progressNotifier(id);

  ValueNotifier<DownloadProgress> _progressNotifier(String id) =>
      _progress.putIfAbsent(id, () => ValueNotifier(const DownloadProgress()));

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    for (final running in _running.values) {
      running.cancel.cancel();
    }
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

  Future<void> _load() async {
    try {
      for (final item in await store.getAll()) {
        // Still "downloading" in the database: the app was closed halfway.
        if (item.isActive) {
          item.status = DownloadStatus.interrupted;
          await store.save(item);
        }
        if (downloadFor(item.id) == null) downloads.add(item);
      }
      _sort();
      await downloadVideo.discardPartialsExcept({
        for (final d in downloads)
          if (d.status != DownloadStatus.completed) d.id,
      });
    } catch (e, stack) {
      LoggerService().error('[Downloads] No se pudo cargar la lista', e, stack);
    }
    await refresh();
  }

  /// Re-checks which finished downloads are still on disk.
  Future<void> refresh() async {
    for (final item in List.of(downloads)) {
      if (item.status != DownloadStatus.completed && item.status != DownloadStatus.missing) continue;
      final path = item.filePath;
      final stat = path == null ? null : await File(path).stat();
      final exists = stat != null && stat.type != FileSystemEntityType.notFound;
      item.status = exists ? DownloadStatus.completed : DownloadStatus.missing;
      item.fileSize = exists ? stat.size : null;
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
      LoggerService().warning('[Downloads] No se pudo leer la carpeta de descargas: $e');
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
    return _folderFiles.keys.any((name) => DownloadPaths.isFileOfProgram(name, programTitle));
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
    for (final MapEntry(key: path, value: candidates) in matches.entries) {
      // Programs repeat episode titles (a guest who comes back): the name
      // alone can't tell which episode the file is, so leave it alone.
      if (candidates.length != 1) continue;
      final episode = candidates.single;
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

  /// Adds [item] to the queue. Does nothing if it is already downloaded or on
  /// its way; replaces a failed, interrupted or deleted-from-disk entry.
  Future<void> addDownload(DownloadItem item) async {
    final previous = downloadFor(item.id);
    if (previous != null && (previous.isActive || previous.status == DownloadStatus.completed)) return;

    item.status = DownloadStatus.queued;
    downloads
      ..removeWhere((d) => d.id == item.id)
      ..insert(0, item);
    notifyListeners();
    // The app may have been closed while writing the file of that attempt.
    if (previous?.filePath case final leftover?) await DownloadPaths.deleteWithLeftovers(leftover);
    await _save(item);
    _startNext();
  }

  /// Continues a failed or interrupted download where it was.
  Future<void> retryDownload(String id) async {
    final item = downloadFor(id);
    if (item == null || !item.canRetry) return;
    item
      ..status = DownloadStatus.queued
      ..error = null
      ..needsFreshUrl = true;
    notifyListeners();
    await _save(item);
    _startNext();
  }

  /// Stops a download and removes it from the list.
  Future<void> cancelDownload(String id) async {
    final item = downloadFor(id);
    if (item == null || !item.isActive) return;
    final running = _running[id];
    if (running != null) {
      running.cancel.cancel();
      await running.finished.future;
    }
    await deleteDownload(id);
  }

  /// Deletes the file (if it is still there) and removes the entry.
  Future<void> deleteDownload(String id) async {
    final item = downloadFor(id);
    if (item == null) return;
    if (_running.containsKey(id)) return cancelDownload(id);
    final path = item.filePath;
    if (path != null) {
      await DownloadPaths.deleteWithLeftovers(path);
      _folderFiles.remove(p.basenameWithoutExtension(path));
    }
    await removeFromList(id);
  }

  /// Removes the entry and leaves the finished file alone, if there is one.
  Future<void> removeFromList(String id) async {
    downloads.removeWhere((d) => d.id == id);
    _progress.remove(id);
    notifyListeners();
    _updateNotification();
    await store.delete(id);
    await downloadVideo.discardPartial(id);
  }

  Future<void> _save(DownloadItem item) async {
    try {
      await store.save(item);
    } catch (e, stack) {
      LoggerService().error('[Downloads] No se pudo guardar ${item.id}', e, stack);
    }
  }

  // ---------------------------------------------------------------------------
  // Queue
  // ---------------------------------------------------------------------------

  void _startNext() {
    if (_disposed) return;
    // Oldest first: new downloads are inserted at the start of the list.
    for (final item in downloads.reversed.toList()) {
      if (_running.length >= maxSimultaneous) break;
      if (item.status == DownloadStatus.queued && !_running.containsKey(item.id)) _run(item);
    }
    _updateNotification();
  }

  Future<void> _run(DownloadItem item) async {
    final running = _running[item.id] = _Running();
    _progressNotifier(item.id).value = const DownloadProgress();
    item.status = DownloadStatus.downloading;
    notifyListeners();
    try {
      await _save(item);
      await _download(item, running.cancel);
    } catch (e, stack) {
      LoggerService().error('[Downloads] Error inesperado en ${item.id}', e, stack);
      await _fail(item, const DownloadFailure(DownloadFailureKind.other, 'No se pudo completar la descarga'));
    } finally {
      _running.remove(item.id);
      running.finished.complete();
      notifyListeners();
      _startNext();
    }
  }

  Future<void> _download(DownloadItem item, CancelToken cancel) async {
    final log = LoggerService();
    // A retried download keeps the name and folder it started with.
    if (item.filePath == null) await _chooseFile(item);
    await _save(item);
    log.log('[Downloads] Empieza "${item.title}" (${item.source.label}, ${item.quality}) en ${item.filePath}');

    for (var attempt = 1;; attempt++) {
      if (item.needsFreshUrl || item.url.isEmpty) await _refreshUrls(item);
      if (cancel.isCancelled) return;

      final result = await downloadVideo(
        DownloadRequest(
          id: item.id,
          url: item.url,
          audioUrl: item.audioUrl,
          fileName: p.basenameWithoutExtension(item.filePath!),
          directory: p.dirname(item.filePath!),
          headers: AppConstants.publicHeadersFor(item.source),
        ),
        cancel: cancel,
        onProgress: (progress) {
          if (_disposed) return;
          _progressNotifier(item.id).value = progress;
          _updateNotification();
        },
      );
      if (cancel.isCancelled) return; // Whoever cancelled cleans up.

      final failure = result.fold((failure) => failure, (_) => null);
      if (failure == null) return _finish(item, result.getOrElse(() => item.filePath!));

      log.warning('[Downloads] Intento $attempt de "${item.title}" fallido: ${failure.message} (${failure.detail})');
      if (!failure.isTransient || attempt >= maxAttempts) return _fail(item, failure);
      item.needsFreshUrl = true;
      await Future.any([Future<void>.delayed(retryDelay * attempt), cancel.whenCancelled]);
      if (cancel.isCancelled) return;
    }
  }

  Future<void> _finish(DownloadItem item, String path) async {
    item
      ..status = DownloadStatus.completed
      ..error = null
      ..filePath = path
      ..completedAt = DateTime.now()
      ..fileSize = await File(path).length();
    _folderFiles[p.basenameWithoutExtension(path)] = path;
    await _save(item);
    LoggerService().log('[Downloads] Terminada "${item.title}" (${item.fileSize} bytes)');
    unawaited(notifications?.showResult(item.id, 'Descarga completada', item.title));
  }

  Future<void> _fail(DownloadItem item, DownloadFailure failure) async {
    item
      ..status = DownloadStatus.failed
      ..error = failure.message;
    // So that retrying uses the folder the user has chosen in the meantime.
    if (failure.kind == DownloadFailureKind.folder) item.filePath = null;
    await _save(item);
    if (_disposed) return;
    _errorController.add('${item.episodeTitle}: ${failure.message}');
    unawaited(notifications?.showResult(item.id, 'Error de descarga', '${item.episodeTitle}: ${failure.message}'));
  }

  void _updateNotification() {
    final active = downloads.where((d) => d.isActive).toList();
    final fractions = [for (final d in active) _progress[d.id]?.value.fraction ?? 0.0];
    unawaited(notifications?.update(
      active: active.length,
      title: active.isEmpty ? '' : active.last.episodeTitle,
      fraction: fractions.isEmpty ? null : fractions.reduce((a, b) => a + b) / fractions.length,
    ));
  }

  /// New stream URLs in the same quality: the saved ones have a token that
  /// expires after a few hours. Keeps the saved URLs when that fails.
  Future<void> _refreshUrls(DownloadItem item) async {
    final resolver = getStreamingUrl;
    if (resolver == null) return;
    try {
      final result = await resolver(GetStreamingUrlParams(contentId: item.id, source: item.source));
      final master = result.fold((failure) {
        LoggerService().warning('[Downloads] Sin enlace nuevo para ${item.id}: ${failure.message}');
        return null;
      }, (url) => url);
      if (master == null) return;
      item.needsFreshUrl = false;
      final qualities = await M3u8QualityParser.getQualities(
        master,
        headers: AppConstants.publicHeadersFor(item.source),
      );
      if (item.quality == 'Auto' || qualities.isEmpty) {
        item
          ..url = master
          ..audioUrl = null;
        return;
      }
      final quality = qualities.firstWhere((q) => q.label == item.quality, orElse: () => qualities.first);
      item
        ..url = quality.url
        ..audioUrl = quality.audioUrl;
    } catch (e, stack) {
      LoggerService().error('[Downloads] No se pudo renovar el enlace de ${item.id}', e, stack);
    }
  }

  /// Sets where [item] is saved. Programs repeat episode titles (a guest who
  /// comes back), so a name another episode already uses gets the episode id.
  Future<void> _chooseFile(DownloadItem item) async {
    final dir = await DownloadPaths.directory(settingsProvider.downloadPath);
    final name = DownloadPaths.fileName(item.title);
    final onDisk = await DownloadPaths.findFile(dir, name) != null;
    // Nothing to wait for from here on: of two downloads that start together,
    // the second one has to see the name the first one took.
    final taken = onDisk ||
        downloads.any((d) => d.id != item.id && d.filePath != null && p.basenameWithoutExtension(d.filePath!) == name);
    item.filePath = p.join(dir, '${taken ? '$name ${DownloadPaths.fileName(item.id)}' : name}.mp4');
  }
}

class _Running {
  final cancel = CancelToken();
  final finished = Completer<void>();
}
