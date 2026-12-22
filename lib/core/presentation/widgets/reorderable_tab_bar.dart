import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../providers/navigation_provider.dart';

/// Tab bar whose tabs can be reordered: long-press a tab, then drag it.
/// At the bottom of the window ([Axis.horizontal]) or at its left side.
/// Not used on Android TV, where a D-pad would make dragging confusing.
class ReorderableTabBar extends StatefulWidget {
  final List<AppTab> tabs;
  final AppTab selected;
  final ValueChanged<AppTab> onSelected;
  final void Function(int oldIndex, int newIndex) onReorder;
  final Axis axis;

  /// Number shown over a tab, such as the running downloads.
  final Map<AppTab, int> badges;

  const ReorderableTabBar({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
    required this.onReorder,
    this.axis = Axis.horizontal,
    this.badges = const {},
  });

  static const double minItemWidth = 76;
  static const double height = 72;
  static const double sideWidth = 104;

  @override
  State<ReorderableTabBar> createState() => _ReorderableTabBarState();
}

class _ReorderableTabBarState extends State<ReorderableTabBar> {
  final _scrollController = ScrollController();
  double _itemExtent = ReorderableTabBar.minItemWidth;

  bool get _horizontal => widget.axis == Axis.horizontal;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _showSelected());
  }

  @override
  void didUpdateWidget(ReorderableTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected || oldWidget.axis != widget.axis) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showSelected());
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// On a phone not every tab fits: bring the selected one into view.
  void _showSelected() {
    if (!mounted || !_scrollController.hasClients) return;
    final position = _scrollController.position;
    final center = (widget.tabs.indexOf(widget.selected) + 0.5) * _itemExtent;
    final target = (center - position.viewportDimension / 2).clamp(0.0, position.maxScrollExtent);
    if ((target - position.pixels).abs() < 1) return;
    _scrollController.animateTo(target, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainer,
      child: SafeArea(
        top: !_horizontal,
        right: _horizontal,
        child: SizedBox(
          height: _horizontal ? ReorderableTabBar.height : null,
          width: _horizontal ? null : ReorderableTabBar.sideWidth,
          child: LayoutBuilder(
            builder: (context, constraints) {
              _itemExtent = _horizontal
                  ? math.max(ReorderableTabBar.minItemWidth, constraints.maxWidth / widget.tabs.length)
                  : ReorderableTabBar.height;
              return ReorderableListView.builder(
                scrollController: _scrollController,
                scrollDirection: widget.axis,
                buildDefaultDragHandles: false,
                itemCount: widget.tabs.length,
                onReorder: widget.onReorder,
                proxyDecorator: (child, index, animation) => Material(
                  color: scheme.surfaceContainerHigh,
                  elevation: 6,
                  borderRadius: BorderRadius.circular(16),
                  child: child,
                ),
                itemBuilder: (context, index) {
                  final tab = widget.tabs[index];
                  return ReorderableDelayedDragStartListener(
                    key: ValueKey(tab),
                    index: index,
                    child: SizedBox(
                      width: _horizontal ? _itemExtent : ReorderableTabBar.sideWidth,
                      height: ReorderableTabBar.height,
                      child: _TabItem(
                        tab: tab,
                        selected: tab == widget.selected,
                        badge: widget.badges[tab] ?? 0,
                        onTap: () => widget.onSelected(tab),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

class _TabItem extends StatelessWidget {
  final AppTab tab;
  final bool selected;
  final int badge;
  final VoidCallback onTap;

  const _TabItem({required this.tab, required this.selected, required this.badge, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.onSurface : scheme.onSurfaceVariant;

    return Semantics(
      button: true,
      selected: selected,
      label: badge > 0 ? '${tab.label}, $badge en curso' : tab.label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 56,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? scheme.primary.withValues(alpha: 0.24) : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Badge(
                isLabelVisible: badge > 0,
                label: Text('$badge'),
                child: Icon(
                  selected ? tab.selectedIcon : tab.icon,
                  color: selected ? scheme.primary : color,
                  size: 24,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              // "Documentales" is a bit wider than the tab: smaller is better than cut.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  tab.label,
                  maxLines: 1,
                  // The bar has a fixed height: huge system text would not fit.
                  textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: color,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
