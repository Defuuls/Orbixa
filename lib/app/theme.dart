import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Light is white. Dark is black. Both use the X reader palette.
enum OrbixaThemeMode {
  dark('Dark', 'Black'),
  light('Light', 'White');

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
          statPillBg: Color(0x332F3336),
          statPillFg: Color(0xFF71767B),
          quoteHighlightBg: Color(0x331D9BF0),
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
  static const Color accent = Color(0xFF1D9BF0);
  static const Color amoled = Color(0xFF000000);
  static const Color lightCanvas = Color(0xFFFFFFFF);
  static const Color darkText = Color(0xFFE7E9EA);
  static const Color darkMuted = Color(0xFF71767B);
  static const Color darkHairline = Color(0xFF2F3336);
  static const Color lightText = Color(0xFF0F1419);
  static const Color lightMuted = Color(0xFF536471);
  static const Color lightHairline = Color(0xFFEFF3F4);
  static const Color lightFill = Color(0xFFF7F9F9);
  static const Color darkFill = Color(0xFF16181C);

  /// Older call sites still use these names. Structural accent is blue.
  static const Color orange = accent;
  static const Color orangeDeep = Color(0xFF1A8CD8);
  static const Color sepiaPaper = lightCanvas;
  static const Color sepiaCard = lightCanvas;
  static const Color deepVoid = amoled;
  static const Color plumSurface = Color(0xFF000000);
  static const Color plumCard = darkFill;
  static const Color gengarEye = accent;
  static const Color celestialGold = accent;
  static const Color starlightText = darkText;
  static const Color lavenderMuted = darkMuted;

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
            onSurfaceVariant: const Color(0xFFD6D9DB),
            outline: const Color(0xFF8B98A5),
          )
        : scheme.copyWith(
            primary: const Color(0xFF0B6FBF),
            onSurface: Colors.black,
            onSurfaceVariant: const Color(0xFF2F3336),
            outline: const Color(0xFF536471),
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
    final scheme = ColorScheme.dark(
      primary: accent,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFF0A3A5C),
      onPrimaryContainer: darkText,
      secondary: darkMuted,
      onSecondary: darkText,
      secondaryContainer: darkFill,
      onSecondaryContainer: darkText,
      surface: amoled,
      surfaceContainerLowest: amoled,
      surfaceContainerLow: const Color(0xFF080808),
      surfaceContainer: darkFill,
      surfaceContainerHigh: darkFill,
      surfaceContainerHighest: darkHairline,
      onSurface: darkText,
      onSurfaceVariant: darkMuted,
      outline: darkHairline,
      outlineVariant: darkHairline,
      error: const Color(0xFFF4212E),
      shadow: amoled,
    );

    return _buildTheme(
      brightness: Brightness.dark,
      scheme: scheme,
      scaffoldBg: amoled,
      cardBg: amoled,
      borderColor: darkHairline,
      semanticColors: OrbixaThemeColors(
        greentext: const Color(0xFF8AD470),
        statPillBg: darkFill,
        statPillFg: darkMuted,
        quoteHighlightBg: accent.withValues(alpha: 0.18),
      ),
    );
  }

  static ThemeData light() {
    final scheme = ColorScheme.light(
      primary: accent,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFE8F5FD),
      onPrimaryContainer: lightText,
      secondary: lightMuted,
      onSecondary: Colors.white,
      secondaryContainer: lightHairline,
      onSecondaryContainer: lightText,
      surface: lightCanvas,
      surfaceContainerLowest: lightCanvas,
      surfaceContainerLow: lightFill,
      surfaceContainer: lightCanvas,
      surfaceContainerHigh: lightFill,
      surfaceContainerHighest: lightHairline,
      onSurface: lightText,
      onSurfaceVariant: lightMuted,
      outline: lightHairline,
      outlineVariant: lightHairline,
      error: const Color(0xFFB42318),
      shadow: const Color(0xFF0F1419),
    );

    return _buildTheme(
      brightness: Brightness.light,
      scheme: scheme,
      scaffoldBg: lightCanvas,
      cardBg: lightCanvas,
      borderColor: lightHairline,
      semanticColors: OrbixaThemeColors(
        greentext: const Color(0xFF3E7A32),
        statPillBg: lightHairline,
        statPillFg: lightMuted,
        quoteHighlightBg: accent.withValues(alpha: 0.14),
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
    final pill = StadiumBorder(side: BorderSide(color: borderColor));
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(999),
      borderSide: BorderSide.none,
    );

    final baseType = brightness == Brightness.dark
        ? Typography.material2021(colorScheme: scheme).white
        : Typography.material2021(colorScheme: scheme).black;

    final body = (baseType.bodyMedium ?? const TextStyle()).copyWith(
      fontSize: 15,
      fontWeight: FontWeight.w400,
      height: 1.33,
      color: scheme.onSurface,
    );
    final name = body.copyWith(fontWeight: FontWeight.w700);
    final meta = body.copyWith(
      fontSize: 15,
      fontWeight: FontWeight.w400,
      color: scheme.onSurfaceVariant,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      textTheme: baseType.copyWith(
        titleLarge: name.copyWith(
          fontSize: 20,
          letterSpacing: -0.4,
          height: 1.15,
        ),
        titleMedium: name.copyWith(fontSize: 17, height: 1.2),
        titleSmall: name,
        bodyLarge: body,
        bodyMedium: body,
        bodySmall: meta.copyWith(fontSize: 13, height: 1.3),
        labelSmall: meta.copyWith(fontSize: 13, height: 1.2),
        labelLarge: name.copyWith(fontSize: 15, letterSpacing: 0),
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
        backgroundColor: scaffoldBg,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: name.copyWith(fontSize: 17),
      ),
      cardTheme: CardThemeData(
        color: cardBg,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: const RoundedRectangleBorder(),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHigh,
        hintStyle: TextStyle(color: scheme.onSurfaceVariant, fontSize: 15),
        border: fieldBorder,
        enabledBorder: fieldBorder,
        focusedBorder: fieldBorder.copyWith(
          borderSide: BorderSide(color: scheme.primary, width: 1.4),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 10,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: scheme.surface,
          foregroundColor: scheme.onSurfaceVariant,
          selectedBackgroundColor: scheme.onSurface.withValues(alpha: 0.08),
          selectedForegroundColor: scheme.onSurface,
          side: BorderSide(color: borderColor),
        ),
      ),
      listTileTheme: ListTileThemeData(
        minTileHeight: 48,
        iconColor: scheme.onSurfaceVariant,
        textColor: scheme.onSurface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        selectedTileColor: scheme.onSurface.withValues(alpha: 0.06),
        shape: const RoundedRectangleBorder(),
        subtitleTextStyle: TextStyle(
          color: scheme.onSurfaceVariant,
          fontSize: 13,
          height: 1.3,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.brightness == Brightness.dark
              ? scheme.onSurface
              : scheme.onSurface,
          foregroundColor: scheme.brightness == Brightness.dark
              ? scheme.surface
              : scheme.surface,
          minimumSize: const Size(48, 36),
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: const StadiumBorder(),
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
          foregroundColor: scheme.primary,
          minimumSize: const Size(48, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: const StadiumBorder(),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: scheme.surfaceContainer,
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
        height: 56,
        indicatorColor: Colors.transparent,
        indicatorShape: const StadiumBorder(),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: scheme.onSurface);
          }
          return IconThemeData(color: scheme.onSurfaceVariant);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return TextStyle(
              color: scheme.onSurface,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            );
          }
          return TextStyle(color: scheme.onSurfaceVariant, fontSize: 12);
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surface,
        indicatorColor: scheme.onSurface.withValues(alpha: 0.08),
        selectedIconTheme: IconThemeData(color: scheme.onSurface),
        unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
        selectedLabelTextStyle: TextStyle(
          color: scheme.onSurface,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
        unselectedLabelTextStyle: TextStyle(
          color: scheme.onSurfaceVariant,
          fontSize: 12,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surface,
        selectedColor: scheme.onSurface.withValues(alpha: 0.08),
        labelStyle: TextStyle(color: scheme.onSurface, fontSize: 13),
        side: BorderSide(color: borderColor),
        shape: pill,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainer,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainer,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        modalBarrierColor: Colors.black54,
      ),
      dividerColor: borderColor,
      dividerTheme: DividerThemeData(
        color: borderColor,
        thickness: 1,
        space: 1,
      ),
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

/// Circular identity used on catalog and thread rows.
class OrbixaIdentityMark extends StatelessWidget {
  const OrbixaIdentityMark({super.key, required this.label, this.size = 40});

  final String label;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final trimmed = label.trim();
    final glyph = trimmed.isEmpty
        ? '?'
        : trimmed.characters.first.toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        shape: BoxShape.circle,
      ),
      child: Text(
        glyph,
        style: TextStyle(
          color: colors.onSurface,
          fontSize: size * 0.4,
          fontWeight: FontWeight.w700,
          height: 1,
        ),
      ),
    );
  }
}

/// X-style capsule used for catalog and thread refresh pills.
class OrbixaUpdateCapsule extends StatelessWidget {
  const OrbixaUpdateCapsule({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon = Icons.arrow_upward_rounded,
  });

  final String label;
  final VoidCallback onPressed;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.brightness == Brightness.dark
          ? colors.onSurface
          : colors.onSurface,
      elevation: 0,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: colors.surface),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: colors.surface,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
