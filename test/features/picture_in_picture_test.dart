import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tvflix/features/player/data/picture_in_picture.dart';
import 'package:tvflix/features/player/presentation/widgets/player_overlays.dart';
import 'package:tvflix/features/settings/presentation/providers/settings_provider.dart';

const _channel = MethodChannel('tvmax/pip');

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late List<MethodCall> calls;
  late Object? Function(MethodCall call) android;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    PictureInPicture.forgetSupport();
    calls = [];
    android = (call) => call.method == 'isSupported' || call.method == 'enter' ? true : null;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return android(call);
    });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(_channel, null);
  });

  /// What MainActivity.kt sends.
  Future<void> fromAndroid(String method, Object? argument) => messenger.handlePlatformMessage(
      _channel.name, _channel.codec.encodeMethodCall(MethodCall(method, argument)), (_) {});

  test('follows the window and its buttons, and ignores unknown ones', () async {
    final actions = <PipAction>[];
    final pip = PictureInPicture(onAction: actions.add);
    await fromAndroid('changed', true);
    expect(pip.active.value, isTrue);
    for (final name in ['pause', 'rewind', 'something else', 'forward', 'play']) {
      await fromAndroid('action', name);
    }
    expect(actions, [PipAction.pause, PipAction.rewind, PipAction.forward, PipAction.play]);
    await fromAndroid('changed', false);
    expect(pip.active.value, isFalse);
    pip.dispose();
  });

  test('closing the player stops the window from opening by itself', () async {
    final pip = PictureInPicture(onAction: (_) {});
    await pip.update(auto: true, playing: true, canSeek: true, width: 1920, height: 1080);
    expect(calls.last.arguments, containsPair('auto', true));
    pip.dispose();
    await pumpEventQueue();
    expect(calls.last.method, 'update');
    expect(calls.last.arguments, containsPair('auto', false));
  });

  test('says so when the user does not allow it, or it fails', () async {
    final pip = PictureInPicture(onAction: (_) {});
    expect(await pip.enter(), isTrue);
    android = (_) => false;
    expect(await pip.enter(), isFalse);
    android = (_) => throw PlatformException(code: 'error');
    expect(await pip.enter(), isFalse);
    pip.dispose();
  });

  test('only Android has it', () async {
    expect(await PictureInPicture.isSupported(), isTrue);
    for (final platform in [TargetPlatform.linux, TargetPlatform.windows, TargetPlatform.macOS, TargetPlatform.iOS]) {
      debugDefaultTargetPlatformOverride = platform;
      PictureInPicture.forgetSupport();
      expect(await PictureInPicture.isSupported(), isFalse, reason: '$platform');
    }
  });

  test('the setting is automatic at first, and remembered', () async {
    SharedPreferences.setMockInitialValues({'download_path': '/tmp'});
    final preferences = await SharedPreferences.getInstance();
    Future<SettingsProvider> open() async {
      final settings = SettingsProvider(sharedPreferences: preferences);
      await settings.loadSettings();
      return settings;
    }

    final settings = await open();
    expect(settings.pipMode, PipMode.auto);
    await settings.setPipMode(PipMode.off);
    expect((await open()).pipMode, PipMode.off);
    await preferences.setString('pip_mode', 'from a newer version');
    expect((await open()).pipMode, PipMode.auto);
  });

  test('speeds are written as people read them', () {
    expect([0.5, 1.0, 1.25, 2.0].map(formatRate), ['0,5×', 'Normal', '1,25×', '2×']);
  });
}
