import 'package:flutter/widgets.dart';

/// Window widths at which the layout changes, in logical pixels.
abstract final class Breakpoints {
  /// Phones in portrait: bottom bar, sheets from the bottom.
  static const compact = 600.0;

  /// From here there is room for the navigation at the side.
  static const expanded = 900.0;

  static bool isCompact(BuildContext context) => MediaQuery.sizeOf(context).width < compact;
}

/// Keeps text and forms at a readable width on wide windows.
class ContentWidth extends StatelessWidget {
  final double maxWidth;
  final Widget child;

  const ContentWidth({super.key, this.maxWidth = 760, required this.child});

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
      );
}
