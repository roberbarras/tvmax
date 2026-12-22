import 'dart:io';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../../../../core/utils/device_utils.dart';
import '../../../../core/utils/logger_service.dart';

/// System notifications of the downloads.
///
/// On Android the progress one belongs to a foreground service: without it the
/// system freezes the app shortly after leaving it, and the download with it.
class DownloadNotifications {
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;
  bool _running = false;
  DateTime _updatedAt = DateTime(0);

  static const _progressId = 1;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  /// On the first download, so the permission is asked when it makes sense.
  Future<void> _init() => _ready ??= () async {
        const darwin = DarwinInitializationSettings();
        await _plugin.initialize(
          settings: InitializationSettings(
            android: const AndroidInitializationSettings('@drawable/ic_stat_tvmax'),
            linux: LinuxInitializationSettings(
              defaultActionName: 'Abrir',
              defaultIcon: AssetsLinuxIcon('icons/app_icon.png'),
            ),
            iOS: darwin,
            macOS: darwin,
            windows: const WindowsInitializationSettings(
              appName: 'TVMax',
              appUserModelId: 'org.player.tvmax',
              guid: 'b0f4c3a5-6f0e-4b7a-9d55-3f1f6a1c7e21',
            ),
          ),
        );
        if (Platform.isAndroid) await _android?.requestNotificationsPermission();
      }();

  /// Shows how the downloads are going, or takes it away when [active] is 0.
  Future<void> update({required int active, required String title, double? fraction}) async {
    if (!Platform.isAndroid) return;
    if (active == 0) {
      if (!_running) return;
      _running = false;
      await _guard(() async {
        await DeviceUtils.setKeepAwake(false);
        await _android?.stopForegroundService();
      });
      return;
    }

    // Android drops notifications updated more than a few times per second.
    final now = DateTime.now();
    if (_running && now.difference(_updatedAt) < const Duration(seconds: 1)) return;
    _updatedAt = now;

    final percent = fraction == null ? null : (fraction * 100).round();
    final heading = active == 1 ? 'Descargando' : 'Descargando $active vídeos';
    final details = AndroidNotificationDetails(
      'downloads_progress',
      'Progreso de descargas',
      channelDescription: 'Se muestra mientras hay descargas en marcha',
      importance: Importance.low,
      priority: Priority.low,
      ongoing: true,
      onlyAlertOnce: true,
      showProgress: true,
      maxProgress: 100,
      progress: percent ?? 0,
      indeterminate: percent == null,
    );
    final starting = !_running;
    _running = true;
    await _guard(() async {
      if (starting) {
        await _init();
        if (!_running) return; // Finished while asking for the permission.
        await DeviceUtils.setKeepAwake(true);
        await _android?.startForegroundService(
          id: _progressId,
          title: heading,
          body: title,
          notificationDetails: details,
          startType: AndroidServiceStartType.startNotSticky,
          foregroundServiceTypes: {AndroidServiceForegroundType.foregroundServiceTypeDataSync},
        );
      } else {
        await _plugin.show(
          id: _progressId,
          title: heading,
          body: percent == null ? title : '$percent % · $title',
          notificationDetails: NotificationDetails(android: details),
        );
      }
    });
  }

  /// Tells that a download finished or failed.
  Future<void> showResult(String episodeId, String title, String body) => _guard(() async {
        await _init();
        await _plugin.show(
          // Positive, and never the one of the progress notification.
          id: 2 + (episodeId.hashCode & 0x3fffffff),
          title: title,
          body: body,
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              'downloads_channel',
              'Descargas',
              channelDescription: 'Notificaciones de estado de descargas',
              importance: Importance.high,
              priority: Priority.high,
            ),
          ),
        );
      });

  /// Notifications are a courtesy: failing to show one never stops a download.
  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      LoggerService().warning('[Notifications] $e');
    }
  }
}
