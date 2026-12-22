import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// The app's log: console in debug builds, and a file the user can export from
/// Ajustes > Diagnóstico to report a problem.
///
/// Everything goes through [redact] first, because the file is meant to be
/// shared: no cookies, no signed stream URLs, no user name in paths.
class LoggerService {
  static final LoggerService _instance = LoggerService._internal();
  factory LoggerService() => _instance;
  LoggerService._internal();

  /// Size at which the file is rotated. One previous file is kept, so the log
  /// never takes more than about twice this.
  static const maxFileBytes = 1024 * 1024;

  File? _file;
  int _size = 0;
  bool _enabled = true;

  /// Lines logged before [init] finished; written as soon as there is a file.
  final List<String> _pending = [];

  /// Writes are chained so lines never interleave or get out of order.
  Future<void> _writes = Future.value();

  /// Whether lines are saved to the file. The console is not affected.
  bool get enabled => _enabled;

  File? get _previousFile => _file == null ? null : File('${_file!.path}.1');

  /// [directory] is only passed by tests.
  Future<void> init({bool enabled = true, Directory? directory}) async {
    _enabled = enabled;
    try {
      final base = directory ?? await getApplicationSupportDirectory();
      final dir = Directory(p.join(base.path, 'logs'));
      await dir.create(recursive: true);
      final file = File(p.join(dir.path, 'tvmax.log'));
      _size = await file.exists() ? await file.length() : 0;
      _file = file;
      final pending = List.of(_pending);
      _pending.clear();
      if (_enabled) {
        _append('\n--- Sesión iniciada: ${DateTime.now().toIso8601String()} ---\n${pending.join()}');
      }
    } catch (e) {
      debugPrint('[Logger] Could not open the log file: $e');
    }
  }

  void setEnabled(bool value) {
    if (_enabled == value) return;
    if (!value) log('[Logger] Registro desactivado');
    _enabled = value;
    if (value) log('[Logger] Registro activado');
  }

  void debug(String message) => _log('DEBUG', message);
  void log(String message) => _log('INFO', message);
  void warning(String message) => _log('WARN', message);

  void error(String message, [Object? error, StackTrace? stack]) {
    final text = StringBuffer(message);
    if (error != null) text.write(': $error');
    if (stack != null) text.write('\n$stack');
    _log('ERROR', text.toString());
  }

  void _log(String level, String message) {
    final clean = redact(message);
    if (kDebugMode) debugPrint('[$level] $clean');
    if (!_enabled) return;
    final line = '[${DateTime.now().toIso8601String()}] [$level] $clean\n';
    if (_file == null) {
      if (_pending.length < 200) _pending.add(line);
    } else {
      _append(line);
    }
  }

  void _append(String text) {
    final file = _file;
    if (file == null) return;
    _writes = _writes.then((_) async {
      try {
        if (_size > maxFileBytes) {
          await file.rename(_previousFile!.path);
          _size = 0;
        }
        final before = _size;
        await file.writeAsString(text, mode: FileMode.append);
        _size = before + text.length;
      } catch (_) {
        // A log that can't be written must never break the app.
      }
    });
  }

  /// Everything saved so far, oldest first.
  Future<String> read() async {
    await _writes;
    final text = StringBuffer();
    for (final file in [_previousFile, _file]) {
      if (file != null && await file.exists()) text.write(await file.readAsString());
    }
    return text.toString();
  }

  Future<void> clear() async {
    await _writes;
    for (final file in [_previousFile, _file]) {
      if (file != null && await file.exists()) await file.delete();
    }
    _size = 0;
  }

  static final _secretHeader = RegExp(
    r'''(["']?(?:set-cookie|cookie|authorization)["']?\s*[:=]\s*)[^\r\n]+''',
    caseSensitive: false,
  );
  static final _urlQuery = RegExp(r'''(https?://[^\s?'"<>]+)\?[^\s'"<>]+''');
  static final _userFolder = RegExp(r'(/home/|/Users/|[A-Za-z]:\\Users\\)[^/\\\s]+');

  /// Removes what must not leave the device: cookies and credentials, the
  /// query of URLs (stream URLs carry a signed token) and the user's name.
  static String redact(String text) => text
      .replaceAllMapped(_secretHeader, (m) => '${m[1]}[oculto]')
      .replaceAllMapped(_urlQuery, (m) => '${m[1]}?[oculto]')
      .replaceAllMapped(_userFolder, (m) => '${m[1]}[usuario]');
}
