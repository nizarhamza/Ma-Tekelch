import 'package:flutter/material.dart';

/// Colours and sizes Material has no role for. The look comes from Sidi Bou
/// Said: whitewashed walls, deep blue doors, a little brass.
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({
    required this.table,
    required this.tableEdge,
    required this.cardFace,
    required this.cardEdge,
    required this.cardBack,
    required this.redSuit,
    required this.blackSuit,
    required this.shadow,
  });

  static const door = AppTokens(
    table: Color(0xFF12508A),
    tableEdge: Color(0xFF0B3560),
    cardFace: Color(0xFFFBFAF6),
    cardEdge: Color(0xFFB9C4D0),
    cardBack: Color(0xFF1E6FB8),
    redSuit: Color(0xFFC1272D),
    blackSuit: Color(0xFF17212E),
    shadow: Color(0x66031326),
  );

  final Color table, tableEdge, cardFace, cardEdge, cardBack;
  final Color redSuit, blackSuit, shadow;

  // 4 dp grid.
  static const double xs = 4, sm = 8, md = 12, base = 16, lg = 24, xl = 32;
  static const double radius = 12;

  @override
  AppTokens copyWith() => this;

  @override
  AppTokens lerp(ThemeExtension<AppTokens>? other, double t) => this;
}

extension ThemeX on BuildContext {
  AppTokens get tokens => Theme.of(this).extension<AppTokens>()!;
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get text => Theme.of(this).textTheme;

  /// Zero when the phone is set to reduce motion.
  Duration motion(int milliseconds) => MediaQuery.disableAnimationsOf(this)
      ? Duration.zero
      : Duration(milliseconds: milliseconds);
}

ThemeData buildTheme() {
  const scheme = ColorScheme.dark(
    primary: Color(0xFFF2C14E),
    onPrimary: Color(0xFF2A1D00),
    secondary: Color(0xFFA9D0F5),
    onSecondary: Color(0xFF06223D),
    surface: Color(0xFF0A2A4A),
    onSurface: Color(0xFFF3F7FB),
    onSurfaceVariant: Color(0xFFB9CDE0),
    surfaceContainer: Color(0xFF103A63),
    surfaceContainerHigh: Color(0xFF17487A),
    outline: Color(0xFF6E93B5),
    outlineVariant: Color(0xFF2B5682),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF690005),
  );
  final base = ThemeData(colorScheme: scheme);
  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AppTokens.radius),
  );
  const buttonSize = Size(64, 52);
  final label = base.textTheme.titleMedium!.copyWith(
    fontWeight: FontWeight.w700,
  );
  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    extensions: const [AppTokens.door],
    textTheme: base.textTheme.copyWith(
      displayMedium: base.textTheme.displayMedium!.copyWith(
        fontWeight: FontWeight.w900,
        letterSpacing: -1,
      ),
      headlineSmall: base.textTheme.headlineSmall!.copyWith(
        fontWeight: FontWeight.w800,
      ),
      titleMedium: label,
      titleSmall: base.textTheme.titleSmall!.copyWith(
        fontWeight: FontWeight.w700,
      ),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      scrolledUnderElevation: 0,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: buttonSize,
        shape: shape,
        textStyle: label,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: buttonSize,
        shape: shape,
        textStyle: label,
        foregroundColor: scheme.onSurface,
        side: BorderSide(color: scheme.outline),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainer,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        borderSide: BorderSide(color: scheme.outline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainer,
      shape: shape,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainer,
    ),
  );
}
