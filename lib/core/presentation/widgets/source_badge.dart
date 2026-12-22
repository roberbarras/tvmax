import 'package:flutter/material.dart';
import '../../entities/content_source.dart';
import '../theme/app_theme.dart';

/// Says which provider something comes from, now that they are all mixed.
class SourceBadge extends StatelessWidget {
  final ContentSource source;

  const SourceBadge(this.source, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(color: AppColors.source(source), borderRadius: BorderRadius.circular(4)),
        child: Text(
          source.label,
          maxLines: 1,
          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
        ),
      );
}
