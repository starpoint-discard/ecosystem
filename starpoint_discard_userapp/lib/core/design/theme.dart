// CupertinoPageTransitionsBuilder lives in the cupertino library, not material.
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'tokens.g.dart';

/// Builds the app theme from the generated Figma tokens.
///
/// The Figma design is dark: 126 of the 134 screens sit on [SpdColors.background]
/// with white type. Dark is therefore the real theme rather than an afterthought,
/// and [light] exists so the system setting is still honoured.
abstract final class SpdTheme {
  static ThemeData get dark => _build(Brightness.dark);
  static ThemeData get light => _build(Brightness.light);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: isDark ? SpdColors.textPrimary : SpdColors.background,
      onPrimary: isDark ? SpdColors.background : SpdColors.textPrimary,
      secondary: SpdColors.categoryHousehold,
      onSecondary: SpdColors.background,
      surface: isDark ? SpdColors.background : const Color(0xFFFFFFFF),
      onSurface: isDark ? SpdColors.textPrimary : SpdColors.background,
      surfaceContainerHighest: isDark
          ? SpdColors.surface
          : const Color(0xFFF4F4F5),
      outline: isDark ? SpdColors.textTertiary : SpdColors.neutral150,
      error: SpdColors.danger,
      onError: SpdColors.background,
    );

    final text = _textTheme(scheme.onSurface);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      canvasColor: scheme.surface,
      textTheme: text,
      fontFamily: 'Inter',
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        foregroundColor: scheme.onSurface,
        titleTextStyle: SpdText.headlineMedium.copyWith(
          color: scheme.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerHighest,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SpdRadius.r15),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(style: _primaryButton(scheme)),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: _primaryButton(scheme),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: _baseButton(scheme).copyWith(
          foregroundColor: WidgetStatePropertyAll(scheme.onSurface),
          side: WidgetStatePropertyAll(BorderSide(color: scheme.outline)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: scheme.onSurface,
          textStyle: SpdText.bodyMedium,
          minimumSize: const Size(0, 48),
        ),
      ),
      inputDecorationTheme: _inputTheme(scheme),
      dividerTheme: DividerThemeData(
        color: scheme.outline.withValues(alpha: 0.24),
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: scheme.surfaceContainerHighest,
        contentTextStyle: SpdText.bodyMedium.copyWith(color: scheme.onSurface),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SpdRadius.r12),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerHighest,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(SpdRadius.r20),
          ),
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }

  static ButtonStyle _baseButton(ColorScheme scheme) => ButtonStyle(
    // 48dp minimum keeps every control above the accessible touch target size.
    minimumSize: const WidgetStatePropertyAll(Size.fromHeight(52)),
    textStyle: WidgetStatePropertyAll(SpdText.titleMedium),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SpdRadius.r12),
      ),
    ),
    elevation: const WidgetStatePropertyAll(0),
  );

  static ButtonStyle _primaryButton(ColorScheme scheme) =>
      _baseButton(scheme).copyWith(
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? scheme.onSurface.withValues(alpha: 0.12)
              : scheme.primary,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? scheme.onSurface.withValues(alpha: 0.38)
              : scheme.onPrimary,
        ),
      );

  static InputDecorationTheme _inputTheme(ColorScheme scheme) {
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(SpdRadius.r12),
          borderSide: BorderSide(color: color, width: width),
        );
    return InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHighest,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: SpdSpacing.s16,
        vertical: SpdSpacing.s16,
      ),
      hintStyle: SpdText.bodyLarge.copyWith(color: SpdColors.textTertiary),
      labelStyle: SpdText.bodyMedium.copyWith(color: scheme.onSurface),
      enabledBorder: border(Colors.transparent),
      focusedBorder: border(scheme.primary, 2),
      errorBorder: border(scheme.error),
      focusedErrorBorder: border(scheme.error, 2),
      errorStyle: SpdText.labelMedium.copyWith(color: scheme.error),
    );
  }

  static TextTheme _textTheme(Color color) {
    TextStyle c(TextStyle s) => s.copyWith(color: color);
    return TextTheme(
      displayLarge: c(SpdText.display),
      displayMedium: c(SpdText.headlineLarge),
      headlineLarge: c(SpdText.headlineLarge),
      headlineMedium: c(SpdText.headlineMedium),
      headlineSmall: c(SpdText.headlineSmall),
      titleLarge: c(SpdText.titleLarge),
      titleMedium: c(SpdText.titleMedium),
      titleSmall: c(SpdText.titleSmall),
      bodyLarge: c(SpdText.bodyLarge),
      bodyMedium: c(SpdText.bodyMedium),
      bodySmall: c(SpdText.bodySmall),
      labelLarge: c(SpdText.labelLarge),
      labelMedium: c(SpdText.labelMedium),
      labelSmall: c(SpdText.labelSmall),
    );
  }
}

/// Waste stream identity, shared by both apps and matched to the Figma
/// "Waste Types" screen so a stream looks the same everywhere it appears.
enum WasteStream {
  household('Household Waste', SpdColors.categoryHousehold),
  bulky('Bulky Waste', SpdColors.categoryBulky),
  industrial('Industrial Waste', SpdColors.categoryIndustrial),
  agricultural('Agricultural Waste', SpdColors.categoryAgricultural);

  const WasteStream(this.label, this.accent);

  final String label;
  final Color accent;

  static WasteStream? fromSlug(String slug) {
    for (final value in values) {
      if (value.name == slug) return value;
    }
    return null;
  }
}
