// CupertinoPageTransitionsBuilder lives in the cupertino library, not material.
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tokens.g.dart';

/// Builds the app theme from the authored design tokens.
///
/// The product is dark first, so [dark] is the real theme rather than an
/// afterthought. [light] is a full peer rather than a courtesy: it is built from
/// [SpdPalette.light], every role in it is contrast checked by the gate in
/// tools/figma-sync, and it renders correctly wherever a screen reads its colours
/// from the palette instead of from the static [SpdColors].
///
/// Both are now reachable. The condition this file used to state, that screens
/// had to stop reading [SpdColors] directly before the app could follow the
/// system, has been met: every reference to it outside this file and the
/// generated tokens is gone, so each screen takes its colours from
/// `context.spd` and follows whatever [SpdThemeController] resolves to.
abstract final class SpdTheme {
  static ThemeData get dark => _build(SpdPalette.dark, Brightness.dark);
  static ThemeData get light => _build(SpdPalette.light, Brightness.light);

  /// The palette for a brightness, for the handful of places that have a
  /// brightness but no [BuildContext] to ask.
  static SpdPalette paletteFor(Brightness brightness) =>
      brightness == Brightness.dark ? SpdPalette.dark : SpdPalette.light;

  /// How the status and navigation bars should look under a given brightness.
  ///
  /// Lives here, beside the themes, rather than next to the widget that applies
  /// it, so the app bar theme below and [SpdSystemBars] cannot disagree about
  /// it. Getting this wrong is not subtle: white status bar icons over the light
  /// palette hide the clock and the battery completely.
  static SystemUiOverlayStyle overlayStyle(Brightness brightness) {
    final palette = paletteFor(brightness);
    // Icons have to contrast with what is behind them, so they are the
    // opposite of the theme.
    final icons = brightness == Brightness.dark
        ? Brightness.light
        : Brightness.dark;
    return SystemUiOverlayStyle(
      // Transparent so content can run under the status bar, which every
      // screen in this product is laid out for.
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: icons,
      // iOS words this one the other way round: it describes the background
      // behind the icons rather than the icons themselves.
      statusBarBrightness: brightness,
      systemNavigationBarColor: palette.background,
      systemNavigationBarIconBrightness: icons,
      systemNavigationBarDividerColor: palette.background,
    );
  }

  static ThemeData _build(SpdPalette p, Brightness brightness) {
    final scheme = ColorScheme(
      brightness: brightness,
      primary: p.primary,
      onPrimary: p.primaryText,
      primaryContainer: p.primaryMuted,
      onPrimaryContainer: p.primary,
      secondary: p.accent,
      onSecondary: p.accentText,
      surface: p.background,
      onSurface: p.textPrimary,
      onSurfaceVariant: p.textSecondary,
      surfaceContainerLowest: p.surfaceSunken,
      surfaceContainer: p.surface,
      surfaceContainerHighest: p.surfaceRaised,
      outline: p.border,
      outlineVariant: p.divider,
      error: p.danger,
      onError: p.textInverse,
      errorContainer: p.dangerMuted,
      onErrorContainer: p.danger,
      scrim: p.scrim,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.background,
      canvasColor: p.background,
      textTheme: _textTheme(p),
      fontFamily: 'Inter',
      splashFactory: InkSparkle.splashFactory,
      // Components read their colours from here, so a screen can be themed by
      // asking the context rather than by branching on brightness itself.
      extensions: <ThemeExtension<dynamic>>[_SpdPaletteExtension(p)],
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        foregroundColor: p.textPrimary,
        titleTextStyle: SpdText.headlineSmall.copyWith(color: p.textPrimary),
        // Stated rather than inferred. An app bar with no explicit style
        // guesses one from its own background colour, and this one is
        // transparent, so the guess is made against nothing and comes out
        // wrong in one theme or the other.
        systemOverlayStyle: overlayStyle(brightness),
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SpdRadius.r20),
          side: BorderSide(color: p.border),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(style: _primaryButton(p)),
      elevatedButtonTheme: ElevatedButtonThemeData(style: _primaryButton(p)),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: _baseButton().copyWith(
          foregroundColor: WidgetStatePropertyAll(p.textPrimary),
          side: WidgetStatePropertyAll(BorderSide(color: p.borderStrong)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.primary,
          textStyle: SpdText.titleSmall,
          minimumSize: const Size(0, 48),
        ),
      ),
      inputDecorationTheme: _inputTheme(p),
      dividerTheme: DividerThemeData(color: p.divider, space: 1, thickness: 1),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.surfaceRaised,
        contentTextStyle: SpdText.bodyMedium.copyWith(color: p.textPrimary),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SpdRadius.r16),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(SpdRadius.r28),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surfaceRaised,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SpdRadius.r24),
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: p.primary,
        thumbColor: p.primary,
        inactiveTrackColor: p.border,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.primary,
        linearTrackColor: p.border,
        circularTrackColor: p.border,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.selected) ? p.primaryText : p.textTertiary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.primary : p.surfaceRaised,
        ),
        trackOutlineColor: WidgetStatePropertyAll(p.border),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.surface,
        side: BorderSide(color: p.border),
        labelStyle: SpdText.labelMedium.copyWith(color: p.textSecondary),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SpdRadius.r999),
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

  static ButtonStyle _baseButton() => ButtonStyle(
    // 52dp keeps every control comfortably above the accessible touch target.
    minimumSize: const WidgetStatePropertyAll(Size.fromHeight(52)),
    textStyle: WidgetStatePropertyAll(SpdText.titleMedium),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SpdRadius.r16),
      ),
    ),
    elevation: const WidgetStatePropertyAll(0),
  );

  static ButtonStyle _primaryButton(SpdPalette p) => _baseButton().copyWith(
    backgroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? p.textPrimary.withValues(alpha: 0.12)
          : p.primary,
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? p.textPrimary.withValues(alpha: 0.38)
          : p.primaryText,
    ),
  );

  static InputDecorationTheme _inputTheme(SpdPalette p) {
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(SpdRadius.r16),
          borderSide: BorderSide(color: color, width: width),
        );
    return InputDecorationTheme(
      filled: true,
      fillColor: p.surface,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: SpdSpacing.s16,
        vertical: SpdSpacing.s16,
      ),
      hintStyle: SpdText.bodyLarge.copyWith(color: p.textTertiary),
      labelStyle: SpdText.bodyMedium.copyWith(color: p.textSecondary),
      floatingLabelStyle: SpdText.labelMedium.copyWith(color: p.primary),
      enabledBorder: border(p.border),
      focusedBorder: border(p.primary, 2),
      errorBorder: border(p.danger),
      focusedErrorBorder: border(p.danger, 2),
      errorStyle: SpdText.labelMedium.copyWith(color: p.danger),
    );
  }

  static TextTheme _textTheme(SpdPalette p) {
    TextStyle c(TextStyle s, [Color? color]) =>
        s.copyWith(color: color ?? p.textPrimary);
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
      bodySmall: c(SpdText.bodySmall, p.textSecondary),
      labelLarge: c(SpdText.labelLarge),
      labelMedium: c(SpdText.labelMedium, p.textSecondary),
      labelSmall: c(SpdText.labelSmall, p.textTertiary),
    );
  }
}

