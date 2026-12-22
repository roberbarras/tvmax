import 'dart:convert';
import 'dart:io';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/utils/logger_service.dart';
import '../../player/domain/entities/download_item.dart';
import '../presentation/providers/settings_provider.dart';

/// Builds the report the user can save or send when something fails: the
/// device, the settings, the downloads and the log. No personal data in it (see
/// [LoggerService.redact]).
class DiagnosticsService {
  /// Linux has no system dialog to send files to other apps.
  static bool get canShare => !Platform.isLinux;

  Future<String> version() async {
    final info = await PackageInfo.fromPlatform();
    return '${info.version} (${info.buildNumber})';
  }

  Future<String> buildReport({required SettingsProvider settings, required List<DownloadItem> downloads}) async {
    final report = StringBuffer()
      ..writeln('TVMax ${await version()}')
      ..writeln('Fecha: ${DateTime.now().toIso8601String()}')
      ..writeln('Sistema: ${await _system()}')
      ..writeln('Proveedores: ${settings.enabledSources.map((s) => s.label).join(', ')}')
      ..writeln('Cookie de Atresplayer: ${settings.cookie.isEmpty ? 'no' : 'sí'}')
      ..writeln('Calidad: ${settings.defaultQuality}. Subtítulos: ${settings.defaultSubtitleLanguage}')
      ..writeln('Carpeta de descargas: ${settings.downloadPath}')
      ..writeln('\n=== Descargas (${downloads.length}) ===');
    for (final item in downloads) {
      report.writeln('- [${item.status.name}] ${item.title} · ${item.source.label} ${item.id}'
          '${item.error == null ? '' : ' · ${item.error}'}');
    }
    final log = await LoggerService().read();
    report
      ..writeln('\n=== Registro ===')
      ..write(log.trim().isEmpty ? '(vacío)' : log);
    return LoggerService.redact(report.toString());
  }

  Future<String> _system() async {
    final os = '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';
    if (!Platform.isAndroid) return os;
    final info = await DeviceInfoPlugin().androidInfo;
    final tv = info.systemFeatures.contains('android.software.leanback');
    return 'Android ${info.version.release} (API ${info.version.sdkInt}), ${info.manufacturer} ${info.model}'
        '${tv ? ', TV' : ''}, ${info.supportedAbis.firstOrNull ?? '¿ABI?'}';
  }

  static String _fileName() {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'tvmax-registro-${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}.txt';
  }

  /// Asks where to save the report. Returns a description of the place, or null
  /// if the user cancelled.
  Future<String?> save(String report) async {
    final name = _fileName();
    final bytes = utf8.encode(report);
    try {
      final uri = await FilePicker.saveFile(fileName: name, bytes: bytes, mimeType: 'text/plain');
      if (uri == null) return null;
      return uri.isScheme('file') ? uri.toFilePath() : name;
    } catch (e) {
      // Many Android TVs have no file dialog: leave it in a fixed folder.
      LoggerService().warning('[Diagnostics] Sin diálogo para guardar: $e');
      return _saveWithoutDialog(name, bytes);
    }
  }

  Future<String> _saveWithoutDialog(String name, List<int> bytes) async {
    final folders = [
      if (Platform.isAndroid) '/storage/emulated/0/Download' else (await getDownloadsDirectory())?.path,
      if (Platform.isAndroid) (await getExternalStorageDirectory())?.path,
      (await getApplicationDocumentsDirectory()).path,
    ].nonNulls;
    FileSystemException? failure;
    for (final folder in folders) {
      try {
        return (await File(p.join(folder, name)).writeAsBytes(bytes)).path;
      } on FileSystemException catch (e) {
        failure = e;
      }
    }
    throw failure!;
  }

  /// Opens the system dialog to send the report through another app.
  /// [origin] is where the dialog points at on iPad and macOS.
  Future<void> share(String report, {Rect? origin}) async {
    final file = File(p.join((await getTemporaryDirectory()).path, _fileName()));
    await file.writeAsString(report);
    await SharePlus.instance.share(ShareParams(
      files: [XFile(file.path, mimeType: 'text/plain')],
      subject: 'Registro de TVMax',
      sharePositionOrigin: origin,
    ));
  }
}
