import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Light is sepia with orange. Dark is AMOLED black with orange.
enum OrbixaThemeMode {
  dark('Dark', 'AMOLED'),
  light('Light', 'Sepia');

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

/// Two color schemes. iOS paints chrome with [OrbixaChrome].
class OrbixaTheme {
  static const Color orange = Color(0xFFFF7A18);
  static const Color orangeDeep = Color(0xFFA33A00);
  static const Color amoled = Color(0xFF000000);
  static const Color sepiaPaper = Color(0xFFF3E4CC);
  static const Color sepiaCard = Color(0xFFFFF6E8);

  /// Older call sites still use these names.
  static const Color deepVoid = amoled;
  static const Color plumSurface = Color(0xFF0A0A0A);
  static const Color plumCard = Color(0xFF141210);
  static const Color gengarEye = orange;
  static const Color celestialGold = orange;
  static const Color starlightText = Color(0xFFF6F1E8);
  static const Color lavenderMuted = Color(0xFFB7A89A);

  static ThemeData forMode(
    OrbixaThemeMode mode, {
    bool increasedContrast = false,
  }) {
    final data = switch (mode) {
      OrbixaThemeMode.dark => dark(),
      OrbixaThemeMode.light => light(),
    };
    if (!increasedContrast) return data;
    final scheme = data.colorScheme;
    final boosted = scheme.brightness == Brightness.dark
        ? scheme.copyWith(
            onSurface: Colors.white,
            onSurfaceVariant: const Color(0xFFE7DDD2),
            outline: const Color(0xFF8A7B6C),
          )
        : scheme.copyWith(
            primary: const Color(0xFF7A2E00),
            onSurface: const Color(0xFF1A1008),
            onSurfaceVariant: const Color(0xFF3E2E22),
            outline: const Color(0xFF6A5340),
          );
    return data.copyWith(colorScheme: boosted);
  }

  /// Debian uses the iPhone and iPad theme platform so scroll, pages, and
  /// controls match that GUI. Android and iOS keep their own platforms.
  static ThemeData forHost(ThemeData theme, {TargetPlatform? host}) {
    final current = host ?? defaultTargetPlatform;
    if (current != TargetPlatform.linux) return theme;
    return theme.copyWith(platform: TargetPlatform.iOS);
  }

  static ThemeData dark() {
    const muted = Color(0xFFB7A89A);
    const card = Color(0xFF141210);
    final scheme = ColorScheme.dark(
      primary: orange,
      onPrimary: const Color(0xFF2A1200),
      primaryContainer: const Color(0xFF4A2608),
      onPrimaryContainer: const Color(0xFFFFE2C8),
      secondary: const Color(0xFFFFB067),
      onSecondary: const Color(0xFF2A1200),
      secondaryContainer: const Color(0xFF2A1A10),
      onSecondaryContainer: const Color(0xFFFFE8D2),
      surface: amoled,
      surfaceContainerLowest: amoled,
      surfaceContainerLow: const Color(0xFF070707),
      surfaceContainer: const Color(0xFF10100E),
      surfaceContainerHigh: card,
      surfaceContainerHighest: const Color(0xFF1C1916),
      onSurface: starlightText,
      onSurfaceVariant: muted,
      outline: const Color(0xFF3A3228),
      outlineVariant: const Color(0xFF2A241C),
      error: const Color(0xFFFF6B4A),
      shadow: amoled,
    );

    return _buildTheme(
      brightness: Brightness.dark,
      scheme: scheme,
      scaffoldBg: amoled,
      cardBg: card,
      borderColor: const Color(0xFF2A241C),
      semanticColors: OrbixaThemeColors(
        greentext: const Color(0xFF8AD470),
        statPillBg: const Color(0xFF1A1612),
        statPillFg: muted,
        quoteHighlightBg: orange.withValues(alpha: 0.18),
      ),
    );
  }

