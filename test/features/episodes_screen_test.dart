import 'package:dartz/dartz.dart' hide State;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tvflix/core/database/database_helper.dart';
import 'package:tvflix/core/entities/content_source.dart';
import 'package:tvflix/core/error/failures.dart';
import 'package:tvflix/core/presentation/theme/app_theme.dart';
import 'package:tvflix/core/providers/navigation_provider.dart';
import 'package:tvflix/features/episodes/domain/entities/episode.dart';
import 'package:tvflix/features/episodes/domain/repositories/episodes_repository.dart';
import 'package:tvflix/features/episodes/domain/usecases/get_episodes.dart';
import 'package:tvflix/features/episodes/domain/usecases/get_streaming_url.dart';
import 'package:tvflix/features/episodes/presentation/pages/episodes_screen.dart';
import 'package:tvflix/features/episodes/presentation/providers/episodes_provider.dart';
import 'package:tvflix/features/favorites/presentation/providers/favorites_provider.dart';
import 'package:tvflix/features/player/data/datasources/downloads_local_data_source.dart';
import 'package:tvflix/features/player/domain/entities/download_item.dart';
import 'package:tvflix/features/player/domain/entities/download_task.dart';
import 'package:tvflix/features/player/domain/repositories/player_repository.dart';
import 'package:tvflix/features/player/domain/usecases/download_video.dart';
import 'package:tvflix/features/player/presentation/providers/downloads_provider.dart';
import 'package:tvflix/features/programs/domain/entities/program.dart';
import 'package:tvflix/features/settings/presentation/providers/settings_provider.dart';

Episode video(String id, {bool drm = false, bool premium = false, String? web = 'https://www.mediasetinfinity.es/v/'}) =>
    Episode(
      id: id,
      title: 'Vídeo $id con un título largo, de los que no caben en una sola línea de un móvil',
      description: 'Una descripción cualquiera, también larga, para llenar la línea',
      duration: '12 min',
      publishDate: DateTime(2026, 12, 28).millisecondsSinceEpoch,
      source: web == null ? ContentSource.rtve : ContentSource.mediaset,
      drmProtected: drm,
      needsSubscription: premium,
      webUrl: web == null ? null : '$web$id/player/',
    );

/// Answers with a list per page; the videos called "x…" turn out to be encrypted.
class FakeEpisodes implements EpisodesRepository {
  final List<List<Episode>> pages;
  final asked = <String>[];
  FakeEpisodes(this.pages);

  @override
  Future<Either<Failure, List<Episode>>> getEpisodes(String formatId,
          {int page = 0, ContentSource source = ContentSource.atresplayer}) async =>
      Right(page < pages.length ? pages[page] : const []);

  @override
  Future<Either<Failure, String>> getStreamingUrl(String contentId,
      {ContentSource source = ContentSource.atresplayer}) async {
    asked.add(contentId);
    return contentId.startsWith('x') ? const Left(DrmProtectedFailure()) : const Right('https://cdn.test/v.m3u8');
  }
}

class NoDownloads implements DownloadsLocalDataSource, PlayerRepository {
  @override
  Future<List<DownloadItem>> getAll() async => [];

  @override
  Future<Either<DownloadFailure, String>> downloadVideo(DownloadRequest request,
          {required CancelToken cancel, void Function(DownloadProgress progress)? onProgress}) async =>
      const Left(DownloadFailure(DownloadFailureKind.other, 'x'));

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  const launcher = MethodChannel('plugins.flutter.io/url_launcher');
  late List<Object?> opened;
  var canOpen = true;

