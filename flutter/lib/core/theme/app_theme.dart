import 'package:flutter/material.dart';

/// Pure black and white. Grey is only for dividers and secondary text.
class AppColors {
  const AppColors._();

  static const Color amoled = Color(0xFF000000);
  static const Color white = Color(0xFFFFFFFF);
  static const Color dividerDark = Color(0xFF2A2A2A);
  static const Color dividerLight = Color(0xFFE6E6E6);
  static const Color secondaryDark = Color(0xFF9A9A9A);
  static const Color secondaryLight = Color(0xFF6B6B6B);
}

class AppTheme {
  const AppTheme._();

  static const double radius = 18;
  static const Duration motion = Duration(milliseconds: 220);

  static ThemeData dark() => _build(Brightness.dark);
  static ThemeData light() => _build(Brightness.light);

  static ThemeData _build(Brightness brightness) {
    final bool dark = brightness == Brightness.dark;
    final Color bg = dark ? AppColors.amoled : AppColors.white;
    final Color fg = dark ? AppColors.white : AppColors.amoled;
    final Color secondary = dark ? AppColors.secondaryDark : AppColors.secondaryLight;
    final Color divider = dark ? AppColors.dividerDark : AppColors.dividerLight;

    final ColorScheme scheme = ColorScheme(
      brightness: brightness,
      primary: fg,
      onPrimary: bg,
      secondary: secondary,
      onSecondary: bg,
      error: fg,
      onError: bg,
      surface: bg,
      onSurface: fg,
      outline: divider,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: bg,
      colorScheme: scheme,
      splashFactory: InkSparkle.splashFactory,
      fontFamily: 'Roboto',
      dividerTheme: DividerThemeData(color: divider, thickness: 1, space: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        foregroundColor: fg,
        titleTextStyle: TextStyle(
          color: fg,
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
        ),
      ),
      textTheme: TextTheme(
        displayLarge: TextStyle(fontSize: 64, fontWeight: FontWeight.w800, color: fg, letterSpacing: -2),
        displayMedium: TextStyle(fontSize: 44, fontWeight: FontWeight.w800, color: fg, letterSpacing: -1.5),
        headlineMedium: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: fg, letterSpacing: -0.6),
        titleLarge: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: fg),
        bodyLarge: TextStyle(fontSize: 16, color: fg, height: 1.4),
        bodyMedium: TextStyle(fontSize: 14, color: secondary, height: 1.4),
        labelSmall: TextStyle(fontSize: 11, color: secondary, letterSpacing: 1.2, fontWeight: FontWeight.w600),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: fg,
          foregroundColor: bg,
          minimumSize: const Size.fromHeight(56),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: fg,
          side: BorderSide(color: divider),
          minimumSize: const Size.fromHeight(56),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: false,
        hintStyle: TextStyle(color: secondary),
        labelStyle: TextStyle(color: secondary),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: divider),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: fg, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: fg),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: bg,
        selectedItemColor: fg,
        unselectedItemColor: secondary,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        color: bg,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: divider),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: dark ? AppColors.white : AppColors.amoled,
        contentTextStyle: TextStyle(color: dark ? AppColors.amoled : AppColors.white),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
