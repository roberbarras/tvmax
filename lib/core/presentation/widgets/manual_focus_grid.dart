import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../layout.dart';

/// Poster grid that fits as many columns as the available width allows, with
/// its own arrow-key navigation: the default one can't reach items that are not
/// built yet, and a remote needs shortcuts to leave a list of hundreds.
///
/// Up/down at an edge wraps around; holding it leaves the grid ([onExitUp],
/// [onExitDown]). Left on the first column calls [onExitLeft] if there is one,
/// and otherwise wraps within the row, as right does.
class ManualFocusGrid<T> extends StatefulWidget {
  final List<T> items;
  final ScrollController scrollController;
  final Widget Function(BuildContext context, T item, FocusNode focusNode) itemBuilder;
  final VoidCallback? onExitUp;
  final VoidCallback? onExitDown;
  final VoidCallback? onExitLeft;

  const ManualFocusGrid({
    super.key,
    required this.items,
    required this.scrollController,
    required this.itemBuilder,
    this.onExitUp,
    this.onExitDown,
    this.onExitLeft,
  });

  @override
  State<ManualFocusGrid<T>> createState() => ManualFocusGridState<T>();
}

/// Column count and sizes for a given width.
class PosterGridMetrics {
  static const itemAspectRatio = 0.7;

  final int columns;
  final double spacing;
  final double padding;
  final double itemHeight;

  const PosterGridMetrics._(this.columns, this.spacing, this.padding, this.itemHeight);

  factory PosterGridMetrics.forWidth(double width) {
    final compact = width < Breakpoints.compact;
    final spacing = compact ? 10.0 : 16.0;
    final padding = compact ? 12.0 : 20.0;
    final available = math.max(width - padding * 2, 1.0);
    // Widest a poster can get: 3 columns on most phones, 5 on a TV.
    final maxItemWidth = compact ? 150.0 : 190.0;
    final columns = math.max(2, ((available + spacing) / (maxItemWidth + spacing)).ceil());
    final itemWidth = (available - (columns - 1) * spacing) / columns;
    return PosterGridMetrics._(columns, spacing, padding, itemWidth / itemAspectRatio);
  }

  double rowTop(int row) => padding + row * (itemHeight + spacing);
}

class ManualFocusGridState<T> extends State<ManualFocusGrid<T>> {
  static const _edgeHold = Duration(milliseconds: 500);

  final Map<int, FocusNode> _focusNodes = {};
  int _focusedIndex = 0;
  Timer? _edgeTimer;
  late PosterGridMetrics _metrics;

  @override
  void dispose() {
    _edgeTimer?.cancel();
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  FocusNode _node(int index) => _focusNodes.putIfAbsent(index, () {
        final node = FocusNode(debugLabel: 'GridItem $index');
        node.addListener(() {
          if (!node.hasFocus) return;
          _focusedIndex = index;
          _ensureVisible(index);
        });
        return node;
      });

  void _ensureVisible(int index) {
    if (!mounted || !widget.scrollController.hasClients) return;
    final position = widget.scrollController.position;
    final top = _metrics.rowTop(index ~/ _metrics.columns);
    final bottom = top + _metrics.itemHeight;

    var target = position.pixels;
    if (top < target + 5) {
      target = top - _metrics.padding;
    } else if (bottom > target + position.viewportDimension - 5) {
      target = bottom - position.viewportDimension + _metrics.padding;
    }
    target = target.clamp(0.0, position.maxScrollExtent);
    if ((target - position.pixels).abs() > 10) {
      widget.scrollController.animateTo(target, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    }
  }

  KeyEventResult _onKeyEvent(int index, KeyEvent event) {
    final key = event.logicalKey;
    final cols = _metrics.columns;
    final count = widget.items.length;
    final vertical = key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown;

    if (event is KeyUpEvent) {
      // Released before the hold time: it was a tap at the edge, so wrap.
      if (vertical && (_edgeTimer?.isActive ?? false)) {
        _edgeTimer!.cancel();
        key == LogicalKeyboardKey.arrowUp ? _wrapToBottom(index) : _focus(index % cols);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (vertical) {
      final up = key == LogicalKeyboardKey.arrowUp;
      final target = up ? index - cols : index + cols;
      final lastRow = (count - 1) ~/ cols;
      if (target >= 0 && target < count) {
        _focus(target); // Repeats while held, to go through long lists.
      } else if (!up && index ~/ cols < lastRow) {
        _focus(count - 1); // The last row is shorter than this one.
      } else if (event is KeyDownEvent) {
        _edgeTimer?.cancel();
        _edgeTimer = Timer(_edgeHold, () => up ? widget.onExitUp?.call() : widget.onExitDown?.call());
      }
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowRight) {
      final next = index + 1;
      _focus(next % cols == 0 || next >= count ? index - index % cols : next);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (index % cols != 0) {
        _focus(index - 1);
      } else if (widget.onExitLeft != null) {
        if (event is KeyDownEvent) widget.onExitLeft!();
      } else {
        _focus(math.min(index + cols - 1, count - 1));
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _focus(int index) {
    if (index < 0 || index >= widget.items.length) return;
    // Scroll first: an item that is not built yet can't take the focus.
    _ensureVisible(index);
    _node(index).requestFocus();
  }

  void _wrapToBottom(int index) {
    final cols = _metrics.columns;
    final count = widget.items.length;
    final candidate = (count - 1) ~/ cols * cols + index % cols;
    _focus(candidate < count ? candidate : count - 1);
  }

  /// Focuses the first item.
  void resetFocus() => _focus(0);

  /// Focuses the item that had it last.
  void restoreFocus() => _focus(_focusedIndex < widget.items.length ? _focusedIndex : 0);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _metrics = PosterGridMetrics.forWidth(constraints.maxWidth);
        return GridView.builder(
          controller: widget.scrollController,
          physics: const AlwaysScrollableScrollPhysics(), // pull to refresh works with few items
          padding: EdgeInsets.all(_metrics.padding),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: _metrics.columns,
            mainAxisExtent: _metrics.itemHeight,
            crossAxisSpacing: _metrics.spacing,
            mainAxisSpacing: _metrics.spacing,
          ),
          itemCount: widget.items.length,
          itemBuilder: (context, index) => Focus(
            // Only listens for the arrow keys bubbling up from the card. It must
            // NOT be focusable itself: otherwise D-pad traversal can land on it
            // (same rect as the card, no visible highlight) and OK does nothing.
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: (_, event) => _onKeyEvent(index, event),
            child: widget.itemBuilder(context, widget.items[index], _node(index)),
          ),
        );
      },
    );
  }
}
