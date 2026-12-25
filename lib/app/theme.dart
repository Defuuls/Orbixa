import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'orbixa_icons.dart';

/// Dark is true black. Light is crisp white. Accent is sky blue.
enum OrbixaThemeMode {
  system('Device', 'Follows your device', ThemeMode.system),
  dark('Dark', 'Black', ThemeMode.dark),
  light('Light', 'White', ThemeMode.light);

  const OrbixaThemeMode(this.label, this.subtitle, this.themeMode);

  final String label;
  final String subtitle;
  final ThemeMode themeMode;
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
          greentext: Color(0xFF8AD470),
          statPillBg: Color(0xFF16181C),
          statPillFg: Color(0xFF71767B),
          quoteHighlightBg: Color(0x291D9BF0),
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

/// High-contrast reader palettes. iOS paints chrome with [OrbixaChrome].
class OrbixaTheme {
  static const Color accentBlue = Color(0xFF1D9BF0);
  static const Color accentBlueDeep = Color(0xFF1A8CD8);

  /// The pink and violet of the neon launcher icon, for the brand mark and the
  /// selected tab. The deep cuts are for the light theme, to read on white.
  static const Color neonPink = Color(0xFFFF4FA8);
  static const Color neonPinkDeep = Color(0xFFC4006E);
  static const Color neonViolet = Color(0xFFA66BFF);
  static const Color neonVioletDeep = Color(0xFF6D28D9);

  /// The hot middle of a neon tube.
  static const Color neonCore = Color(0xFFFFE2F2);

  /// Behind the opening splash. The native launch screens use the same color, so
  /// the splash starts without a flash.
  static const Color splashGround = Color(0xFF0A0413);
  static const Color amoled = Color(0xFF000000);
  static const Color darkModule = Color(0xFF16181C);
  static const Color darkSearchFill = Color(0xFF202327);
  static const Color darkHairline = Color(0xFF2F3336);
  static const Color darkText = Color(0xFFE7E9EA);
  static const Color darkMuted = Color(0xFF71767B);

  static const Color lightCanvas = Color(0xFFFFFFFF);
  static const Color lightModule = Color(0xFFF7F9F9);
  static const Color lightSearchFill = Color(0xFFEFF3F4);
  static const Color lightHairline = Color(0xFFEFF3F4);
  static const Color lightText = Color(0xFF0F1419);
  static const Color lightMuted = Color(0xFF536471);

  /// How the selected tab's icon looks. Only the dark theme glows, because light
  /// around the icon shows as a smudge on white.
  static IconThemeData neonIcon(Brightness brightness, {double size = 24}) =>
      switch (brightness) {
        Brightness.dark => IconThemeData(
          color: neonPink,
          size: size,
          shadows: const [Shadow(color: neonPink, blurRadius: 10)],
        ),
        Brightness.light => IconThemeData(color: neonPinkDeep, size: size),
      };

  /// The bundled font, so text looks the same on every device.
  static const String fontFamily = 'Inter';