  static ThemeData light() {
    const bg = sepiaPaper;
    const card = sepiaCard;
    const ink = Color(0xFF2C1E12);
    const muted = Color(0xFF5C4A3A);
    const border = Color(0xFFE4D2B4);
    final scheme = ColorScheme.light(
      primary: orangeDeep,
      onPrimary: const Color(0xFFFFF8F2),
      primaryContainer: const Color(0xFFFFD7B0),
      onPrimaryContainer: const Color(0xFF4A2200),
      secondary: const Color(0xFFC46A1A),
      onSecondary: const Color(0xFFFFF8F2),
      secondaryContainer: const Color(0xFFFFE8CC),
      onSecondaryContainer: const Color(0xFF4A2E12),
      surface: const Color(0xFFFBF3E6),
      surfaceContainerLowest: bg,
      surfaceContainerLow: const Color(0xFFF7EDDC),
      surfaceContainer: card,
      surfaceContainerHigh: const Color(0xFFFFF1DE),
      surfaceContainerHighest: const Color(0xFFFFE6C8),
      onSurface: ink,
      onSurfaceVariant: muted,
      outline: border,
      outlineVariant: const Color(0xFFEADCC6),
      error: const Color(0xFFB42318),
      shadow: const Color(0xFF3B2A1A),
    );

    return _buildTheme(
      brightness: Brightness.light,
      scheme: scheme,
      scaffoldBg: bg,
      cardBg: card,
      borderColor: border,
      semanticColors: OrbixaThemeColors(
        greentext: const Color(0xFF3E7A32),
        statPillBg: const Color(0xFFFFE6C8),
        statPillFg: muted,
        quoteHighlightBg: orangeDeep.withValues(alpha: 0.16),
      ),
    );
  }

  static ThemeData _buildTheme({
    required Brightness brightness,
    required ColorScheme scheme,
    required Color scaffoldBg,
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
        bodySmall: baseType.bodySmall?.copyWith(height: 1.35, fontSize: 12),
        labelSmall: baseType.labelSmall?.copyWith(fontSize: 12),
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
          TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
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
        minTileHeight: 48,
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
        backgroundColor: scheme.surface,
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
          borderRadius: BorderRadius.all(Radius.circular(28)),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cardBg,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        modalBarrierColor: Colors.black54,
      ),
      dividerColor: borderColor,
    );
  }
}

/// Bars and rails. The fill and edge use the theme colors on every platform.
class OrbixaChrome extends StatelessWidget {
  const OrbixaChrome({super.key, this.child, this.border, this.radius});

  final Widget? child;
  final Border? border;
  final BorderRadius? radius;

  /// iPhone, iPad, and Debian use the floating bar. Android keeps the same
  /// colors on a bar that sits on the bottom edge.
  static bool floats(BuildContext context) {
    final platform = Theme.of(context).platform;
    return platform == TargetPlatform.iOS ||
        platform == TargetPlatform.macOS ||
        platform == TargetPlatform.linux;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: radius,
        border: border ?? Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: child ?? const SizedBox.expand(),
    );
  }
}

/// Platform motion: bounce on iPhone and iPad, stretch on Android.
class OrbixaScrollBehavior extends MaterialScrollBehavior {
  const OrbixaScrollBehavior();

  /// Phone lists have no persistent scrollbar. Debian should not grow one.
  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }

  /// Debian scrolls like iPhone and iPad. Android keeps its own stretch.
  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    switch (getPlatform(context)) {
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
      case TargetPlatform.linux:
        return const BouncingScrollPhysics();
      case TargetPlatform.android:
      case TargetPlatform.fuchsia:
      case TargetPlatform.windows:
        return super.getScrollPhysics(context);
    }
  }

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    switch (getPlatform(context)) {
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
      case TargetPlatform.linux:
        return child;
      case TargetPlatform.android:
      case TargetPlatform.fuchsia:
      case TargetPlatform.windows:
        return StretchingOverscrollIndicator(
          axisDirection: details.direction,
          child: child,
        );
    }
  }
}
