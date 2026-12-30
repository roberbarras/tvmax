import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'core/presentation/layout.dart';
import 'core/presentation/widgets/reorderable_tab_bar.dart';
import 'core/providers/navigation_provider.dart';
import 'core/utils/device_utils.dart';
import 'features/episodes/presentation/providers/episodes_provider.dart';
import 'features/favorites/presentation/pages/favorites_screen.dart';
import 'features/films/presentation/pages/films_screen.dart';
import 'features/films/presentation/providers/films_provider.dart';
import 'features/live/presentation/pages/live_screen.dart';
import 'features/player/presentation/pages/downloads_screen.dart';
import 'features/player/presentation/providers/downloads_provider.dart';
import 'features/programs/domain/entities/program_category.dart';
import 'features/programs/presentation/pages/catalog_screen.dart';
import 'features/programs/presentation/providers/catalog_provider.dart';
import 'features/settings/presentation/pages/settings_screen.dart';
import 'features/settings/presentation/providers/settings_provider.dart';
import 'injection_container.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  // Same order as AppTab.values: the bar order is customisable, the screens' is not.
  late final Map<AppTab, Widget> _screens = {
    for (final tab in AppTab.values)
      tab: switch (tab) {
        AppTab.programs => _catalog(ProgramCategory.programs),
        AppTab.live => const LiveScreen(),
        AppTab.news => _catalog(ProgramCategory.news),
        AppTab.series => _catalog(ProgramCategory.series),
        AppTab.documentaries => _catalog(ProgramCategory.documentaries),
        AppTab.films => _films(),
        AppTab.favorites => const FavoritesScreen(),
        AppTab.downloads => const DownloadsScreen(),
        AppTab.settings => const SettingsScreen(),
      },
  };

  /// Tabs opened so far. The others are not built, so starting the app only
  /// loads the section on screen.
  final Set<AppTab> _opened = {};

  bool _isTv = false; // On TV: fixed bottom bar, and Back goes to it.
  StreamSubscription<String>? _downloadErrors;

  static Widget _catalog(ProgramCategory category) => ChangeNotifierProvider(
        create: (_) => sl<CatalogProvider>(param1: category),
        child: CatalogScreen(category: category),
      );

  static Widget _films() => MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => sl<FilmsProvider>()),
          ChangeNotifierProvider(create: (_) => sl<EpisodesProvider>()),
        ],
        child: const FilmsScreen(),
      );

  @override
  void initState() {
    super.initState();
    DeviceUtils.isAndroidTv().then((tv) {
      // Flutter hides the focus for keys that don't come from a physical device,
      // as those of a TV remote over HDMI or of a phone used as one.
      if (tv) FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      if (!mounted) return;
      if (tv != _isTv) setState(() => _isTv = tv);
      // A remote needs something focused from the start.
      if (tv) WidgetsBinding.instance.addPostFrameCallback((_) => context.read<NavigationProvider>().focusBar());
    });
    _downloadErrors = context.read<DownloadsProvider>().errorStream.listen(_showDownloadError);
  }

  @override
  void dispose() {
    _downloadErrors?.cancel();
    super.dispose();
  }

  void _showDownloadError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message, maxLines: 3, overflow: TextOverflow.ellipsis),
      duration: const Duration(seconds: 6),
      persist: false, // with a button they stay forever by default
      action: SnackBarAction(label: 'Ver', onPressed: () => showDownloads(context)),
    ));
  }

  void _onTabSelected(AppTab tab) {
    context.read<NavigationProvider>().setTab(tab);
    // Files may have been deleted outside the app since the last check.
    if (tab == AppTab.downloads) context.read<DownloadsProvider>().refresh();

    if (_isTv) {
      // Move the focus up to the content, once it has been rebuilt.
      Future.microtask(() {
        if (mounted) FocusScope.of(context).focusInDirection(TraversalDirection.up);
      });
    }
  }

  Future<void> _onBack() async {
    final navigation = context.read<NavigationProvider>();
    if (_isTv) {
      if (!navigation.barFocusNode.hasFocus) return navigation.focusBar();
      if (!await _confirmExit()) return;
    } else {
      final home = context.read<SettingsProvider>().defaultSection;
      if (navigation.currentTab != home) return navigation.setTab(home);
    }
    if (!mounted) return;
    // Closing the app would stop the downloads.
    if (context.read<DownloadsProvider>().hasActiveDownloads) return DeviceUtils.moveToBackground();
    await SystemNavigator.pop();
  }

  Future<bool> _confirmExit() async {
    final exit = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Salir de TVMax?'),
        actions: [
          TextButton(autofocus: true, onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Salir')),
        ],
      ),
    );
    return exit ?? false;
  }

  /// At the side when the window is wide, or when it is so low (a phone in
  /// landscape) that a bar at the bottom would take a fifth of it.
  bool _wantsSideBar(Size size) =>
      !_isTv && (size.width >= Breakpoints.expanded || (size.width >= Breakpoints.compact && size.height < 480));

  @override
  Widget build(BuildContext context) {
    final navigation = context.watch<NavigationProvider>();
    final activeDownloads = context.select<DownloadsProvider, int>((d) => d.activeCount);
    final barAtSide = _wantsSideBar(MediaQuery.sizeOf(context));
    navigation.barAtSide = barAtSide;
    _opened.add(navigation.currentTab);

    final content = IndexedStack(
      index: navigation.currentTab.index,
      children: [
        // IndexedStack keeps the hidden tabs alive. They must not take part in
        // D-pad traversal, or the focus can jump into an invisible tab.
        for (final MapEntry(key: tab, value: screen) in _screens.entries)
          ExcludeFocus(
            excluding: tab != navigation.currentTab,
            child: _opened.contains(tab) ? screen : const SizedBox.shrink(),
          ),
      ],
    );
    final bar = FocusScope(
      node: navigation.barFocusNode,
      child: _isTv
          ? NavigationBar(
              selectedIndex: navigation.order.indexOf(navigation.currentTab),
              onDestinationSelected: (index) => _onTabSelected(navigation.order[index]),
              destinations: [
                for (final tab in navigation.order)
                  NavigationDestination(icon: Icon(tab.icon), selectedIcon: Icon(tab.selectedIcon), label: tab.label),
              ],
            )
          : ReorderableTabBar(
              axis: barAtSide ? Axis.vertical : Axis.horizontal,
              tabs: navigation.order,
              selected: navigation.currentTab,
              badges: {AppTab.downloads: activeDownloads},
              onSelected: _onTabSelected,
              onReorder: navigation.moveTab,
            ),
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
        body: Row(
          children: [
            if (barAtSide) bar,
            // The key keeps the tabs' state when the bar changes place.
            Expanded(key: const ValueKey('content'), child: content),
          ],
        ),
        bottomNavigationBar: barAtSide ? null : bar,
      ),
    );
  }
}

/// Goes to the Descargas tab from anywhere.
void showDownloads(BuildContext context) {
  context.read<NavigationProvider>().setTab(AppTab.downloads);
  Navigator.popUntil(context, (route) => route.isFirst);
}
