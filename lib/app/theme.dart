import 'package:flutter/material.dart';

/// Orbixa visual theme inspired by the Golden Celestial Compass icon.
class OrbixaTheme {
  static const Color deepVoid = Color(0xFF0E0818);
  static const Color plumSurface = Color(0xFF1A102B);
  static const Color plumCard = Color(0xFF24173B);
  static const Color celestialGold = Color(0xFFF2C57C);
  static const Color starlightText = Color(0xFFF6F1E7);
  static const Color lavenderMuted = Color(0xFFB3A5CC);

  static ThemeData dark() {
    final scheme = ColorScheme.dark(
      primary: celestialGold,
      onPrimary: deepVoid,
      secondary: const Color(0xFFD49E54),
      onSecondary: deepVoid,
      surface: plumSurface,
      onSurface: starlightText,
      onSurfaceVariant: lavenderMuted,
      surfaceContainerHighest: plumCard,
      outline: const Color(0xFF3E2D5C),
      error: const Color(0xFFFF6B7A),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: deepVoid,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      appBarTheme: const AppBarTheme(
        backgroundColor: plumSurface,
        foregroundColor: starlightText,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: plumCard,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFF352452)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: plumSurface,
        hintStyle: const TextStyle(color: lavenderMuted),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF352452)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF352452)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: celestialGold, width: 1.5),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: plumSurface,
          foregroundColor: lavenderMuted,
          selectedBackgroundColor: celestialGold.withValues(alpha: 0.2),
          selectedForegroundColor: celestialGold,
          side: const BorderSide(color: Color(0xFF352452)),
        ),
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: lavenderMuted,
        textColor: starlightText,
        subtitleTextStyle: TextStyle(color: lavenderMuted, fontSize: 12.5),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: celestialGold,
          foregroundColor: deepVoid,
          minimumSize: const Size(48, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: plumCard,
        contentTextStyle: TextStyle(color: starlightText),
        behavior: SnackBarBehavior.floating,
      ),
      switchTheme: SwitchThemeData(
        materialTapTargetSize: MaterialTapTargetSize.padded,
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return celestialGold;
          }
          return lavenderMuted;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return celestialGold.withValues(alpha: 0.35);
          }
          return plumCard;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return celestialGold.withValues(alpha: 0.6);
          }
          return const Color(0xFF3E2D5C);
        }),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: plumSurface,
        indicatorColor: celestialGold.withValues(alpha: 0.2),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const IconThemeData(color: celestialGold);
          }
          return const IconThemeData(color: lavenderMuted);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const TextStyle(
              color: celestialGold,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            );
          }
          return const TextStyle(color: lavenderMuted, fontSize: 11);
        }),
      ),
      navigationRailTheme: const NavigationRailThemeData(
        backgroundColor: plumSurface,
        indicatorColor: celestialGold,
        selectedIconTheme: IconThemeData(color: deepVoid),
        unselectedIconTheme: IconThemeData(color: lavenderMuted),
        selectedLabelTextStyle: TextStyle(
          color: celestialGold,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelTextStyle: TextStyle(color: lavenderMuted, fontSize: 11),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: plumCard,
        selectedColor: celestialGold.withValues(alpha: 0.25),
        labelStyle: const TextStyle(color: starlightText, fontSize: 12),
        side: const BorderSide(color: Color(0xFF3E2D5C)),
      ),
      dividerColor: const Color(0xFF352452),
    );
  }
}
