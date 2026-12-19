import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Curated reading & browsing themes for Orbixa.
enum OrbixaThemeMode {
  dark('Dark', 'Gengar shadow'),
  light('Light', 'Daylight poison'),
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

/// Orbixa visual theme. Dark mode follows Gengar: shadow violet, poison
/// lilac, and a crimson eye accent.
class OrbixaTheme {
  static const Color deepVoid = Color(0xFF120818);
  static const Color plumSurface = Color(0xFF1C1030);
  static const Color plumCard = Color(0xFF2A1846);
  static const Color gengarEye = Color(0xFFFF4D6A);
  static const Color gengarLilac = Color(0xFFC084FC);
  static const Color celestialGold = gengarEye;
  static const Color starlightText = Color(0xFFF6F1FF);
  static const Color lavenderMuted = Color(0xFFCDB8E6);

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
      primary: gengarEye,
      onPrimary: const Color(0xFF2A0610),
      primaryContainer: const Color(0xFF5C1634),
      onPrimaryContainer: const Color(0xFFFFD6E2),
      secondary: gengarLilac,
      onSecondary: const Color(0xFF2A1048),
      secondaryContainer: const Color(0xFF3A2460),
      onSecondaryContainer: const Color(0xFFF4E8FF),
      tertiary: const Color(0xFFB794F4),
      surface: plumSurface,
      surfaceContainerLowest: deepVoid,
      surfaceContainerLow: const Color(0xFF160C26),
      surfaceContainer: const Color(0xFF221436),
      surfaceContainerHigh: plumCard,
      surfaceContainerHighest: const Color(0xFF342056),
      onSurface: starlightText,
      onSurfaceVariant: lavenderMuted,
      outline: const Color(0xFF5A4578),
      outlineVariant: const Color(0xFF3A2854),
      error: const Color(0xFFFF6B8A),
      shadow: const Color(0xFF07030E),
    );

    return _buildTheme(
      brightness: Brightness.dark,
      scheme: scheme,
      scaffoldBg: deepVoid,
      appBarBg: plumSurface,
      cardBg: plumCard,
      borderColor: const Color(0x403A2854),
      semanticColors: OrbixaThemeColors(
        greentext: const Color(0xFF9BE07A),
        statPillBg: const Color(0xFF2A1846),
        statPillFg: lavenderMuted,
        quoteHighlightBg: gengarEye.withValues(alpha: 0.16),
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
      primary: gengarEye,
      onPrimary: oledBlack,
      primaryContainer: const Color(0xFF4A1028),
      secondary: gengarLilac,
      onSecondary: oledBlack,
      secondaryContainer: const Color(0xFF241433),
      surface: oledSurface,
      onSurface: starlightText,
      onSurfaceVariant: oledMuted,
      surfaceContainerHighest: oledCard,
      outline: oledBorder,
      error: const Color(0xFFFF6B8A),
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
        quoteHighlightBg: gengarEye.withValues(alpha: 0.16),
      ),
    );
  }

  static ThemeData light() {
    const bg = Color(0xFFF6F1FB);
    const surface = Color(0xFFFFFBFF);
    const card = Color(0xFFFFFBFF);
    const cardAlt = Color(0xFFF0E7F8);
    const ink = Color(0xFF22142E);
    const muted = Color(0xFF645672);
    const accent = Color(0xFFC2185B);
    const border = Color(0xFFE4D7EF);

    final scheme = ColorScheme.light(
      primary: accent,
      onPrimary: Colors.white,
      secondary: const Color(0xFF7C3AED),
      onSecondary: Colors.white,
      secondaryContainer: const Color(0xFFEDE4FB),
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
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
    );
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: borderColor),
    );

    final baseType = brightness == Brightness.dark
        ? Typography.material2021(colorScheme: scheme).white
        : Typography.material2021(colorScheme: scheme).black;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      textTheme: baseType.copyWith(
        titleLarge: baseType.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          height: 1.15,
        ),
        titleMedium: baseType.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          height: 1.2,
        ),
        titleSmall: baseType.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
        bodyLarge: baseType.bodyLarge?.copyWith(height: 1.4),
        bodyMedium: baseType.bodyMedium?.copyWith(height: 1.4),
        labelLarge: baseType.labelLarge?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: 0.1,
        ),
      ),
      scaffoldBackgroundColor: scaffoldBg,
      extensions: [semanticColors],
      splashFactory: InkRipple.splashFactory,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: ZoomPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: appBarBg,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: cardBg,
        elevation: 0,
        shape: shape.copyWith(side: BorderSide(color: borderColor)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHigh,
        hintStyle: TextStyle(color: scheme.onSurfaceVariant),
        border: fieldBorder,
        enabledBorder: fieldBorder,
        focusedBorder: fieldBorder.copyWith(
          borderSide: BorderSide(color: scheme.primary, width: 1.4),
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
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        selectedTileColor: scheme.primary.withValues(alpha: 0.1),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
        subtitleTextStyle: TextStyle(
          color: scheme.onSurfaceVariant,
          fontSize: 12.5,
          height: 1.3,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          minimumSize: const Size(48, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(20)),
          ),
          elevation: 0,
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
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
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
        elevation: 0,
        height: 68,
        indicatorColor: scheme.primary.withValues(alpha: 0.22),
        indicatorShape: const StadiumBorder(),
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
        selectedColor: scheme.primary.withValues(alpha: 0.22),
        labelStyle: TextStyle(color: scheme.onSurface, fontSize: 12),
        side: BorderSide(color: borderColor),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardBg,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(24)),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cardBg,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dividerColor: borderColor,
    );
  }
}

/// Platform motion: bounce on iPhone and iPad, stretch on Android.
class OrbixaScrollBehavior extends MaterialScrollBehavior {
  const OrbixaScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    switch (getPlatform(context)) {
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
        return child;
      case TargetPlatform.android:
      case TargetPlatform.fuchsia:
      case TargetPlatform.linux:
      case TargetPlatform.windows:
        return StretchingOverscrollIndicator(
          axisDirection: details.direction,
          child: child,
        );
    }
  }
}