  static ThemeData forBrightness(
    Brightness brightness, {
    bool increasedContrast = false,
  }) {
    final data = forHost(switch (brightness) {
      Brightness.dark => dark(),
      Brightness.light => light(),
    });
    if (!increasedContrast) return data;
    final scheme = data.colorScheme;
    final boosted = scheme.brightness == Brightness.dark
        ? scheme.copyWith(
            onSurface: Colors.white,
            onSurfaceVariant: const Color(0xFFB6BDC2),
            outline: const Color(0xFF536471),
            outlineVariant: const Color(0xFF3E4448),
          )
        : scheme.copyWith(
            primary: const Color(0xFF0B6BB5),
            onSurface: Colors.black,
            onSurfaceVariant: const Color(0xFF364149),
            outline: const Color(0xFF8B98A5),
            outlineVariant: const Color(0xFFCFD9DE),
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

  /// Linux uses the iOS theme platform, so iPad chrome follows the real host.
  static bool usesIpadChrome(BuildContext context) {
    return !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.iOS &&
        MediaQuery.sizeOf(context).shortestSide >= 600;
  }

  static bool get showsApplePencilSettings =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static ThemeData dark() {
    final scheme = ColorScheme.dark(
      primary: accentBlue,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFF0C2D48),
      onPrimaryContainer: const Color(0xFFD6EEFF),
      secondary: accentBlue,
      onSecondary: Colors.white,
      secondaryContainer: darkModule,
      onSecondaryContainer: darkText,
      surface: amoled,
      surfaceContainerLowest: amoled,
      surfaceContainerLow: const Color(0xFF0A0A0A),
      surfaceContainer: darkModule,
      surfaceContainerHigh: darkSearchFill,
      surfaceContainerHighest: const Color(0xFF272B30),
      onSurface: darkText,
      onSurfaceVariant: darkMuted,
      outline: const Color(0xFF3E4448),
      outlineVariant: darkHairline,
      error: const Color(0xFFF4212E),
      shadow: amoled,
    );

    return _buildTheme(
      brightness: Brightness.dark,
      scheme: scheme,
      scaffoldBg: amoled,
      cardBg: darkModule,
      searchFill: darkSearchFill,
      borderColor: darkHairline,
      primaryButtonBg: const Color(0xFFEFF3F4),
      primaryButtonFg: lightText,
      semanticColors: OrbixaThemeColors(
        greentext: const Color(0xFF8AD470),
        statPillBg: darkModule,
        statPillFg: darkMuted,
        quoteHighlightBg: accentBlue.withValues(alpha: 0.16),
      ),
    );
  }

  static ThemeData light() {
    final scheme = ColorScheme.light(
      primary: accentBlue,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFE8F5FD),
      onPrimaryContainer: const Color(0xFF0B4F82),
      secondary: accentBlueDeep,
      onSecondary: Colors.white,
      secondaryContainer: lightSearchFill,
      onSecondaryContainer: lightText,
      surface: lightCanvas,
      surfaceContainerLowest: lightCanvas,
      surfaceContainerLow: lightModule,
      surfaceContainer: lightModule,
      surfaceContainerHigh: lightSearchFill,
      surfaceContainerHighest: const Color(0xFFE2E8EC),
      onSurface: lightText,
      onSurfaceVariant: lightMuted,
      outline: const Color(0xFFCFD9DE),
      outlineVariant: lightHairline,
      error: const Color(0xFFF4212E),
      shadow: const Color(0xFF0F1419),
    );

    return _buildTheme(
      brightness: Brightness.light,
      scheme: scheme,
      scaffoldBg: lightCanvas,
      cardBg: lightModule,
      searchFill: lightSearchFill,
      borderColor: lightHairline,
      primaryButtonBg: lightText,
      primaryButtonFg: Colors.white,
      semanticColors: OrbixaThemeColors(
        greentext: const Color(0xFF3E7A32),
        statPillBg: lightSearchFill,
        statPillFg: lightMuted,
        quoteHighlightBg: accentBlue.withValues(alpha: 0.12),
      ),
    );
  }

  static ThemeData _buildTheme({
    required Brightness brightness,
    required ColorScheme scheme,
    required Color scaffoldBg,
    required Color cardBg,
    required Color searchFill,
    required Color borderColor,
    required Color primaryButtonBg,
    required Color primaryButtonFg,
    required OrbixaThemeColors semanticColors,
  }) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(999),
      borderSide: const BorderSide(color: Colors.transparent),
    );

