import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tvflix/core/utils/logger_service.dart';

void main() {
  group('redact', () {
    test('hides cookies and credentials', () {
      expect(LoggerService.redact('Cookie: A3PSID=secret; other=1'), 'Cookie: [oculto]');
      expect(LoggerService.redact('{cookie: A3PSID=secret, user-agent: x}'), isNot(contains('secret')));
      expect(LoggerService.redact('Authorization: Bearer abc'), isNot(contains('abc')));
    });

    test('hides the token of signed URLs but keeps where they point', () {
      final clean = LoggerService.redact('GET https://vod.example.com/a/b.m3u8?pulse=TOKEN&exp=1 falló');
      expect(clean, 'GET https://vod.example.com/a/b.m3u8?[oculto] falló');
    });

    test('hides the user name of home folders', () {
      expect(LoggerService.redact('/home/ana/Descargas/x.mp4'), '/home/[usuario]/Descargas/x.mp4');
      expect(LoggerService.redact(r'C:\Users\Ana\Videos'), r'C:\Users\[usuario]\Videos');
    });

    test('leaves the rest alone', () {
      const text = 'Cookie de Atresplayer: sí. Calidad: 1280x720';
      expect(LoggerService.redact(text), text);
    });
  });

  group('file', () {
    late Directory dir;
    final log = LoggerService();

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('tvmax_log_');
      await log.init(directory: dir);
    });
    tearDown(() => dir.delete(recursive: true));

    test('keeps the lines in order, already redacted', () async {
      for (var i = 0; i < 20; i++) {
        log.log('línea $i https://x.es/v.m3u8?token=$i');
      }
      final lines = (await log.read()).split('\n').where((l) => l.contains('línea')).toList();
      expect(lines, hasLength(20));
      expect(lines.last, endsWith('[INFO] línea 19 https://x.es/v.m3u8?[oculto]'));
    });

    test('writes nothing while disabled', () async {
      log.setEnabled(false);
      log.error('no debe guardarse');
      expect(await log.read(), isNot(contains('no debe guardarse')));
      log.setEnabled(true);
      log.log('esto sí');
      expect(await log.read(), contains('esto sí'));
    });

    test('never takes more than about twice the limit', () async {
      final chunk = 'x' * (LoggerService.maxFileBytes ~/ 4);
      for (var i = 0; i < 15; i++) {
        log.log('$i $chunk');
      }
      final text = await log.read();
      expect(text, contains(' 14 xx'));
      final sizes = [
        for (final f in Directory(p.join(dir.path, 'logs')).listSync().cast<File>()) f.lengthSync(),
      ];
      expect(sizes, hasLength(2));
      expect(sizes.reduce((a, b) => a + b), lessThan(LoggerService.maxFileBytes * 2.6));
    });

    test('clear empties it', () async {
      log.log('algo');
      await log.clear();
      expect(await log.read(), isEmpty);
    });
  });
}
