import 'package:dartz/dartz.dart' hide State;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tvflix/core/database/database_helper.dart';
import 'package:tvflix/core/entities/content_source.dart';
import 'package:tvflix/core/error/failures.dart';
import 'package:tvflix/core/presentation/theme/app_theme.dart';
import 'package:tvflix/core/presentation/widgets/reorderable_tab_bar.dart';
import 'package:tvflix/core/providers/navigation_provider.dart';
import 'package:tvflix/features/episodes/domain/entities/episode.dart';
import 'package:tvflix/features/episodes/domain/repositories/episodes_repository.dart';
import 'package:tvflix/features/episodes/domain/usecases/get_episodes.dart';
import 'package:tvflix/features/episodes/domain/usecases/get_streaming_url.dart';
import 'package:tvflix/features/episodes/presentation/providers/episodes_provider.dart';
import 'package:tvflix/features/films/data/rtve_films_service.dart';
import 'package:tvflix/features/films/domain/film.dart';
import 'package:tvflix/features/films/presentation/providers/films_provider.dart';
import 'package:tvflix/features/favorites/presentation/providers/favorites_provider.dart';
import 'package:tvflix/features/player/data/datasources/downloads_local_data_source.dart';
import 'package:tvflix/features/player/data/picture_in_picture.dart';
import 'package:tvflix/features/player/domain/entities/download_item.dart';
import 'package:tvflix/features/live/data/live_guide_service.dart';
import 'package:tvflix/features/live/data/live_service.dart';
import 'package:tvflix/features/live/presentation/pages/live_screen.dart';
import 'package:tvflix/features/live/presentation/providers/live_guide_provider.dart';
import 'package:tvflix/features/live/presentation/widgets/channel_card.dart';
import 'package:tvflix/features/player/domain/entities/download_task.dart';
import 'package:tvflix/features/player/domain/repositories/player_repository.dart';
import 'package:tvflix/features/player/domain/usecases/download_video.dart';
import 'package:tvflix/features/player/presentation/providers/downloads_provider.dart';
import 'package:tvflix/features/programs/domain/entities/program.dart';
import 'package:tvflix/features/programs/domain/entities/program_category.dart';
import 'package:tvflix/features/programs/domain/repositories/programs_repository.dart';
import 'package:tvflix/features/programs/domain/usecases/get_programs.dart';
import 'package:tvflix/features/programs/presentation/providers/catalog_provider.dart';
import 'package:tvflix/features/settings/presentation/pages/settings_screen.dart';
import 'package:tvflix/features/settings/data/diagnostics_service.dart';
import 'package:tvflix/features/settings/presentation/providers/settings_provider.dart';
import 'package:tvflix/injection_container.dart';
import 'package:tvflix/main_screen.dart';

// Opens every tab in windows of very different sizes. A widget that does not
// fit makes Flutter report an overflow, which fails the test.

const sizes = {
  'small phone': Size(320, 568),
  'phone': Size(390, 844),
  'phone in landscape': Size(740, 360),
  'narrow desktop window': Size(500, 400),
  'tablet': Size(800, 1280),
  'desktop': Size(1366, 768),
  'full HD': Size(1920, 1080),
};

class FakePrograms implements ProgramsRepository {
  @override
  Future<Either<Failure, ProgramsResult>> getPrograms({
    required ContentSource source,
    required ProgramCategory category,
    int page = 0,
    bool refresh = false,
  }) async =>
      Right(ProgramsResult([
        for (var i = 0; i < 30; i++)
          Program(
            id: '${source.name}$i',
            title: '${source.label} $i, un programa con un título larguísimo que no cabe en una línea',
            description: '',
            channel: source.label,
            source: source,
          ),
      ], isLast: true));
}

class FakeStore implements DownloadsLocalDataSource {
  static const long = 'Un episodio con un título muy largo, de los que ocupan más de dos líneas en un móvil pequeño';