    final typography = Typography.material2021(colorScheme: scheme);
    final baseType =
        (brightness == Brightness.dark ? typography.white : typography.black)
            .apply(fontFamily: fontFamily);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: fontFamily,
      textTheme: baseType.copyWith(
        titleLarge: baseType.titleLarge?.copyWith(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          height: 1.2,
          color: scheme.onSurface,
        ),
        titleMedium: baseType.titleMedium?.copyWith(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          height: 1.25,
          color: scheme.onSurface,
        ),
        titleSmall: baseType.titleSmall?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.1,
          height: 1.3,
          color: scheme.onSurface,
        ),
        bodyLarge: baseType.bodyLarge?.copyWith(
          fontSize: 16,
          fontWeight: FontWeight.w400,
          letterSpacing: 0,
          height: 1.35,
          color: scheme.onSurface,
        ),
        bodyMedium: baseType.bodyMedium?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w400,
          letterSpacing: 0,
          height: 1.33,
          color: scheme.onSurface,
        ),
        bodySmall: baseType.bodySmall?.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w400,
          letterSpacing: 0,
          height: 1.33,
          color: scheme.onSurfaceVariant,
        ),
        labelMedium: baseType.labelMedium?.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w500,
          letterSpacing: 0,
          color: scheme.onSurfaceVariant,
        ),
        labelSmall: baseType.labelSmall?.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w400,
          letterSpacing: 0,
          color: scheme.onSurfaceVariant,
        ),
        labelLarge: baseType.labelLarge?.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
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
        // The bar is see-through, so Flutter can't tell that it is light and
        // would draw a white clock and battery on white.
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarBrightness: brightness,
          statusBarIconBrightness: brightness == Brightness.dark
              ? Brightness.light
              : Brightness.dark,
        ),
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          color: scheme.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        color: cardBg,
        elevation: 0,
        shape: shape.copyWith(side: BorderSide(color: borderColor)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: searchFill,
        hintStyle: TextStyle(
          fontFamily: fontFamily,
          color: scheme.onSurfaceVariant,
          fontSize: 15,
        ),
        prefixIconColor: scheme.onSurfaceVariant,
        suffixIconColor: scheme.onSurfaceVariant,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 10,
        ),
        border: fieldBorder,
        enabledBorder: fieldBorder,
        focusedBorder: fieldBorder.copyWith(
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: scheme.surface,
          foregroundColor: scheme.onSurfaceVariant,
          selectedBackgroundColor: scheme.onSurface.withValues(alpha: 0.12),
          selectedForegroundColor: scheme.onSurface,
          side: BorderSide(color: borderColor),
        ),
      ),
      listTileTheme: ListTileThemeData(
        minTileHeight: 48,
        iconColor: scheme.onSurfaceVariant,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        selectedTileColor: scheme.onSurface.withValues(alpha: 0.06),
        selectedColor: scheme.onSurface,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        subtitleTextStyle: TextStyle(
          fontFamily: fontFamily,
          color: scheme.onSurfaceVariant,
          fontSize: 13,
          height: 1.3,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primaryButtonBg,
          foregroundColor: primaryButtonFg,
          minimumSize: const Size(48, 44),
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: const StadiumBorder(),
          elevation: 0,
          textStyle: TextStyle(
            fontFamily: fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (_) => const Icon(OrbixaIcons.arrowBack),
        closeButtonIconBuilder: (_) => const Icon(OrbixaIcons.close),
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
          foregroundColor: scheme.onSurface,
          side: BorderSide(color: scheme.outline),
          shape: const StadiumBorder(),
          minimumSize: const Size(48, 44),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: cardBg,
        contentTextStyle: TextStyle(
          fontFamily: fontFamily,
          color: scheme.onSurface,
        ),
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(12)),
          side: BorderSide(color: borderColor),
        ),
      ),
      switchTheme: SwitchThemeData(
        materialTapTargetSize: MaterialTapTargetSize.padded,
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.white;
          }
          return scheme.onSurfaceVariant;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.primary;
          }
          return cardBg;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.transparent;
          }
          return borderColor;
        }),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        elevation: 0,
        height: 64,
        indicatorColor: Colors.transparent,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: scheme.onSurface);
          }
          return IconThemeData(color: scheme.onSurfaceVariant);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return TextStyle(
              fontFamily: fontFamily,
              color: scheme.onSurface,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            );
          }
          return TextStyle(
            fontFamily: fontFamily,
            color: scheme.onSurfaceVariant,
            fontSize: 12,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: Colors.transparent,
        useIndicator: true,
        indicatorColor: scheme.onSurface.withValues(alpha: 0.08),
        indicatorShape: const StadiumBorder(),
        selectedIconTheme: neonIcon(brightness),
        unselectedIconTheme: IconThemeData(
          color: scheme.onSurfaceVariant,
          size: 24,
        ),
        selectedLabelTextStyle: TextStyle(
          fontFamily: fontFamily,
          color: scheme.onSurface,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontFamily: fontFamily,
          color: scheme.onSurfaceVariant,
          fontSize: 12,
          fontWeight: FontWeight.w400,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: cardBg,
        selectedColor: scheme.onSurface,
        secondarySelectedColor: scheme.onSurface,
        labelStyle: TextStyle(
          fontFamily: fontFamily,
          color: scheme.onSurface,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        secondaryLabelStyle: TextStyle(
          fontFamily: fontFamily,
          color: scheme.surface,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
        side: BorderSide(color: borderColor),
        shape: const StadiumBorder(),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardBg,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(16)),
          side: BorderSide(color: borderColor),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cardBg,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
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

/// Bars and rails with subtle frosted glass translucency over scrolling content.
class OrbixaChrome extends StatelessWidget {
  const OrbixaChrome({
    super.key,
    this.child,
    this.border,
    this.radius,
    this.frosted = true,
  });

  final Widget? child;
  final Border? border;
  final BorderRadius? radius;
  final bool frosted;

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
    final isLight = colors.brightness == Brightness.light;
    final box = DecoratedBox(
      decoration: BoxDecoration(
        color: frosted
            ? colors.surface.withValues(alpha: isLight ? 0.96 : 0.94)
            : colors.surface,
        borderRadius: radius,
        border: border ?? Border(top: BorderSide(color: colors.outlineVariant)),
        boxShadow: isLight && radius != null
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.06),
                  blurRadius: 12,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: child ?? const SizedBox.expand(),
    );
    if (!frosted) return box;
    return ClipRRect(
      borderRadius: radius ?? BorderRadius.zero,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: box,
      ),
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
