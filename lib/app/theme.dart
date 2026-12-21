import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Visual identity of 狐吃, taken from 小狐狸: sakura pink hair and tails,
/// a cream-and-gold kimono, shrine vermilion. One fixed colour per nutrient
/// is used consistently across rings, bars and charts.
abstract final class AppColors {
  static const seed = Color(0xFFD14D7E); // sakura rose
  static const blossom = Color(0xFFFFDCE7); // pale petal, behind the mascot
  static const gold = Color(0xFFE2A93B); // kimono gold
  static const calories = Color(0xFFD14D7E);
  static const protein = Color(0xFF3F7D6E); // tea green
  static const fat = Color(0xFFD9A441); // roasted amber
  static const carbs = Color(0xFF5B7DB1); // indigo wash
  static const weight = Color(0xFF7A5C8E); // plum
  static const bodyFat = Color(0xFFB8684F);

  static const cardLight = Colors.white;
  static const cardDark = Color(0xFF2A2125);

  /// WCAG contrast ratio of two opaque colours.
  static double contrast(Color a, Color b) {
    final x = a.computeLuminance(), y = b.computeLuminance();
    return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
  }

  /// [c] with the same hue, lightened or darkened just enough to be read as
  /// text (4.5:1) on a card of the current theme. Bars and rings keep [c].
  static Color text(BuildContext context, Color c) =>
      readable(c, Theme.of(context).brightness);

  static Color readable(Color c, Brightness b) => _readable[(c, b)] ??= () {
    final dark = b == Brightness.dark;
    final card = dark ? cardDark : cardLight;
    var hsl = HSLColor.fromColor(c);
    while (contrast(hsl.toColor(), card) < 4.5) {
      final l = hsl.lightness + (dark ? 0.02 : -0.02);
      if (l <= 0 || l >= 1) break;
      hsl = hsl.withLightness(l);
    }
    return hsl.toColor();
  }();
  static final _readable = <(Color, Brightness), Color>{};
}

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.seed,
    brightness: brightness,
    // Keep the pink as vivid as the character's hair.
    dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
    surface: dark ? const Color(0xFF1E171A) : const Color(0xFFFFF8F9),
  ).copyWith(
    // The generated text colour on pink buttons and chips is hard to read.
    onSecondaryContainer: dark ? const Color(0xFFFFD9E3) : const Color(0xFF5C1734),
  );
  final card = dark ? AppColors.cardDark : AppColors.cardLight;
  // The default selected icon colour nearly vanishes on the pink indicator.
  final navIcon = WidgetStateProperty.resolveWith(
    (states) => IconThemeData(
      size: 24,
      color: states.contains(WidgetState.selected)
          ? scheme.onPrimaryContainer
          : scheme.onSurfaceVariant,
    ),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    fontFamilyFallback: const [
      'Microsoft JhengHei UI',
      'Microsoft JhengHei',
      'Noto Sans TC',
      'PingFang TC',
    ],
    cardTheme: CardThemeData(
      color: card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? const Color(0xFF352A2E) : const Color(0xFFFCEEF2),
      isDense: true,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: scheme.primary, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: scheme.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: scheme.error, width: 1.6),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: card,
      indicatorColor: scheme.primaryContainer,
      iconTheme: navIcon,
      height: 64,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: card,
      indicatorColor: scheme.primaryContainer,
      selectedIconTheme: navIcon.resolve({WidgetState.selected}),
      unselectedIconTheme: navIcon.resolve({}),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      side: BorderSide(color: scheme.outlineVariant),
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant.withValues(alpha: 0.5),
      space: 1,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
