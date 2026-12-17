import 'package:flutter/material.dart';

/// Curated reading & browsing themes for Orbixa.
enum OrbixaThemeMode {
  dark('Dark', 'Celestial plum'),
  light('Light', 'Clean daylight'),
  oled('OLED', 'True black'),
  sepia('Sepia', 'Warm low-contrast');

  const OrbixaThemeMode(this.label, this.subtitle);

  final String label;
  final String subtitle;
}

/// Semantic colors that adapt across Orbixa's curated themes.
@immutable
class OrbixaThemeColors extends ThemeExtension<OrbixaThemeColors> {
  const OrbixaThemeColors({
    required this.greentext,
    required this.statPillBg,
    required this.statPillFg,
    required this.quoteHighlightBg,
  });

  final Color greentext;
  final Color statPillBg;
  final Color statPillFg;
  final Color quoteHighlightBg;

  static OrbixaThemeColors of(BuildContext context) {
    return Theme.of(context).extension<OrbixaThemeColors>() ??
        const OrbixaThemeColors(
          greentext: Color(0xFF8FD175),
          statPillBg: Color(0x33B3A5CC),
          statPillFg: Color(0xFFB3A5CC),
          quoteHighlightBg: Color(0x33F2C57C),
        );
  }

  @override
  OrbixaThemeColors copyWith({
    Color? greentext,
    Color? statPillBg,
    Color? statPillFg,
    Color? quoteHighlightBg,
  }) {
    return OrbixaThemeColors(
      greentext: greentext ?? this.greentext,
      statPillBg: statPillBg ?? this.statPillBg,
      statPillFg: statPillFg ?? this.statPillFg,
      quoteHighlightBg: quoteHighlightBg ?? this.quoteHighlightBg,
    );
  }

  @override
  OrbixaThemeColors lerp(ThemeExtension<OrbixaThemeColors>? other, double t) {
    if (other is! OrbixaThemeColors) return this;
    return OrbixaThemeColors(
      greentext: Color.lerp(greentext, other.greentext, t) ?? greentext,
      statPillBg: Color.lerp(statPillBg, other.statPillBg, t) ?? statPillBg,
      statPillFg: Color.lerp(statPillFg, other.statPillFg, t) ?? statPillFg,
      quoteHighlightBg:
          Color.lerp(quoteHighlightBg, other.quoteHighlightBg, t) ??
          quoteHighlightBg,
    );
  }
}

/// Orbixa visual theme inspired by the Golden Celestial Compass icon.
class OrbixaTheme {
  static const Color deepVoid = Color(0xFF0E0818);
  static const Color plumSurface = Color(0xFF1A102B);
  static const Color plumCard = Color(0xFF24173B);
  static const Color celestialGold = Color(0xFFF2C57C);
  static const Color starlightText = Color(0xFFF6F1E7);
  static const Color lavenderMuted = Color(0xFFB3A5CC);

  static ThemeData forMode(OrbixaThemeMode mode) {
    return switch (mode) {
      OrbixaThemeMode.dark => dark(),
      OrbixaThemeMode.light => light(),
      OrbixaThemeMode.oled => oled(),
      OrbixaThemeMode.sepia => sepia(),
    };
  }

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

