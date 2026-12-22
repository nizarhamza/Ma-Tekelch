import 'package:flutter/material.dart';

/// Colours and sizes Material has no role for. The look: black lacquer,
/// gold leaf and ivory cards.
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({
    required this.table,
    required this.tableEdge,
    required this.panelTop,
    required this.panelBottom,
    required this.goldLight,
    required this.goldDeep,
    required this.hairline,
    required this.smoke,
    required this.stone,
    required this.cardFace,
    required this.cardFaceShade,
    required this.cardEdge,
    required this.cardBack,
    required this.redSuit,
    required this.blackSuit,
    required this.shadow,
  });

  static const night = AppTokens(
    table: Color(0xFF24323F),
    tableEdge: Color(0xFF080C11),
    panelTop: Color(0xFF121A21),
    panelBottom: Color(0xFF0A0F14),
    goldLight: Color(0xFFFBE3A6),
    goldDeep: Color(0xFFC98F2E),
    hairline: Color(0x33E9BC62),
    smoke: Color(0xFF6D7F92),
    stone: Color(0xFF232A31),
    cardFace: Color(0xFFFCF8EE),
    cardFaceShade: Color(0xFFEFE6D2),
    cardEdge: Color(0xFFC9B88F),
    cardBack: Color(0xFF10161C),
    redSuit: Color(0xFFB3202A),
    blackSuit: Color(0xFF14181D),
    shadow: Color(0x99000000),
  );

  final Color table, tableEdge, panelTop, panelBottom;
  final Color goldLight, goldDeep, hairline, smoke, stone;
  final Color cardFace, cardFaceShade, cardEdge, cardBack;
  final Color redSuit, blackSuit, shadow;

  // 4 dp grid.
  static const double xs = 4, sm = 8, md = 12, base = 16, lg = 24, xl = 32;
  static const double radius = 18;

  static bool largeText(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(10) > 13;

  /// Side by side tiles are stacked when there is no room for them.
  static bool stacked(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 340 || largeText(context);

  @override
  AppTokens copyWith() => this;

  @override
  AppTokens lerp(ThemeExtension<AppTokens>? other, double t) => this;
}

extension ThemeX on BuildContext {
  AppTokens get tokens => Theme.of(this).extension<AppTokens>()!;
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get text => Theme.of(this).textTheme;

  /// Gold leaf, lit from the top left.
  LinearGradient get gold => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [tokens.goldLight, colors.primary, tokens.goldDeep],
    stops: const [0, 0.45, 1],
  );

  /// Zero when the phone is set to reduce motion.
  Duration motion(int milliseconds) => MediaQuery.disableAnimationsOf(this)
      ? Duration.zero
      : Duration(milliseconds: milliseconds);
}

ThemeData buildTheme() {
  const tokens = AppTokens.night;
  const scheme = ColorScheme.dark(
    primary: Color(0xFFE9BC62),
    onPrimary: Color(0xFF1C1300),
    primaryContainer: Color(0xFF2A2212),
    onPrimaryContainer: Color(0xFFFBE3A6),
    secondary: Color(0xFFE9BC62),
    onSecondary: Color(0xFF1C1300),
    surface: Color(0xFF05080C),
    onSurface: Color(0xFFF6F1E6),
    onSurfaceVariant: Color(0xFFA6ABB0),
    surfaceContainer: Color(0xFF0E141A),
    surfaceContainerHigh: Color(0xFF172029),
    outline: Color(0xFF7D6A42),
    outlineVariant: Color(0xFF2A3036),
    error: Color(0xFFF2897C),
    onError: Color(0xFF3B0906),
  );
  final base = ThemeData(colorScheme: scheme, fontFamily: 'Figtree');
  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AppTokens.radius),
    side: BorderSide(color: tokens.hairline),
  );
  const buttonSize = Size(64, 52);
  const buttonPadding = EdgeInsets.symmetric(
    horizontal: AppTokens.lg,
    vertical: AppTokens.sm,
  );
  TextStyle serif(TextStyle style, {double? size, double height = 1.15}) =>
      style.copyWith(
        fontFamily: 'SourceSerif4',
        fontWeight: FontWeight.w600,
        fontSize: size,
        height: height,
        letterSpacing: -0.3,
      );
  final t = base.textTheme;
  final label = t.titleMedium!.copyWith(fontWeight: FontWeight.w700);
  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    extensions: const [tokens],
    textTheme: t.copyWith(
      displayMedium: serif(t.displayMedium!, size: 40, height: 1.1),
      displaySmall: serif(t.displaySmall!, size: 31, height: 1.15),
      headlineMedium: serif(t.headlineMedium!, size: 28),
      headlineSmall: serif(t.headlineSmall!, size: 24),
      titleLarge: serif(t.titleLarge!, size: 20, height: 1.25),
      titleMedium: label,
      titleSmall: t.titleSmall!.copyWith(fontWeight: FontWeight.w700),
      // Small capitals above a section.
      labelSmall: t.labelSmall!.copyWith(
        fontSize: 11.5,
        fontWeight: FontWeight.w500,
        letterSpacing: 1.3,
        color: scheme.onSurfaceVariant,
      ),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      scrolledUnderElevation: 0,
    ),
    dividerTheme: DividerThemeData(color: tokens.hairline, thickness: 1),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: buttonSize,
        padding: buttonPadding,
        shape: const StadiumBorder(),
        textStyle: label,
        backgroundBuilder: (context, states, child) => DecoratedBox(
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            gradient: states.contains(WidgetState.disabled)
                ? null
                : context.gold,
          ),
          child: child,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: buttonSize,
        padding: buttonPadding,
        shape: const StadiumBorder(),
        textStyle: label,
        foregroundColor: scheme.primary,
        side: BorderSide(color: scheme.outline),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: scheme.onSurface,
        selectedForegroundColor: scheme.onPrimary,
        selectedBackgroundColor: scheme.primary,
        side: BorderSide(color: scheme.outline),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radius),
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHigh,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: scheme.outline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: tokens.hairline),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainer,
      shape: shape,
      titleTextStyle: serif(t.headlineSmall!, size: 22),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainer,
      dragHandleColor: scheme.outline,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: scheme.surfaceContainerHigh,
      contentTextStyle: t.bodyLarge!.copyWith(color: scheme.onSurface),
      behavior: SnackBarBehavior.floating,
      shape: shape,
    ),
  );
}
