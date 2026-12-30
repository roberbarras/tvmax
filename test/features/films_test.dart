import 'dart:convert';
import 'dart:io';

import 'package:dartz/dartz.dart' hide State;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tvflix/core/entities/content_source.dart';
import 'package:tvflix/core/error/exceptions.dart';
import 'package:tvflix/core/error/failures.dart';
import 'package:tvflix/core/presentation/theme/app_theme.dart';
import 'package:tvflix/core/presentation/widgets/poster_card.dart';
import 'package:tvflix/core/providers/navigation_provider.dart';
import 'package:tvflix/features/episodes/domain/entities/episode.dart';
import 'package:tvflix/features/episodes/domain/repositories/episodes_repository.dart';
import 'package:tvflix/features/episodes/domain/usecases/get_episodes.dart';
import 'package:tvflix/features/episodes/domain/usecases/get_streaming_url.dart';
import 'package:tvflix/features/episodes/presentation/providers/episodes_provider.dart';
import 'package:tvflix/features/films/data/rtve_films_service.dart';
import 'package:tvflix/features/films/domain/film.dart';
import 'package:tvflix/features/films/presentation/pages/films_screen.dart';
import 'package:tvflix/features/films/presentation/providers/films_provider.dart';
import 'package:tvflix/features/player/data/datasources/downloads_local_data_source.dart';
import 'package:tvflix/features/player/domain/entities/download_item.dart';
import 'package:tvflix/features/player/domain/repositories/player_repository.dart';
import 'package:tvflix/features/player/domain/usecases/download_video.dart';
import 'package:tvflix/features/player/presentation/providers/downloads_provider.dart';
import 'package:tvflix/features/programs/domain/entities/program.dart';
import 'package:tvflix/features/settings/presentation/providers/settings_provider.dart';

// Fixture: videos of RTVE's film cycles, cut from its API on 2026-12-30.
final _fixture = File('test/fixtures/rtve/films.json').readAsStringSync();

Film film(String title, {bool drm = false, String id = '', int date = 0}) => Film(
      cycle: const Program(id: '61150', title: 'Somos cine', description: '', channel: 'RTVE', source: ContentSource.rtve),
      video: Episode(
        id: id.isEmpty ? title : id, title: title, description: 'Sinopsis de $title', duration: '94 min', publishDate: date,
        source: ContentSource.rtve, drmProtected: drm, webUrl: 'https://www.rtve.es/play/videos/${title.replaceAll(' ', '-')}/',
      ),
    );

class FakeFilms implements RtveFilmsService {
  List<Film>? films;
  int loads = 0;
  FakeFilms(this.films);

