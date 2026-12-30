/// The one theme of the phone app (T-5429): the Letflow colours and corners of
/// the web ([LetflowColors], generated) and the web's fonts. Screens read the
/// theme and write no colour of their own.
///
/// Mapping: background paper; cards paper-raised; text ink; main button current
/// with on-current; borders line-strong; errors danger; notices the tints.
/// The colour a company may set on the web is not applied here.
library;

import 'package:flutter/material.dart';

import 'tokens.g.dart';

/// Body and control text.
const String kLetflowFont = 'Onest';

/// Screen titles, as on the web.
const String kLetflowDisplayFont = 'Geologica';

/// Smallest touch target.
const double kTouchTarget = 48;

ThemeData letflowTheme(Brightness brightness) {
  final c = brightness == Brightness.dark ? kLetflowDark : kLetflowLight;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: c.current,
    onPrimary: c.onCurrent,
    primaryContainer: c.currentTint,
    onPrimaryContainer: c.ink,
    secondary: c.current,
    onSecondary: c.onCurrent,
    secondaryContainer: c.currentTint,
    onSecondaryContainer: c.ink,
    tertiary: c.warning,
    onTertiary: c.paperRaised,
    tertiaryContainer: c.warningTint,
    onTertiaryContainer: c.ink,
    error: c.danger,
    onError: c.paperRaised,
    errorContainer: c.dangerTint,
    onErrorContainer: c.ink,
    surface: c.paper,
    onSurface: c.ink,
    onSurfaceVariant: c.inkMuted,
    surfaceDim: c.paperSunken,
    surfaceBright: c.paperRaised,
    surfaceContainerLowest: c.paperRaised,
    surfaceContainerLow: c.paperRaised,
    surfaceContainer: c.paperRaised,
    surfaceContainerHigh: c.paperRaised,
    surfaceContainerHighest: c.paperSunken,
    outline: c.lineStrong,
    outlineVariant: c.line,
    scrim: c.scrim,
    inverseSurface: c.night,
    onInverseSurface: c.onNight,
    inversePrimary: c.currentOnNight,
    surfaceTint: c.paperRaised,
  );

  final base = ThemeData(
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: kLetflowFont,
    fontFamilyFallback: const ['Roboto'],
  );
  TextStyle? title(TextStyle? style) => style?.copyWith(
    fontFamily: kLetflowDisplayFont,
    fontFamilyFallback: const [kLetflowFont, 'Roboto'],
    fontWeight: FontWeight.w500,
  );
  final text = base.textTheme.apply(bodyColor: c.ink, displayColor: c.ink);
  final textTheme = text.copyWith(
    displayLarge: title(text.displayLarge),
    displayMedium: title(text.displayMedium),
    displaySmall: title(text.displaySmall),
    headlineLarge: title(text.headlineLarge),
    headlineMedium: title(text.headlineMedium),
    headlineSmall: title(text.headlineSmall),
    titleLarge: title(text.titleLarge),
  );

  final control = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(kRadiusMd),
  );
  const target = Size(kTouchTarget, kTouchTarget);
  OutlineInputBorder field(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(kRadiusMd),
        borderSide: BorderSide(color: color, width: width),
      );
  RoundedRectangleBorder panel(Color border) => RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(kRadiusLg),
    side: BorderSide(color: border),
  );

  return base.copyWith(
    textTheme: textTheme,
    scaffoldBackgroundColor: c.paper,
    canvasColor: c.paper,
    dividerColor: c.line,
    focusColor: c.focus.withValues(alpha: 0.24),
    // The web build would otherwise pick the compact desktop density.
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    appBarTheme: AppBarTheme(
      backgroundColor: c.paper,
      foregroundColor: c.ink,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      color: c.paperRaised,
      elevation: 0,
      shape: panel(c.lineStrong),
    ),
    dividerTheme: DividerThemeData(color: c.line),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: target, shape: control),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        minimumSize: target,
        shape: control,
        backgroundColor: c.paperRaised,
        foregroundColor: c.current,
        side: BorderSide(color: c.lineStrong),
        elevation: 0,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: target,
        shape: control,
        foregroundColor: c.current,
        side: BorderSide(color: c.lineStrong),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: target, shape: control),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: target),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: c.paperRaised,
      border: field(c.lineStrong),
      enabledBorder: field(c.lineStrong),
      focusedBorder: field(c.current, 2),
      errorBorder: field(c.danger),
      focusedErrorBorder: field(c.danger, 2),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.paperRaised,
      selectedColor: c.currentTint,
      side: BorderSide(color: c.lineStrong),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.paperRaised,
      shape: panel(c.lineStrong),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.paperRaised,
      modalBackgroundColor: c.paperRaised,
      modalBarrierColor: c.scrim,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.night,
      contentTextStyle: TextStyle(fontFamily: kLetflowFont, color: c.onNight),
      actionTextColor: c.currentOnNight,
      shape: control,
    ),
  );
}
