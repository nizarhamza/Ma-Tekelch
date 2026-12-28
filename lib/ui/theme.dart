import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Colours and sizes Material has no role for. The look: black lacquer,
/// gold leaf and ivory cards, at night or on warm ivory by day.
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({
    required this.table,
    required this.tableEdge,
    required this.lacquer,
    required this.lacquerEdge,
    required this.panelTop,
    required this.panelBottom,
    required this.leaf,
    required this.dust,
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
    lacquer: Color(0xFF24323F),
    lacquerEdge: Color(0xFF080C11),
    panelTop: Color(0xFF121A21),
    panelBottom: Color(0xFF0A0F14),
    leaf: Color(0xFFE9BC62),
    dust: Color(0xFFFBE3A6),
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

  /// Night on pure black, which saves battery on OLED screens.
  static const black = AppTokens(
    table: Color(0xFF1A1A1A),
    tableEdge: Color(0xFF000000),
    lacquer: Color(0xFF1F1F1F),
    lacquerEdge: Color(0xFF000000),
    panelTop: Color(0xFF000000),
    panelBottom: Color(0xFF000000),
    leaf: Color(0xFFE9BC62),
    dust: Color(0xFFFBE3A6),
    goldLight: Color(0xFFFBE3A6),
    goldDeep: Color(0xFFC98F2E),
    hairline: Color(0x4DE9BC62),
    smoke: Color(0xFF5E5E5E),
    stone: Color(0xFF242424),
    cardFace: Color(0xFFFCF8EE),
    cardFaceShade: Color(0xFFEFE6D2),
    cardEdge: Color(0xFFC9B88F),
    cardBack: Color(0xFF000000),
    redSuit: Color(0xFFB3202A),
    blackSuit: Color(0xFF14181D),
    shadow: Color(0x99000000),
  );

  static const day = AppTokens(
    table: Color(0xFFF3ECDC),
    tableEdge: Color(0xFFE6DFCF),
    lacquer: Color(0xFFFFFFFF),
    lacquerEdge: Color(0xFFF7EFDB),
    panelTop: Color(0xFFFFFFFF),
    panelBottom: Color(0xFFFFFFFF),
    leaf: Color(0xFFD4AF37),
    dust: Color(0xFFB98A1E),
    goldLight: Color(0xFFF3DD95),
    goldDeep: Color(0xFFA87B14),
    hairline: Color(0xFFE6DFCF),
    smoke: Color(0xFFD9C48C),
    stone: Color(0xFFD6CBB2),
    cardFace: Color(0xFFFFFFFF),
    cardFaceShade: Color(0xFFF7F1E3),
    cardEdge: Color(0xFFC9B88F),
    cardBack: Color(0xFFFBF5E4),
    redSuit: Color(0xFFB3202A),
    blackSuit: Color(0xFF14181D),
    shadow: Color(0x33402F0A),
  );

  final Color table, tableEdge, panelTop, panelBottom;

  /// Behind gold drawings: black at night, white by day.
  final Color lacquer, lacquerEdge;

  /// Bright gold. Only for decoration: text and icons take the primary
  /// colour, which is dark enough to read by day.
  final Color leaf;

  /// Gold specks that must show on the background.
  final Color dust;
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
  AppTokens lerp(AppTokens? other, double t) =>
      other == null || t < 0.5 ? this : other;
}

extension ThemeX on BuildContext {
  AppTokens get tokens => Theme.of(this).extension<AppTokens>()!;
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get text => Theme.of(this).textTheme;

  /// Gold leaf, lit from the top left.
  LinearGradient get gold => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [tokens.goldLight, tokens.leaf, tokens.goldDeep],
    stops: const [0, 0.45, 1],
  );

  /// Zero when the phone is set to reduce motion.
  Duration motion(int milliseconds) => MediaQuery.disableAnimationsOf(this)
      ? Duration.zero
      : Duration(milliseconds: milliseconds);
}

const _night = ColorScheme.dark(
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

const _day = ColorScheme.light(
  primary: Color(0xFF8A6508),
  onPrimary: Color(0xFFFFFFFF),
  primaryContainer: Color(0xFFF6EBCB),
  onPrimaryContainer: Color(0xFF3D2C00),
  secondary: Color(0xFF8A6508),
  onSecondary: Color(0xFFFFFFFF),
  surface: Color(0xFFFAF7F0),
  onSurface: Color(0xFF1A1814),
  onSurfaceVariant: Color(0xFF625B4C),
  surfaceContainer: Color(0xFFFFFFFF),
  surfaceContainerHigh: Color(0xFFF6F1E5),
  outline: Color(0xFF9C8447),
  outlineVariant: Color(0xFFE6DFCF),
  error: Color(0xFFB3261E),
  onError: Color(0xFFFFFFFF),
);

/// Icons of the status bar that can be read on the background.
SystemUiOverlayStyle systemBars(ColorScheme scheme) =>
    (scheme.brightness == Brightness.light
            ? SystemUiOverlayStyle.dark
            : SystemUiOverlayStyle.light)
        .copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: scheme.surface,
          systemNavigationBarIconBrightness:
              scheme.brightness == Brightness.light
              ? Brightness.dark
              : Brightness.light,
        );

/// [pureBlack] only changes the dark theme.
ThemeData buildTheme([
  Brightness brightness = Brightness.dark,
  bool pureBlack = false,
]) {
  final light = brightness == Brightness.light;
  final tokens = light
      ? AppTokens.day
      : pureBlack
      ? AppTokens.black
      : AppTokens.night;
  final scheme = light
      ? _day
      : pureBlack
      ? _night.copyWith(
          surface: const Color(0xFF000000),
          surfaceContainer: const Color(0xFF0C0C0C),
          surfaceContainerHigh: const Color(0xFF181818),
          outlineVariant: const Color(0xFF2E2E2E),
        )
      : _night;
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
    extensions: [tokens],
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
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      scrolledUnderElevation: 0,
      systemOverlayStyle: systemBars(scheme),
    ),
    dividerTheme: DividerThemeData(color: tokens.hairline, thickness: 1),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: buttonSize,
        padding: buttonPadding,
        shape: const StadiumBorder(),
        textStyle: label,
        // White on bright gold cannot be read by day.
        foregroundColor: light ? scheme.onSurface : null,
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
        selectedForegroundColor: light ? scheme.onSurface : scheme.onPrimary,
        selectedBackgroundColor: tokens.leaf,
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
      actionTextColor: scheme.primary,
      behavior: SnackBarBehavior.floating,
      shape: shape,
    ),
  );
}
