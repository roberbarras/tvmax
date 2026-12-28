import 'package:flutter/material.dart';
import '../../entities/content_source.dart';

/// Colors with a fixed meaning across the app.
abstract final class AppColors {
  static const accent = Color(0xFFFF9800);
  static const background = Color(0xFF121214);
  static const surface = Color(0xFF1C1C20);
  static const surfaceHigh = Color(0xFF27272C);
  static const downloaded = Color(0xFF1E88E5);
  static const success = Color(0xFF2E7D32);
  static const danger = Color(0xFFE53935);
  static const neutral = Color(0xFF546E7A);

  static Color source(ContentSource source) => switch (source) {
        ContentSource.atresplayer => const Color(0xFFE65100),
        ContentSource.rtve => const Color(0xFFC8102E),
        ContentSource.mediaset => const Color(0xFF00A651),
      };
}

abstract final class AppTheme {
  static ThemeData get dark {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.accent,
      brightness: Brightness.dark,
    ).copyWith(
      primary: AppColors.accent,
      onPrimary: Colors.black,
      surface: AppColors.background,
      surfaceContainerLow: AppColors.surface,
      surfaceContainer: AppColors.surface,
      surfaceContainerHigh: AppColors.surfaceHigh,
      error: AppColors.danger,
    );
    final rounded = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.background,
      // Clearly visible from the sofa, for D-pad and keyboard users.
      focusColor: AppColors.accent.withValues(alpha: 0.28),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: rounded,
      ),
      dialogTheme: DialogThemeData(backgroundColor: AppColors.surfaceHigh, shape: rounded),
      bottomSheetTheme: const BottomSheetThemeData(backgroundColor: AppColors.surfaceHigh),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.surfaceHigh,
        contentTextStyle: TextStyle(color: Colors.white),
        actionTextColor: AppColors.accent,
      ),
      listTileTheme: ListTileThemeData(shape: rounded),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.accent,
        linearTrackColor: Colors.white12,
      ),
      dividerTheme: const DividerThemeData(color: Colors.white10, space: 1),
    );
  }
}
