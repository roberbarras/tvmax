import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Search box over a grid, made to be used with a remote too.
class SearchField extends StatefulWidget {
  final String hint;
  final TextEditingController controller;
  final FocusNode focusNode;

  /// Told a moment after the last key, or at once when the text is cleared.
  final ValueChanged<String> onSearch;

  /// Done typing, or holding down: goes to the first result.
  final VoidCallback onFocusFirst;

  /// Down goes back to the result that had the focus.
  final VoidCallback onFocusLast;

  const SearchField({
    super.key,
    required this.hint,
    required this.controller,
    required this.focusNode,
    required this.onSearch,
    required this.onFocusFirst,
    required this.onFocusLast,
  });

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  Timer? _debounce;
  Timer? _holdTimer;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    _debounce?.cancel();
    _holdTimer?.cancel();
    super.dispose();
  }

  String _text = '';

  void _onTextChanged() {
    final text = widget.controller.text;
    if (text == _text) return; // Only the cursor moved.
    _text = text;
    _debounce?.cancel();
    if (text.isEmpty) return widget.onSearch('');
    _debounce = Timer(const Duration(milliseconds: 250), () => widget.onSearch(text));
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.arrowDown) return KeyEventResult.ignored;
    if (event is KeyDownEvent) {
      _holdTimer?.cancel();
      _holdTimer = Timer(const Duration(milliseconds: 500), widget.onFocusFirst);
    } else if (event is KeyUpEvent && (_holdTimer?.isActive ?? false)) {
      _holdTimer!.cancel();
      widget.onFocusLast();
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: TextField(
            controller: widget.controller,
            focusNode: widget.focusNode,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => widget.onFocusFirst(),
            decoration: InputDecoration(
              hintText: widget.hint,
              filled: true,
              isDense: true,
              prefixIcon: const Icon(Icons.search),
              suffixIcon: ValueListenableBuilder(
                valueListenable: widget.controller,
                builder: (_, value, _) => value.text.isEmpty
                    ? const SizedBox.shrink()
                    : IconButton(
                        tooltip: 'Borrar búsqueda',
                        icon: const Icon(Icons.close),
                        onPressed: widget.controller.clear,
                      ),
              ),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
            ),
          ),
        ),
      );
}
