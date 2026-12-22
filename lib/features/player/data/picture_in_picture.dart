import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../../core/utils/device_utils.dart';
import '../../../core/utils/logger_service.dart';

/// A button of the floating window.
enum PipAction { play, pause, rewind, forward }

/// Floating window for the video while another app is used. Only Android phones
/// and tablets have it. The other half is PictureInPicture.kt.
///
/// One per player: [dispose] it with the player, or leaving the app from any
/// other screen would open the window too.
class PictureInPicture {
  static const _channel = MethodChannel('tvmax/pip');

  static Future<bool>? _supported;

  static Future<bool> isSupported() => _supported ??= _askSupport();

  @visibleForTesting
  static void forgetSupport() => _supported = null;

  static Future<bool> _askSupport() async {
    if (defaultTargetPlatform != TargetPlatform.android || await DeviceUtils.isAndroidTv()) return false;
    return await _call<bool>('isSupported') ?? false;
  }

  /// Whether the app is now in the window.
  final active = ValueNotifier(false);

  PictureInPicture({required void Function(PipAction action) onAction}) {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'changed':
          active.value = call.arguments == true;
          LoggerService().debug('[Player] Ventana flotante: ${active.value}');
        case 'action':
          final action = PipAction.values.asNameMap()[call.arguments];
          if (action != null) onAction(action);
      }
    });
  }

  /// Tells the system what the window would show. With [auto] it opens by
  /// itself when the user leaves the app while playing.
  Future<void> update({
    required bool auto,
    required bool playing,
    required bool canSeek,
    int? width,
    int? height,
  }) =>
      _call<void>('update', {
        'auto': auto,
        'playing': playing,
        'canSeek': canSeek,
        'width': width,
        'height': height,
      });

  /// False if the user doesn't allow it in the system settings.
  Future<bool> enter() async => await _call<bool>('enter') ?? false;

  /// Closes the window, and leaves the app in the background.
  Future<void> close() => _call<void>('close');

  void dispose() {
    _channel.setMethodCallHandler(null);
    update(auto: false, playing: false, canSeek: false);
    active.dispose();
  }

  static Future<T?> _call<T>(String method, [Object? arguments]) async {
    if (defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } catch (e) {
      LoggerService().warning('[Player] Ventana flotante, $method falló: $e');
      return null;
    }
  }
}