    return _buildTheme(
      brightness: Brightness.dark,
      scheme: scheme,
      scaffoldBg: deepVoid,
      appBarBg: plumSurface,
      cardBg: plumCard,
      borderColor: const Color(0xFF352452),
      semanticColors: OrbixaThemeColors(
        greentext: const Color(0xFF8FD175),
        statPillBg: plumSurface.withValues(alpha: 0.72),
        statPillFg: lavenderMuted,
        quoteHighlightBg: celestialGold.withValues(alpha: 0.16),
      ),
    );
  }

  static ThemeData oled() {
    const oledBlack = Color(0xFF000000);
    const oledSurface = Color(0xFF0A0A0D);
    const oledCard = Color(0xFF121217);
    const oledMuted = Color(0xFFA09BAE);
    const oledBorder = Color(0xFF24242E);

    final scheme = ColorScheme.dark(
      primary: celestialGold,
      onPrimary: oledBlack,
      secondary: const Color(0xFFD49E54),
      onSecondary: oledBlack,
      surface: oledSurface,
      onSurface: starlightText,
      onSurfaceVariant: oledMuted,
      surfaceContainerHighest: oledCard,
      outline: oledBorder,
      error: const Color(0xFFFF6B7A),
    );

    return _buildTheme(
      brightness: Brightness.dark,
      scheme: scheme,
      scaffoldBg: oledBlack,
      appBarBg: oledBlack,
      cardBg: oledCard,
      borderColor: oledBorder,
      semanticColors: OrbixaThemeColors(
        greentext: const Color(0xFF8AD470),
        statPillBg: const Color(0xFF1A1A22),
        statPillFg: oledMuted,
        quoteHighlightBg: celestialGold.withValues(alpha: 0.15),
      ),
    );
  }

  static ThemeData light() {
    const bg = Color(0xFFF6F5F9);
    const surface = Color(0xFFFFFFFF);
    const card = Color(0xFFFFFFFF);
    const cardAlt = Color(0xFFEDEAF3);
    const ink = Color(0xFF1B1626);
    const muted = Color(0xFF5D556E);
    const accent = Color(0xFF966113);
    const border = Color(0xFFDAD4E5);

    final scheme = ColorScheme.light(
      primary: accent,
      onPrimary: Colors.white,
      secondary: const Color(0xFF6B538C),
      onSecondary: Colors.white,
      surface: surface,
      onSurface: ink,
      onSurfaceVariant: muted,
      surfaceContainerHighest: cardAlt,
      outline: border,
      error: const Color(0xFFC62828),
    );

    return _buildTheme(
      brightness: Brightness.light,
      scheme: scheme,
      scaffoldBg: bg,
      appBarBg: surface,
      cardBg: card,
      borderColor: border,
      semanticColors: OrbixaThemeColors(
        greentext: const Color(0xFF2E7D32),
        statPillBg: cardAlt,
        statPillFg: muted,
        quoteHighlightBg: accent.withValues(alpha: 0.12),
      ),
    );
  }

  static ThemeData sepia() {
    const bg = Color(0xFFEBE4D5);
    const surface = Color(0xFFF2ECE0);
    const card = Color(0xFFF5EFE3);
    const cardAlt = Color(0xFFE0D7C5);
    const ink = Color(0xFF3A352C);
    const muted = Color(0xFF6B6457);
    const accent = Color(0xFF8C5D18);
    const border = Color(0xFFCFC5B1);

    final scheme = ColorScheme.light(
      primary: accent,
      onPrimary: const Color(0xFFFBF8F1),
      secondary: const Color(0xFF6B6457),
      onSecondary: const Color(0xFFFBF8F1),
      surface: surface,
      onSurface: ink,
      onSurfaceVariant: muted,
      surfaceContainerHighest: cardAlt,
      outline: border,
      error: const Color(0xFFA9382D),
    );

    return _buildTheme(
      brightness: Brightness.light,
      scheme: scheme,
      scaffoldBg: bg,
      appBarBg: surface,
      cardBg: card,
      borderColor: border,
      semanticColors: OrbixaThemeColors(
        greentext: const Color(0xFF4F7732),
        statPillBg: cardAlt,
        statPillFg: muted,
        quoteHighlightBg: accent.withValues(alpha: 0.14),
      ),
    );
  }

  static ThemeData _buildTheme({
    required Brightness brightness,
    required ColorScheme scheme,
    required Color scaffoldBg,
    required Color appBarBg,
    required Color cardBg,
    required Color borderColor,
    required OrbixaThemeColors semanticColors,
  }) {
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffoldBg,
      extensions: [semanticColors],
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      appBarTheme: AppBarTheme(
        backgroundColor: appBarBg,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: cardBg,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: borderColor),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        hintStyle: TextStyle(color: scheme.onSurfaceVariant),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: scheme.surface,
          foregroundColor: scheme.onSurfaceVariant,
          selectedBackgroundColor: scheme.primary.withValues(alpha: 0.2),
          selectedForegroundColor: scheme.primary,
          side: BorderSide(color: borderColor),
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: scheme.onSurfaceVariant,
        textColor: scheme.onSurface,
        subtitleTextStyle: TextStyle(
          color: scheme.onSurfaceVariant,
          fontSize: 12.5,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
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
      snackBarTheme: SnackBarThemeData(
        backgroundColor: cardBg,
        contentTextStyle: TextStyle(color: scheme.onSurface),
        behavior: SnackBarBehavior.floating,
      ),
      switchTheme: SwitchThemeData(
        materialTapTargetSize: MaterialTapTargetSize.padded,
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.primary;
          }
          return scheme.onSurfaceVariant;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.primary.withValues(alpha: 0.35);
          }
          return cardBg;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.primary.withValues(alpha: 0.6);
          }
          return borderColor;
        }),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: appBarBg,
        indicatorColor: scheme.primary.withValues(alpha: 0.2),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: scheme.primary);
          }
          return IconThemeData(color: scheme.onSurfaceVariant);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return TextStyle(
              color: scheme.primary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            );
          }
          return TextStyle(color: scheme.onSurfaceVariant, fontSize: 12);
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: appBarBg,
        indicatorColor: scheme.primary,
        selectedIconTheme: IconThemeData(color: scheme.onPrimary),
        unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
        selectedLabelTextStyle: TextStyle(
          color: scheme.primary,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelTextStyle: TextStyle(
          color: scheme.onSurfaceVariant,
          fontSize: 11,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: cardBg,
        selectedColor: scheme.primary.withValues(alpha: 0.25),
        labelStyle: TextStyle(color: scheme.onSurface, fontSize: 12),
        side: BorderSide(color: borderColor),
      ),
      dividerColor: borderColor,
    );
  }
}