  @override
  Future<List<Film>> load() async {
    loads++;
    return films ?? (throw ServerException(statusCode: 503));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class NoEpisodes implements EpisodesRepository {
  @override
  Future<Either<Failure, List<Episode>>> getEpisodes(String formatId,
          {int page = 0, ContentSource source = ContentSource.atresplayer}) async =>
      const Right([]);

  @override
  Future<Either<Failure, String>> getStreamingUrl(String contentId,
          {ContentSource source = ContentSource.atresplayer}) async =>
      contentId == 'La mina' ? const Right('https://cdn.test/v.m3u8') : const Left(ServerFailure('Este vídeo ya no está disponible', 404));
}

class NoDownloads implements DownloadsLocalDataSource, PlayerRepository {
  @override
  Future<List<DownloadItem>> getAll() async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  group('Films of RTVE', () {
    final (:films, :totalPages) = RtveFilmsService.parsePage(_fixture, cycleId: '61150', cycleName: 'Somos cine');

    test('only the films: no interviews or documentaries, and the old ones that do not say what they are', () {
      expect(_fixture, allOf(contains('Javier Giner'), contains('Documental')));
      expect(films.map((f) => f.film.video.title), ['As Neves', 'Blackthorn. Sin destino', 'Harka', 'Harka']);
      expect(totalPages, 1);
    });

    test('each one with its poster, its address and whether it plays here', () {
      final video = films.first.film.video;
      expect(video.imageUrl, 'https://img.rtve.es/v/17349212/vertical?w=400');
      expect(video.webUrl, 'https://www.rtve.es/play/videos/somos-cine/as-neves/17349212/');
      expect((video.duration, video.source), ('79 min', ContentSource.rtve));
      expect(video.description, startsWith('As Neves es un pueblo gallego'));
      expect(films.map((f) => f.film.video.isWatchedOutside), [true, false, true, true]);
      expect(films.first.film.cycle.title, 'Somos cine');
    });

    test('last ones first, and those with the same title told apart', () {
      expect(RtveFilmsService.arrange(films).map((f) => f.video.title),
          ['As Neves', 'Harka', 'Harka (en catalán)', 'Blackthorn. Sin destino']);
    });

    test('a film published twice is listed once, the one that plays here if any', () {
      final once = RtveFilmsService.arrange([
        (film: film('Uno', id: 'a', drm: true, date: 3), language: 'es'),
        (film: film('Uno', id: 'b', date: 1), language: 'es'),
        (film: film('Dos', id: 'c', date: 2), language: 'ca'),
        (film: film('Dos', id: 'd', date: 1), language: 'ca'),
      ]);
      expect(once.map((f) => (f.video.id, f.video.title)), [('b', 'Uno'), ('c', 'Dos')]);
    });

    /// Answers with [films] in the first cycle and nothing in the others.
    RtveFilmsService service(http.Response? Function(Uri uri) answer) => RtveFilmsService(
        client: MockClient((request) async => answer(request.url) ?? http.Response('{"page":{"items":[],"totalPages":0}}', 200)));

    http.Response page(List<int> ids, int totalPages) => http.Response(jsonEncode({'page': {'totalPages': totalPages, 'items': [
          for (final id in ids) {'id': '$id', 'title': 'Film $id', 'duration': 5400000, 'publicationDateTimestamp': -id},
        ]}}), 200);

    test('reads every page, and asks for films alone in the cycles that have more', () async {
      final asked = <Uri>[];
      final films = await service((uri) {
        asked.add(uri);
        if (!uri.path.contains('/61150/')) return null;
        final number = int.parse(uri.queryParameters['page']!);
        return page([number * 10, number * 10 + 1], 3);
      }).load();
      expect(films.map((f) => f.video.id), ['10', '11', '20', '21', '30', '31']);
      String? kind(String cycle) =>
          asked.firstWhere((u) => u.path.contains('/$cycle/')).queryParameters['subType'];
      expect((kind('61150'), kind('1742')), (null, '130734'));
    });

    test('a cycle that fails does not take the others with it, but all of them do', () async {
      final some = service((uri) => uri.path.contains('/61150/')
          ? page([1], 1)
          : uri.path.contains('/77590/') ? http.Response('', 503) : null);
      expect(await some.load(), hasLength(1));
      await expectLater(service((_) => http.Response('', 503)).load(), throwsA(isA<ServerException>()));
    });
  });

  group('Films tab', () {
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    late SettingsProvider settings;
    late NavigationProvider navigation;
    late List<Object?> opened;

    Future<void> open(WidgetTester tester, FakeFilms service,
        {Size size = const Size(390, 844), double text = 1, bool enabled = true}) async {
      opened = [];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, (call) async {
        if (call.method == 'launch') opened.add((call.arguments as Map)['url']);
        return true;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, null));
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = size;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({'download_path': '/tmp/no-existe'});
      final prefs = await SharedPreferences.getInstance();
      settings = SettingsProvider(sharedPreferences: prefs);
      if (!enabled) await settings.setSourceEnabled(ContentSource.rtve, false);
      navigation = NavigationProvider(sharedPreferences: prefs);
      final none = NoDownloads();
      final episodes = NoEpisodes();
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: navigation),
          ChangeNotifierProvider(
            create: (_) => DownloadsProvider(downloadVideo: DownloadVideo(none), settingsProvider: settings, store: none),
          ),
          ChangeNotifierProvider(create: (_) => FilmsProvider(service: service, settingsProvider: settings)),
          ChangeNotifierProvider(
            create: (_) => EpisodesProvider(getEpisodes: GetEpisodes(episodes), getStreamingUrl: GetStreamingUrl(episodes)),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
            child: child!,
          ),
          home: const FilmsScreen(),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
    }

    FakeFilms some() => FakeFilms([
          film('Blackthorn'),
          film('La mina'),
          for (var i = 0; i < 40; i++) film('Wicked $i', drm: true),
        ]);

    for (final (name, size, text) in [
      ('a small phone with large text', const Size(320, 568), 1.6),
      ('a phone', const Size(390, 844), 1.0),
      ('a phone in landscape', const Size(780, 360), 1.0),
      ('a TV', const Size(960, 540), 1.0),
    ]) {
      testWidgets('the ones that play here first, and the others in their list on $name', (tester) async {
        await open(tester, some(), size: size, text: text);
        expect(find.text('Se ven aquí (2)'), findsOneWidget);
        expect(find.text('Blackthorn'), findsOneWidget);
        expect(find.text('Wicked 0'), findsNothing);
        await tester.tap(find.text('En RTVE (40)'));
        await tester.pumpAndSettle();
        expect(find.text('Blackthorn'), findsNothing);
        expect(find.text('Wicked 0'), findsOneWidget);
        expect(find.textContaining('Llevan DRM'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('one with DRM only offers to open it at RTVE', (tester) async {
      await open(tester, some());
      await tester.tap(find.text('En RTVE (40)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Wicked 0'));
      await tester.pumpAndSettle();
      expect(find.text('94 min'), findsOneWidget);
      expect(find.text('Sinopsis de Wicked 0'), findsOneWidget);
      expect(find.text('Ver ahora'), findsNothing);
      expect(find.text('Descargar'), findsNothing);
      await tester.tap(find.text('Abrir en RTVE'));
      await tester.pumpAndSettle();
      expect(opened, ['https://www.rtve.es/play/videos/Wicked-0/']);
    });

    testWidgets('one without it can be watched and downloaded, and says when it is gone', (tester) async {
      await open(tester, some());
      expect(find.descendant(of: find.widgetWithText(PosterCard, 'Blackthorn'), matching: find.text('No disponible')), findsOneWidget);
      expect(find.text('No disponible'), findsOneWidget);
      await tester.tap(find.text('Blackthorn'));
      await tester.pumpAndSettle();
      expect(find.text('Descargar'), findsOneWidget);
      await tester.tap(find.text('Ver ahora'));
      await tester.pumpAndSettle();
      expect(find.text('Este vídeo ya no está disponible'), findsOneWidget);
    });

    testWidgets('the search shows the list where the film is', (tester) async {
      await open(tester, some());
      await tester.enterText(find.byType(TextField), 'wicked 7');
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Wicked 7'), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNothing);
      await tester.enterText(find.byType(TextField), 'nada de esto');
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Sin resultados para «nada de esto»'), findsOneWidget);
      await tester.tap(find.text('Borrar búsqueda'));
      await tester.pumpAndSettle();
      expect(find.text('Se ven aquí (2)'), findsOneWidget);
    });

    testWidgets('a remote goes from the films to the lists, changes and comes back', (tester) async {
      await open(tester, some(), size: const Size(960, 540));
      bool onChip() => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<ChoiceChip>() != null;
      String? card() => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<PosterCard>()?.title;
      final box = tester.widget<TextField>(find.byType(TextField)).focusNode!..requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(card(), 'Blackthorn');

      // Holding up leaves the films.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(onChip(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Wicked 0'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(card(), 'Wicked 0');

      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(box.hasFocus, isTrue);
    });

    testWidgets('a failure can be tried again, and later ones keep the films', (tester) async {
      final service = FakeFilms(null);
      await open(tester, service);
      expect(find.text('No se pudieron cargar las películas'), findsOneWidget);
      service.films = [film('Blackthorn')];
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text('Blackthorn'), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNothing);

      service.films = null;
      await tester.tap(find.byTooltip('Actualizar'));
      await tester.pumpAndSettle();
      expect(find.text('Blackthorn'), findsOneWidget);
      expect(find.text('No se pudieron cargar las películas'), findsOneWidget);
    });

    testWidgets('with RTVE turned off nothing is asked for until it is turned on', (tester) async {
      final service = some();
      await open(tester, service, enabled: false);
      expect(service.loads, 0);
      await tester.tap(find.text('Ir a Ajustes'));
      expect(navigation.currentTab, AppTab.settings);
      await settings.setSourceEnabled(ContentSource.rtve, true);
      await tester.pumpAndSettle();
      expect(service.loads, 1);
      expect(find.text('Blackthorn'), findsOneWidget);
    });
  });
}