/// Carries the active [SpdPalette] on [ThemeData.extensions].
///
/// The two palettes are fixed const sets rather than a continuum, so [lerp]
/// snaps at the halfway point instead of interpolating 35 roles. A theme switch
/// is a discrete change, and a half-interpolated palette is never a state worth
/// rendering.
@immutable
class _SpdPaletteExtension extends ThemeExtension<_SpdPaletteExtension> {
  const _SpdPaletteExtension(this.palette);

  final SpdPalette palette;

  @override
  ThemeExtension<_SpdPaletteExtension> copyWith({SpdPalette? palette}) =>
      _SpdPaletteExtension(palette ?? this.palette);

  @override
  ThemeExtension<_SpdPaletteExtension> lerp(
    covariant ThemeExtension<_SpdPaletteExtension>? other,
    double t,
  ) {
    if (other is! _SpdPaletteExtension) return this;
    return t < 0.5 ? this : other;
  }
}

/// Reads the active colour roles.
///
/// Prefer `context.spd.textPrimary` over `SpdColors.textPrimary` in anything new:
/// the former follows the theme, the latter is permanently the dark role.
extension SpdPaletteContext on BuildContext {
  SpdPalette get spd =>
      Theme.of(this).extension<_SpdPaletteExtension>()?.palette ??
      (Theme.of(this).brightness == Brightness.dark
          ? SpdPalette.dark
          : SpdPalette.light);
}

/// Waste stream identity, shared by both apps so a stream looks the same
/// everywhere it appears.
///
/// [accent] is the dark role, because an enum value has to be const and cannot
/// ask for the active theme. Use [accentIn] where the theme matters.
enum WasteStream {
  household('Household Waste', SpdColors.categoryHousehold),
  bulky('Bulky Waste', SpdColors.categoryBulky),
  industrial('Industrial Waste', SpdColors.categoryIndustrial),
  agricultural('Agricultural Waste', SpdColors.categoryAgricultural);

  const WasteStream(this.label, this.accent);

  final String label;
  final Color accent;

  /// The accent for this stream in the given theme.
  Color accentIn(SpdPalette p) => switch (this) {
    WasteStream.household => p.categoryHousehold,
    WasteStream.bulky => p.categoryBulky,
    WasteStream.industrial => p.categoryIndustrial,
    WasteStream.agricultural => p.categoryAgricultural,
  };

  static WasteStream? fromSlug(String slug) {
    for (final value in values) {
      if (value.name == slug) return value;
    }
    return null;
  }
}
