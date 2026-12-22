import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Makes [child] work the same with a finger, a mouse, a keyboard or a remote:
/// tap / OK runs [onTap], long press / holding OK runs [onLongPress], and the
/// focused item is highlighted.
class TvFocusWrapper extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Menu button of the remote (or M): jumps to the navigation bar.
  final VoidCallback? onMenu;
  final double scaleFactor;
  final double borderRadius;
  final FocusNode? focusNode;
  final bool autofocus;

  /// Read aloud by screen readers instead of the content.
  final String? semanticLabel;

  const TvFocusWrapper({
    super.key,
    required this.child,
    required this.onTap,
    this.onLongPress,
    this.onMenu,
    this.scaleFactor = 1.04,
    this.borderRadius = 12,
    this.focusNode,
    this.autofocus = false,
    this.semanticLabel,
  });

  @override
  State<TvFocusWrapper> createState() => _TvFocusWrapperState();
}

class _TvFocusWrapperState extends State<TvFocusWrapper> {
  static const _longPress = Duration(milliseconds: 500);

  bool _focused = false;
  bool _hovered = false;
  Timer? _longPressTimer;
  bool _longPressed = false;

  // True only if this node saw the key-down. Prevents a stray key-up (e.g. the
  // release of an OK press that moved focus here) from triggering onTap.
  bool _keyDownSeen = false;

  @override
  void dispose() {
    _longPressTimer?.cancel();
    super.dispose();
  }

  void _onFocusChange(bool focused) {
    if (!focused) {
      _longPressTimer?.cancel();
      _keyDownSeen = false;
    }
    setState(() => _focused = focused);
  }

  static final _okKeys = {
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.gameButtonA,
  };

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (_okKeys.contains(key)) {
      if (event is KeyDownEvent) {
        _keyDownSeen = true;
        _longPressed = false;
        _longPressTimer?.cancel();
        if (widget.onLongPress != null) {
          _longPressTimer = Timer(_longPress, () {
            _longPressed = true;
            widget.onLongPress!();
          });
        }
      } else if (event is KeyUpEvent) {
        _longPressTimer?.cancel();
        final wasDown = _keyDownSeen;
        _keyDownSeen = false;
        if (wasDown && !_longPressed) widget.onTap();
      }
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent &&
        widget.onMenu != null &&
        (key == LogicalKeyboardKey.contextMenu || key == LogicalKeyboardKey.keyM)) {
      widget.onMenu!();
      return KeyEventResult.handled;
    }
    // Arrows go on to the grid or to the normal focus traversal.
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Semantics(
      button: true,
      label: widget.semanticLabel,
      excludeSemantics: widget.semanticLabel != null,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          child: Focus(
            focusNode: widget.focusNode,
            autofocus: widget.autofocus,
            onFocusChange: _onFocusChange,
            onKeyEvent: _onKeyEvent,
            child: AnimatedScale(
              scale: _focused || _hovered ? widget.scaleFactor : 1,
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOut,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(widget.borderRadius),
                  border: _focused ? Border.all(color: color, width: 3) : null,
                ),
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