  Future<void> open(WidgetTester tester, FakeEpisodes episodes, {Size size = const Size(390, 844), double text = 1}) async {
    opened = [];
    canOpen = true;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, (call) async {
      if (call.method != 'launch') return true;
      opened.add((call.arguments as Map)['url']);
      return canOpen ? true : throw PlatformException(code: 'ACTIVITY_NOT_FOUND');
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, null));
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'download_path': '/tmp/no-existe'});
    final prefs = await SharedPreferences.getInstance();
    final settings = SettingsProvider(sharedPreferences: prefs);
    final none = NoDownloads();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider(create: (_) => FavoritesProvider(dbHelper: DatabaseHelper.instance)),
        ChangeNotifierProvider(create: (_) => NavigationProvider(sharedPreferences: prefs)),
        ChangeNotifierProvider(
          create: (_) => DownloadsProvider(downloadVideo: DownloadVideo(none), settingsProvider: settings, store: none),
        ),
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
        home: const EpisodesScreen(
          program: Program(
            id: 'programas-tv/x', title: 'First dates', description: 'Un programa de citas', channel: 'Mediaset',
            source: ContentSource.mediaset,
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }

  /// Lets the background pages arrive.
  Future<void> loadRest(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
  }

  Finder tile(String id) => find.textContaining('Vídeo $id ');

  for (final (name, size, text) in [
    ('a small phone with large text', const Size(320, 568), 1.6),
    ('a phone', const Size(390, 844), 1.0),
    ('a TV', const Size(960, 540), 1.0),
  ]) {
    testWidgets('what plays here and what does not go in separate lists on $name', (tester) async {
      final episodes = FakeEpisodes([
        [video('c1'), video('c2'), video('e1', drm: true), video('p1', drm: true, premium: true)],
        [video('c3'), video('e2', drm: true)],
      ]);
      await open(tester, episodes, size: size, text: text);
      expect(find.text('Se ven aquí (2)'), findsOneWidget);
      expect(tile('c1'), findsOneWidget);
      expect(tile('e1'), findsNothing);

      // The other season adds to each list without changing the one on screen.
      await loadRest(tester);
      expect(find.text('Se ven aquí (3)'), findsOneWidget);
      expect(tile('c1'), findsOneWidget);

      await tester.tap(find.text('En Mediaset (3)'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tile('c1'), findsNothing);
      expect(tile('e1'), findsOneWidget);
      expect(find.text('Web'), findsWidgets);
      expect(tester.takeException(), isNull);
      // There is nothing to ask about those.
      expect(episodes.asked.toSet().difference({'c1', 'c2', 'c3'}), isEmpty);
    });
  }

  testWidgets('a complete episode opens at Mediaset, and says so when nothing can open it', (tester) async {
    await open(tester, FakeEpisodes([[video('e1', drm: true), video('p1', drm: true, premium: true)]]));
    // With nothing else to choose there are no buttons, just the notice.
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.textContaining('solo se pueden ver en la web'), findsOneWidget);

    await tester.tap(tile('e1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('protegido con DRM'), findsOneWidget);
    expect(find.text('Descargar'), findsNothing);
    await tester.tap(find.text('Abrir en Mediaset'));
    await tester.pumpAndSettle();
    expect(opened, ['https://www.mediasetinfinity.es/v/e1/player/']);

    canOpen = false;
    await tester.tap(tile('p1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Necesita una suscripción a Mediaset Infinity'), findsOneWidget);
    await tester.tap(find.text('Abrir en Mediaset'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Búscalo en www.mediasetinfinity.es'), findsOneWidget);
    await loadRest(tester);
  });

  testWidgets('a program with nothing but clips says why it is empty', (tester) async {
    await open(tester, FakeEpisodes([[]]));
    expect(find.text('No hay episodios disponibles'), findsOneWidget);
    expect(find.textContaining('solo tenga clips'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a video that turns out to be encrypted is offered at Mediaset too', (tester) async {
    await open(tester, FakeEpisodes([[video('x1'), video('c1')]]));
    await loadRest(tester);
    expect(find.text('Disponible'), findsOneWidget);
    expect(find.text('Web'), findsOneWidget);
    await tester.tap(tile('x1'));
    await tester.pumpAndSettle();
    expect(find.text('Abrir en Mediaset'), findsOneWidget);
  });

  testWidgets('other providers keep a single list, with the protected ones marked', (tester) async {
    await open(tester, FakeEpisodes([[video('r1', web: null), video('r2', web: null, drm: true)]]));
    await loadRest(tester);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('Protegido'), findsOneWidget);
    await tester.tap(tile('r2'));
    await tester.pumpAndSettle();
    expect(find.text('Contenido protegido'), findsOneWidget);
    expect(find.text('Abrir en Mediaset'), findsNothing);
  });

  testWidgets('a remote can go up from the videos and change the list', (tester) async {
    await open(tester, FakeEpisodes([[video('c1'), video('e1', drm: true)]]), size: const Size(960, 540));
    await loadRest(tester);
    for (var i = 0; i < 2; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump(const Duration(milliseconds: 200));
      if (FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<ChoiceChip>() != null) break;
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tile('e1'), findsOneWidget);
    expect(tile('c1'), findsNothing);
  });
}
