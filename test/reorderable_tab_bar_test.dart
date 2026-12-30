import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tvflix/core/presentation/widgets/reorderable_tab_bar.dart';
import 'package:tvflix/core/providers/navigation_provider.dart';

void main() {
  group('NavigationProvider', () {
    test('default order puts Programas first and Directo second', () async {
      SharedPreferences.setMockInitialValues({});
      final nav = NavigationProvider(sharedPreferences: await SharedPreferences.getInstance());
      expect(nav.order.take(2), [AppTab.programs, AppTab.live]);
      expect(nav.order.length, AppTab.values.length);
    });

    test('moveTab reorders and persists, following ReorderableListView semantics', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final nav = NavigationProvider(sharedPreferences: prefs);

      nav.moveTab(1, 0); // Directo to the front
      expect(nav.order.first, AppTab.live);

      nav.moveTab(0, 3); // dragging forward: newIndex counts the removed item
      expect(nav.order[2], AppTab.live);

      final reloaded = NavigationProvider(sharedPreferences: prefs);
      expect(reloaded.order, nav.order);
    });

    test('orders saved with the old RTVE tab still work without it', () async {
      SharedPreferences.setMockInitialValues({
        'tab_order': ['rtve', 'live', 'programs'],
      });
      final nav = NavigationProvider(sharedPreferences: await SharedPreferences.getInstance());
      expect(nav.order.where({AppTab.live, AppTab.programs}.contains), [AppTab.live, AppTab.programs]);
      expect(nav.order.toSet(), AppTab.values.toSet());
    });

    test('unknown or missing saved tabs are tolerated', () async {
      SharedPreferences.setMockInitialValues({
        'tab_order': ['series', 'does_not_exist', 'live'],
      });
      final nav = NavigationProvider(sharedPreferences: await SharedPreferences.getInstance());
      expect(nav.order.where({AppTab.live, AppTab.series}.contains), [AppTab.series, AppTab.live]);
      expect(nav.order.toSet(), AppTab.values.toSet());
      expect(nav.order, hasLength(AppTab.values.length));
    });

    test('a tab added in a later version goes next to the one it follows, not at the end', () async {
      SharedPreferences.setMockInitialValues({
        'tab_order': ['favorites', 'documentaries', 'live', 'programs', 'news', 'series', 'downloads', 'settings'],
      });
      final nav = NavigationProvider(sharedPreferences: await SharedPreferences.getInstance());
      expect(nav.order.take(4), [AppTab.favorites, AppTab.documentaries, AppTab.films, AppTab.live]);
      expect(nav.order.last, AppTab.settings);
    });
  });

  testWidgets('long press + drag moves a tab; a plain tap selects it', (tester) async {
    var tabs = List.of(AppTab.values);
    AppTab selected = AppTab.programs;

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: const SizedBox.expand(),
            bottomNavigationBar: ReorderableTabBar(
              tabs: tabs,
              selected: selected,
              onSelected: (tab) => setState(() => selected = tab),
              onReorder: (oldIndex, newIndex) => setState(() {
                if (newIndex > oldIndex) newIndex -= 1;
                tabs.insert(newIndex, tabs.removeAt(oldIndex));
              }),
            ),
          ),
        ),
      ),
    );

    // Tap selects
    await tester.tap(find.text('Noticias'));
    await tester.pump();
    expect(selected, AppTab.news);

    // Long press on "Directo" (2nd) and drag it left, past "Programas"
    final gesture = await tester.startGesture(tester.getCenter(find.text('Directo')));
    await tester.pump(const Duration(milliseconds: 700));
    await gesture.moveBy(const Offset(-80, 0));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.moveBy(const Offset(-80, 0));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(tabs.first, AppTab.live);
    expect(tabs[1], AppTab.programs);
  });
}
