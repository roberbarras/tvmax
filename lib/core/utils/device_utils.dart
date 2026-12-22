import 'dart:io';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/services.dart';
import 'logger_service.dart';

class DeviceUtils {
  static bool? _isAndroidTv;

  /// Implemented in MainActivity.kt.
  static const _channel = MethodChannel('tvmax/device');

  /// True on Android TV (the leanback feature). Cached after the first call.
  static Future<bool> isAndroidTv() async {
    final cached = _isAndroidTv;
    if (cached != null) return cached;

    var tv = false;
    if (Platform.isAndroid) {
      try {
        final info = await DeviceInfoPlugin().androidInfo;
        tv = info.systemFeatures.contains('android.software.leanback');
      } catch (e) {
        LoggerService().warning('[Device] No se pudo detectar si es una TV: $e');
      }
    }
    return _isAndroidTv = tv;
  }

  /// Keeps the processor awake with the screen off while downloading (Android).
  static Future<void> setKeepAwake(bool on) => _invoke('setKeepAwake', on);

  /// Leaves the app without closing it, so downloads go on (Android).
  static Future<void> moveToBackground() => _invoke('moveToBackground');

  static Future<void> _invoke(String method, [Object? argument]) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>(method, argument);
    } catch (e) {
      LoggerService().warning('[Device] $method falló: $e');
    }
  }

  static Future<bool>? _lowEnd;

  /// Less than 2.5 GB of RAM, as many Android TV sticks.
  static Future<bool> isLowEnd() => _lowEnd ??= _hasLittleMemory();

  static Future<bool> _hasLittleMemory() async {
    if (!Platform.isAndroid && !Platform.isLinux) return false;
    try {
      final info = await File('/proc/meminfo').readAsString();
      final total = RegExp(r'MemTotal:\s+(\d+) kB').firstMatch(info);
      return total != null && int.parse(total[1]!) < 2500 * 1024;
    } catch (_) {
      return false;
    }
  }
}
