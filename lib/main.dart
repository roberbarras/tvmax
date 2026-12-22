import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:media_kit/media_kit.dart';
import 'package:provider/provider.dart';
import 'core/presentation/theme/app_theme.dart';
import 'core/providers/navigation_provider.dart';
import 'core/utils/logger_service.dart';
import 'features/favorites/presentation/providers/favorites_provider.dart';
import 'features/player/presentation/providers/downloads_provider.dart';
import 'features/settings/presentation/providers/settings_provider.dart';
import 'injection_container.dart' as di;
import 'main_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _logUncaughtErrors();
  MediaKit.ensureInitialized();
  await di.init();

  final settings = di.sl<SettingsProvider>();
  await settings.loadSettings();
  await LoggerService().init(enabled: settings.saveLogs);
  di.sl<NavigationProvider>().setTab(settings.defaultSection);
  unawaited(_step('favoritos', di.sl<FavoritesProvider>().loadFavorites));

  runApp(const MyApp());
}

/// Errors nobody handles end up in the log the user can export.
void _logUncaughtErrors() {
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    LoggerService().error('[Flutter] ${details.context ?? 'Error'}', details.exception, details.stack);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    LoggerService().error('[App] Error no controlado', error, stack);
    return true;
  };
}

Future<void> _step(String name, Future<void> Function() action) async {
  try {
    await action();
  } catch (e, stack) {
    LoggerService().error('[App] No se pudo cargar: $name', e, stack);
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        // Created by the container, which also hands them to other providers:
        // .value, so that they are not disposed from here.
        ChangeNotifierProvider.value(value: di.sl<SettingsProvider>()),
        ChangeNotifierProvider.value(value: di.sl<FavoritesProvider>()),
        ChangeNotifierProvider.value(value: di.sl<NavigationProvider>()),
        // Not lazy: it recovers the downloads the app left halfway.
        ChangeNotifierProvider(create: (_) => di.sl<DownloadsProvider>(), lazy: false),
      ],
      child: MaterialApp(
        title: 'TVMax',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark,
        // Texts of Flutter itself: "Atrás", "Copiar", "Pegar"...
        locale: const Locale('es'),
        supportedLocales: const [Locale('es')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: const MainScreen(),
      ),
    );
  }
}
