import 'package:flutter/material.dart';

/// Chooses between the videos that play in TVMax and the ones that only do at
/// the provider's, or says that all of them are of the second kind.
class WhereToWatch extends StatelessWidget {
  final String provider;

  /// Over the second list, how those are watched.
  final String notice;
  final int here;
  final int outside;
  final bool showOutside;
  final ValueChanged<bool> onChanged;

  /// Of each button, to reach them from elsewhere.
  final ({FocusNode here, FocusNode outside})? focusNodes;

  const WhereToWatch({
    super.key,
    required this.provider,
    required this.notice,
    required this.here,
    required this.outside,
    required this.showOutside,
    required this.onChanged,
    this.focusNodes,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (here > 0)
            Wrap(
              spacing: 8,
              children: [
                for (final (value, label) in [(false, 'Se ven aquí ($here)'), (true, 'En $provider ($outside)')])
                  ChoiceChip(
                    label: Text(label),
                    focusNode: value ? focusNodes?.outside : focusNodes?.here,
                    selected: showOutside == value,
                    onSelected: (_) => onChanged(value),
                  ),
              ],
            ),
          if (showOutside)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                notice,
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }
}
