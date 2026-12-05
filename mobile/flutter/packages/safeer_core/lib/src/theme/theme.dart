import 'package:flutter/material.dart';

import 'palette.dart';

/// Bundled fonts (same Google Fonts versions as src/fonts): Inter for Latin text and all
/// numerals, Noto Sans Arabic for Arabic. Latin digits are used in both languages.
const interFamily = 'packages/safeer_core/Inter';
const arabicFamily = 'packages/safeer_core/NotoSansArabic';

ThemeData safeerTheme(Brightness brightness, {required bool arabic}) {
  final p = brightness == Brightness.dark ? SafeerPalette.dark : SafeerPalette.light;
  final dark = brightness == Brightness.dark;
  final selection = dark ? const Color(0xFF314C40) : const Color(0xFFE2EEE7);
  final scheme = ColorScheme(
    brightness: brightness,
    primary: dark ? p.accent : SafeerBrand.green,
    onPrimary: dark ? SafeerBrand.forest : Colors.white,
    secondary: dark ? const Color(0xFFC5D6CC) : SafeerBrand.support,
    onSecondary: dark ? SafeerBrand.forest : Colors.white,
    tertiary: SafeerBrand.orange,
    onTertiary: SafeerBrand.forest,
    error: p.errorInk,
    onError: p.errorBg,
    surface: p.paper,
    onSurface: p.ink,
    onSurfaceVariant: p.muted,
    outline: p.border,
    outlineVariant: p.border,
    surfaceContainerHighest: p.raised,
    surfaceContainerHigh: p.raised,
    surfaceContainer: p.paper,
    surfaceContainerLow: p.paper,
    surfaceContainerLowest: p.page,
  );
  // As on the website: Inter for Latin text and every numeral, Noto Sans Arabic for Arabic
  // letters (by per-glyph fallback). Arabic gets more line spacing.
  final height = arabic ? 1.6 : 1.35;
  const family = interFamily;
  const fallback = [arabicFamily];
  // Every style names the bundled fonts, so component themes (app bar, buttons, chips) use them too.
  TextStyle style(double size, FontWeight weight, [Color? color]) =>
      TextStyle(fontFamily: family, fontFamilyFallback: fallback, fontSize: size, fontWeight: weight, height: height, color: color ?? p.ink);
  final text = TextTheme(
    displaySmall: style(28, FontWeight.w700),
    headlineMedium: style(26, FontWeight.w700),
    headlineSmall: style(24, FontWeight.w600),
    titleLarge: style(20, FontWeight.w600),
    titleMedium: style(18, FontWeight.w600),
    titleSmall: style(16, FontWeight.w600),
    bodyLarge: style(16, FontWeight.w400),
    bodyMedium: style(16, FontWeight.w400),
    bodySmall: style(14, FontWeight.w400, p.muted),
    labelLarge: style(16, FontWeight.w500),
    labelMedium: style(14, FontWeight.w500),
    labelSmall: style(13, FontWeight.w500, p.muted),
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)); // D134: same 12px corners as the website
  final field = OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.border));
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.page,
    canvasColor: p.page,
    fontFamily: family,
    fontFamilyFallback: fallback,
    textTheme: text,
    extensions: [p],
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    appBarTheme: AppBarTheme(
      backgroundColor: p.page,
      foregroundColor: p.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: true,
      titleTextStyle: text.titleMedium,
    ),
    cardTheme: CardThemeData(color: p.paper, surfaceTintColor: Colors.transparent, elevation: 0, shape: shape.copyWith(side: BorderSide(color: p.border)), margin: EdgeInsets.zero),
    dividerTheme: DividerThemeData(color: p.border, space: 1, thickness: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.paper,
      border: field,
      enabledBorder: field,
      focusedBorder: field.copyWith(borderSide: BorderSide(color: dark ? p.accent : SafeerBrand.action, width: 2)),
      errorBorder: field.copyWith(borderSide: BorderSide(color: p.errorInk)),
      focusedErrorBorder: field.copyWith(borderSide: BorderSide(color: p.errorInk, width: 2)),
      labelStyle: style(16, FontWeight.w500, p.muted),
      floatingLabelStyle: style(16, FontWeight.w600, dark ? p.accent : SafeerBrand.green),
      hintStyle: style(16, FontWeight.w400, p.muted),
      errorStyle: style(13, FontWeight.w500, p.errorInk),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 48),
        backgroundColor: SafeerBrand.action,
        foregroundColor: Colors.white,
        textStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        shape: shape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48),
        foregroundColor: dark ? p.accent : SafeerBrand.green,
        side: BorderSide(color: dark ? p.accent.withValues(alpha: 0.55) : SafeerBrand.green.withValues(alpha: 0.4)),
        textStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        shape: shape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: dark ? p.accent : SafeerBrand.green, textStyle: text.labelLarge),
    ),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: p.ink)),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: dark ? p.paper : SafeerBrand.green,
      surfaceTintColor: Colors.transparent,
      indicatorColor: dark ? selection : const Color(0xFFF3E9D8),
      labelTextStyle: WidgetStatePropertyAll(text.labelMedium?.copyWith(color: dark ? p.ink : const Color(0xFFFCF9F3))),
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
        color: s.contains(WidgetState.selected)
            ? (dark ? p.ink : SafeerBrand.green)
            : (dark ? p.muted : const Color(0xFFC5D6CC)),
      )),
      height: 72,
    ),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: p.paper, surfaceTintColor: Colors.transparent, showDragHandle: true, dragHandleColor: p.muted),
    dialogTheme: DialogThemeData(backgroundColor: p.paper, surfaceTintColor: Colors.transparent, shape: shape),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, backgroundColor: dark ? p.raised : SafeerBrand.green, contentTextStyle: text.bodyMedium?.copyWith(color: Colors.white)),
    chipTheme: ChipThemeData(backgroundColor: p.paper, selectedColor: selection, side: BorderSide(color: p.border), labelStyle: text.labelMedium, shape: StadiumBorder(side: BorderSide(color: p.border))),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: dark ? p.accent : SafeerBrand.support),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(selectedBackgroundColor: selection, selectedForegroundColor: p.ink, foregroundColor: p.ink, side: BorderSide(color: p.border), minimumSize: const Size(48, 48)),
    ),
    listTileTheme: ListTileThemeData(iconColor: p.muted, textColor: p.ink, minVerticalPadding: 12),
  );
}
