import 'package:flutter/material.dart';
import '../layout.dart';

/// Shows [builder] as a sheet from the bottom on phones, and as a dialog on
/// tablets, TVs and desktops. The content scrolls if it doesn't fit.
Future<T?> showAdaptiveSheet<T>(BuildContext context, {required WidgetBuilder builder, double maxWidth = 560}) {
  if (Breakpoints.isCompact(context)) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => SafeArea(child: SingleChildScrollView(child: builder(context))),
    );
  }
  return showDialog<T>(
    context: context,
    builder: (context) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: SingleChildScrollView(child: builder(context)),
      ),
    ),
  );
}

/// One option among several, with the current one marked and focused.
Future<T?> showOptions<T>(
  BuildContext context, {
  required String title,
  required List<T> options,
  required String Function(T option) labelOf,
  String? Function(T option)? detailOf,
  T? selected,
}) {
  final focused = selected == null ? 0 : options.indexOf(selected).clamp(0, options.length);
  return showAdaptiveSheet<T>(
    context,
    maxWidth: 420,
    builder: (context) => Padding(
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(title, style: Theme.of(context).textTheme.titleLarge),
          ),
          for (final (index, option) in options.indexed)
            ListTile(
              autofocus: index == focused,
              selected: option == selected,
              title: Text(labelOf(option)),
              subtitle: switch (detailOf?.call(option)) { final detail? => Text(detail), null => null },
              trailing: option == selected ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(context, option),
            ),
        ],
      ),
    ),
  );
}
