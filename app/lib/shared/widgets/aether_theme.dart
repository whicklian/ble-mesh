import 'package:flutter/material.dart';

/// Tactical Field-Radio color tokens & Material 3 theme builder for AetherMesh.
abstract final class AetherPalette {
  // Obsidian Night (default)
  static const Color bgObsidian = Color(0xFF070B10);
  static const Color surfaceSlate = Color(0xFF0F1722);
  static const Color surfaceElevated = Color(0xFF162232);
  static const Color borderSubtle = Color(0xFF233246);

  // Phosphor & Telemetry Accents
  static const Color signalCyan = Color(0xFF22D3EE);
  static const Color phosphorAmber = Color(0xFFFFB020);
  static const Color encryptedEmerald = Color(0xFF10B981);
  static const Color alertCoral = Color(0xFFF43F5E);
  static const Color textPrimary = Color(0xFFF1F5F9);
  static const Color textMuted = Color(0xFF8CA0B8);

  // Daylight High-Contrast Field Mode
  static const Color bgDaylight = Color(0xFFF4F6F8);
  static const Color surfaceDaylight = Color(0xFFFFFFFF);
  static const Color surfaceDaylightAlt = Color(0xFFE7ECF2);
  static const Color borderDaylight = Color(0xFFCBD5E1);
  static const Color textDaylight = Color(0xFF0F172A);
}

abstract final class AetherTheme {
  static ThemeData obsidian() {
    const scheme = ColorScheme.dark(
      primary: AetherPalette.signalCyan,
      onPrimary: AetherPalette.bgObsidian,
      secondary: AetherPalette.phosphorAmber,
      onSecondary: AetherPalette.bgObsidian,
      tertiary: AetherPalette.encryptedEmerald,
      error: AetherPalette.alertCoral,
      surface: AetherPalette.surfaceSlate,
      onSurface: AetherPalette.textPrimary,
      outline: AetherPalette.borderSubtle,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: AetherPalette.bgObsidian,
      appBarTheme: const AppBarTheme(
        backgroundColor: AetherPalette.bgObsidian,
        foregroundColor: AetherPalette.textPrimary,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: AetherPalette.surfaceSlate,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AetherPalette.borderSubtle, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AetherPalette.surfaceElevated,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AetherPalette.borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AetherPalette.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AetherPalette.signalCyan, width: 1.5),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AetherPalette.surfaceSlate,
        indicatorColor: AetherPalette.signalCyan.withValues(alpha: 0.18),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final active = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? AetherPalette.signalCyan : AetherPalette.textMuted,
          );
        }),
      ),
    );
  }

  static ThemeData daylight() {
    const scheme = ColorScheme.light(
      primary: Color(0xFF0284C7),
      onPrimary: Colors.white,
      secondary: Color(0xFFD97706),
      onSecondary: Colors.white,
      tertiary: Color(0xFF059669),
      error: Color(0xFFE11D48),
      surface: AetherPalette.surfaceDaylight,
      onSurface: AetherPalette.textDaylight,
      outline: AetherPalette.borderDaylight,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: AetherPalette.bgDaylight,
      cardTheme: CardThemeData(
        color: AetherPalette.surfaceDaylight,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AetherPalette.borderDaylight, width: 1),
        ),
      ),
    );
  }
}
