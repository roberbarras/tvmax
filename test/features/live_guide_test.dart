import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tvflix/core/entities/content_source.dart';
import 'package:tvflix/core/error/exceptions.dart';
import 'package:tvflix/features/live/data/live_guide_service.dart';
import 'package:tvflix/features/live/presentation/providers/live_guide_provider.dart';

final _start = DateTime(2026, 12, 28, 16);
final _end = DateTime(2026, 12, 28, 17);

http.Response _json(Object body) => http.Response.bytes(utf8.encode(jsonEncode(body)), 200);

class FakeGuide implements LiveGuideService {
  final calls = <ContentSource>[];
  bool broken = false;
  Map<String, LiveProgram> programs = {'a': LiveProgram(title: 'Uno', start: _start, end: _end)};

  @override
  Future<Map<String, LiveProgram>> load(ContentSource source) async {
    calls.add(source);
    if (broken) throw ServerException();
    return programs;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('LiveGuideService', () {
    test('Atresplayer: one request, with the image that has no title on it', () async {
      final service = LiveGuideService(
        client: MockClient((request) async {
          expect(request.headers.keys, isNot(contains('cookie')));
          return _json({
            'itemRows': [
              {
                'contentId': 'a3',
                'title': 'Sueños de libertad',
                'startTime': _start.millisecondsSinceEpoch,
                'endTime': _end.millisecondsSinceEpoch,
                'image': {
                  'pathHorizontal': 'https://i.test/title/',
                  'images': {
                    'HORIZONTAL_CLEAN': {'path': 'https://i.test/clean/'},
                  },
                },
              },
              {'contentId': 'la6', 'title': ' '},
            ],
          });
        }),
      );
      final programs = await service.load(ContentSource.atresplayer);
      final program = programs['a3']!;
      expect(program.title, 'Sueños de libertad');
      expect(program.imageUrl, 'https://i.test/clean/640x360.jpg');
      expect((program.start, program.end), (_start, _end));
      expect(programs['la6']!.title, isNull);
      expect(programs['la6']!.imageUrl, isNull);
    });

    test('Mediaset: a channel that fails does not hide the others', () async {
      final service = LiveGuideService(
        client: MockClient((request) async => request.url.query.contains('cuatro')
            ? http.Response('', 500)
            : _json({'name': 'Informativos', 'image_url': 'https://i.test/x.jpg', 'end': _end.millisecondsSinceEpoch})),
      );
      final programs = await service.load(ContentSource.mediaset);
      expect(programs, hasLength(11));
      expect(programs['telecinco']!.title, 'Informativos');
      expect(programs.containsKey('cuatro'), isFalse);
    });

    test('Mediaset: it fails when no channel answers', () async {
      final service = LiveGuideService(client: MockClient((_) async => http.Response('', 503)));
      await expectLater(service.load(ContentSource.mediaset), throwsA(isA<ServerException>()));
    });

    test('RTVE: a frame of every channel, without asking for anything', () async {
      final service = LiveGuideService(client: MockClient((_) async => fail('no request is needed')));
      final programs = await service.load(ContentSource.rtve);
      expect(programs, hasLength(5));
      expect(programs['1688877']!.imageUrl, contains('H_1688877.jpg'));
      expect(programs.values.every((p) => p.isFrame), isTrue);

      // A new address each time, or the image would never change.
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final later = await service.load(ContentSource.rtve);
      expect(later['1688877']!.imageUrl, isNot(programs['1688877']!.imageUrl));
    });
  });

  test('progress goes from 0 to 1, and is unknown without both times', () {
    final program = LiveProgram(start: _start, end: _end);
    expect(program.progress(_start.add(const Duration(minutes: 15))), 0.25);
    expect(program.progress(_start.subtract(const Duration(minutes: 5))), 0);
    expect(program.progress(_end.add(const Duration(minutes: 5))), 1);
    expect(LiveProgram(end: _end).progress(_start), isNull);
  });

  group('LiveGuideProvider', () {
    late FakeGuide service;
    late DateTime now;
    late LiveGuideProvider guide;
    const sources = [ContentSource.atresplayer];

    setUp(() {
      service = FakeGuide();
      now = _start.add(const Duration(minutes: 10));
      guide = LiveGuideProvider(service: service, now: () => now);
    });

    test('it only asks again when the information is old, or when told to', () async {
      await guide.refresh(sources);
      expect(guide.programOn('a')!.title, 'Uno');
      now = now.add(const Duration(minutes: 4));
      await guide.refresh(sources);
      expect(service.calls, hasLength(1));
      await guide.refresh(sources, force: true);
      expect(service.calls, hasLength(2));
      now = now.add(const Duration(minutes: 5));
      await guide.refresh(sources);
      expect(service.calls, hasLength(3));
    });

    test('a programme that has ended is not shown, and the next one is asked for', () async {
      now = _end.subtract(const Duration(minutes: 1));
      await guide.refresh(sources);
      now = _end;
      expect(guide.programOn('a'), isNull);
      service.programs = {'a': const LiveProgram(title: 'Dos')};
      await guide.refresh(sources);
      expect(guide.programOn('a')!.title, 'Dos');
    });

    test('when a provider fails, what was known stays', () async {
      await guide.refresh(sources);
      service.broken = true;
      await guide.refresh(sources, force: true);
      expect(guide.programOn('a')!.title, 'Uno');
    });
  });
}