  @override
  Future<List<DownloadItem>> getAll() async => [
        for (final status in DownloadStatus.values)
          DownloadItem(
            id: status.name,
            title: long,
            url: 'u',
            episodeTitle: long,
            programTitle: 'Un programa',
            quality: '1920x1080',
            status: status,
          )..error = status == DownloadStatus.failed ? 'No se puede guardar en la carpeta de descargas' : null,
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class FakePlayer implements PlayerRepository {
  @override
  Future<Either<DownloadFailure, String>> downloadVideo(DownloadRequest request,
          {required CancelToken cancel, void Function(DownloadProgress progress)? onProgress}) async =>
      const Left(DownloadFailure(DownloadFailureKind.other, 'x'));

  @override
  Future<void> discardPartial(String id) async {}

  @override
  Future<void> discardPartialsExcept(Set<String> ids) async {}
}

class FakeGuide implements LiveGuideService {
  @override
  Future<Map<String, LiveProgram>> load(ContentSource source) async => {
        for (final (index, channel) in LiveService.channels.where((c) => c.source == source).indexed)
          if (index != 1) // One channel with nothing known about it.
            channel.id: LiveProgram(
              title: source == ContentSource.rtve ? null : 'Un programa con un título larguísimo que no cabe en dos líneas',
              imageUrl: 'https://img.test/${channel.id}.jpg',
              isFrame: true,
              start: DateTime.now().subtract(const Duration(minutes: 30)),
              end: DateTime.now().add(const Duration(minutes: 30)),
            ),
      };

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeFilms implements RtveFilmsService {
  @override
  Future<List<Film>> load() async => [
        for (var i = 0; i < 30; i++)
          Film(
            cycle: const Program(id: 'c', title: 'Somos cine', description: '', channel: 'RTVE', source: ContentSource.rtve),
            video: Episode(
              id: '$i', title: 'Película $i con un título larguísimo que no cabe en una línea', description: '',
              source: ContentSource.rtve, drmProtected: i.isOdd, webUrl: 'https://www.rtve.es/$i/',
            ),
          ),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeEpisodes implements EpisodesRepository {
  @override
  Future<Either<Failure, String>> getStreamingUrl(String contentId,
          {ContentSource source = ContentSource.atresplayer}) async =>
      contentId == '0' ? const Left(ServerFailure('x', 404)) : const Right('https://cdn.test/v.m3u8');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The one of the tab bar is not it.
final settingsList = find.descendant(of: find.byType(SettingsScreen), matching: find.byType(ListView));

void main() {
  late NavigationProvider navigation;
  late SettingsProvider settings;

  setUp(() async {
    PackageInfo.setMockInitialValues(
        appName: 'TVMax', packageName: 'x', version: '1.2.0', buildNumber: '3', buildSignature: '');
    SharedPreferences.setMockInitialValues({'download_path': '/tmp/una/carpeta/con/una/ruta/bastante/larga/TVMax'});
    final prefs = await SharedPreferences.getInstance();
    settings = SettingsProvider(sharedPreferences: prefs);
    await settings.loadSettings();
    navigation = NavigationProvider(sharedPreferences: prefs);

    await sl.reset();
    final favorites = FavoritesProvider(dbHelper: DatabaseHelper.instance);
    sl.registerSingleton(favorites);
    sl.registerLazySingleton(() => DiagnosticsService());
    sl.registerFactory(() => LiveGuideProvider(service: FakeGuide()));
    sl.registerFactory(() => FilmsProvider(service: FakeFilms(), settingsProvider: settings));
    sl.registerFactory(() => EpisodesProvider(getEpisodes: GetEpisodes(FakeEpisodes()), getStreamingUrl: GetStreamingUrl(FakeEpisodes())));
    sl.registerFactoryParam<CatalogProvider, ProgramCategory, void>((category, _) => CatalogProvider(
          category: category,
          getPrograms: GetPrograms(FakePrograms()),
          favoritesProvider: favorites,
          settingsProvider: settings,
        ));
  });

  Future<void> openApp(WidgetTester tester, Size size, {double textScale = 1}) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    // A key per size: starts the app again instead of reusing the last one.
    await tester.pumpWidget(MultiProvider(
      key: ValueKey((size, textScale)),
      providers: [
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider.value(value: sl<FavoritesProvider>()),
        ChangeNotifierProvider.value(value: navigation),
        ChangeNotifierProvider(
          lazy: false,
          create: (_) => DownloadsProvider(
              downloadVideo: DownloadVideo(FakePlayer()), settingsProvider: settings, store: FakeStore()),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const MainScreen(),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
  }

  for (final MapEntry(key: name, value: size) in sizes.entries) {
    for (final textScale in [1.0, 1.6]) {
      testWidgets('every tab fits in a $name, text x$textScale', (tester) async {
        await openApp(tester, size, textScale: textScale);
        for (final tab in AppTab.values) {
          navigation.setTab(tab);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.takeException(), isNull, reason: tab.name);
        }
        // Settings is long: whatever is below has to fit as well.
        for (var i = 0; i < 6; i++) {
          await tester.drag(settingsList, const Offset(0, -300));
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.takeException(), isNull);
        }
      });
    }
  }

  testWidgets('the live channels say what is on, as a list on phones and as a grid elsewhere', (tester) async {
    for (final (size, view) in [(const Size(390, 844), ListView), (const Size(1366, 768), GridView)]) {
      await openApp(tester, size);
      navigation.setTab(AppTab.live);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final screen = find.byType(LiveScreen);
      expect(find.descendant(of: screen, matching: find.byType(view)), findsOneWidget);
      expect(find.descendant(of: screen, matching: find.text('Antena 3')), findsOneWidget);
      expect(find.textContaining('Un programa con un título'), findsWidgets);
      expect(find.textContaining('Hasta las'), findsWidgets);
      navigation.setTab(AppTab.programs);
    }
  });

  testWidgets('a remote can reach every live channel and the refresh button', (tester) async {
    await openApp(tester, const Size(880, 540)); // Three columns and the bar below, as on a TV.
    navigation.setTab(AppTab.live);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    String? focused() {
      ChannelCard? card;
      FocusManager.instance.primaryFocus?.context?.visitAncestorElements((element) {
        if (element.widget case final ChannelCard found) card = found;
        return card == null;
      });
      return card?.channel.id;
    }

    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pump(const Duration(milliseconds: 300));
    }

    Focus.of(tester.element(find.descendant(of: find.byType(ChannelCard).first, matching: find.byType(Card))))
        .requestFocus();
    await tester.pump();
    // Like a snake: right along a row, down, left along the next one.
    final reached = [focused()];
    for (var row = 0; row < LiveService.channels.length; row++) {
      for (var i = 0; i < 2; i++) {
        await press(row.isEven ? LogicalKeyboardKey.arrowRight : LogicalKeyboardKey.arrowLeft);
        reached.add(focused());
      }
      await press(LogicalKeyboardKey.arrowDown);
      reached.add(focused());
    }
    expect(reached.toSet(), containsAll(LiveService.channels.map((c) => c.id)), reason: '$reached');

    for (var i = 0; i < 12; i++) {
      await press(LogicalKeyboardKey.arrowUp);
    }
    expect(focused(), isNull, reason: 'above the first row is the refresh button');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the bar goes to the side when there is width to spare, keeping the state', (tester) async {
    await openApp(tester, const Size(390, 844));
    expect(tester.widget<ReorderableTabBar>(find.byType(ReorderableTabBar)).axis, Axis.horizontal);
    await tester.enterText(find.byType(TextField), 'rtve');
    await tester.pump(const Duration(milliseconds: 300));

    tester.view.physicalSize = const Size(1366, 768);
    await tester.pump();
    expect(tester.widget<ReorderableTabBar>(find.byType(ReorderableTabBar)).axis, Axis.vertical);
    expect(find.text('rtve'), findsOneWidget);
  });

  testWidgets('every provider shares a tab, and Ajustes turns them off', (tester) async {
    await openApp(tester, const Size(1366, 768));
    expect(find.textContaining('Atresplayer 0'), findsOneWidget);
    expect(find.textContaining('RTVE 0'), findsOneWidget);
    expect(find.textContaining('Mediaset 0'), findsOneWidget);

    navigation.setTab(AppTab.settings);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.widgetWithText(SwitchListTile, 'RTVE'));
    await tester.pump();
    await tester.tap(find.widgetWithText(SwitchListTile, 'Atresplayer'));
    await tester.pump();
    // The last one stays: with none there would be nothing to watch.
    await tester.tap(find.widgetWithText(SwitchListTile, 'Mediaset'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(settings.enabledSources, {ContentSource.mediaset});
    expect(find.textContaining('al menos un proveedor'), findsOneWidget);

    navigation.setTab(AppTab.programs);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Mediaset 0'), findsOneWidget);
    expect(find.textContaining('RTVE 0'), findsNothing);
  });

  testWidgets('on Android, Ajustes also has the floating window', (tester) async {
    const channel = MethodChannel('tvmax/pip');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (_) async => true);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    PictureInPicture.forgetSupport();

    await openApp(tester, const Size(320, 640), textScale: 1.6);
    navigation.setTab(AppTab.settings);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final tile = find.textContaining('Ventana flotante');
    await tester.dragUntilVisible(tile, settingsList, const Offset(0, -100));
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Desactivada'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Desactivada'));
    await tester.pumpAndSettle();
    expect(settings.pipMode, PipMode.off);
    expect(tester.takeException(), isNull);

    debugDefaultTargetPlatformOverride = null;
    PictureInPicture.forgetSupport();
  });
}
