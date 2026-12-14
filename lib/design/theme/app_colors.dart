import 'package:flutter/material.dart';

/// PASSNEST colour system, exactly as specified by the brand guidelines.
///
/// Two palettes are defined (light and dark). `AppColors.of(context)` resolves
/// the palette from the active [ThemeData.brightness], so System, Light and
/// Dark modes all flow through one code path.
@immutable
class AppColors {
  const AppColors._({
    required this.primary,
    required this.onPrimary,
    required this.secondary,
    required this.accent,
    required this.onAccent,
    required this.background,
    required this.surface,
    required this.elevated,
    required this.fieldFill,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.border,
    required this.success,
    required this.warning,
    required this.danger,
    required this.info,
    required this.navSurface,
    required this.navText,
    required this.navMuted,
    required this.navSelected,
    required this.navSelectedText,
    required this.isDark,
  });

  final Color primary;
  final Color onPrimary;
  final Color secondary;
  final Color accent;
  final Color onAccent;
  final Color background;
  final Color surface;
  final Color elevated;
  final Color fieldFill;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color border;
  final Color success;
  final Color warning;
  final Color danger;
  final Color info;
  final Color navSurface;
  final Color navText;
  final Color navMuted;
  final Color navSelected;
  final Color navSelectedText;
  final bool isDark;

  /// Light mode palette from the brand sheet.
  static const AppColors light = AppColors._(
    primary: Color(0xFF0F1E2E),
    onPrimary: Color(0xFFFFFFFF),
    secondary: Color(0xFF1E3A52),
    accent: Color(0xFF0E8A7E),
    onAccent: Color(0xFFFFFFFF),
    background: Color(0xFFF6F8FA),
    surface: Color(0xFFFFFFFF),
    elevated: Color(0xFFEDF2F7),
    fieldFill: Color(0xFFFFFFFF),
    textPrimary: Color(0xFF101820),
    textSecondary: Color(0xFF475569),
    textMuted: Color(0xFF64748B),
    border: Color(0xFFDCE4EC),
    success: Color(0xFF15803D),
    warning: Color(0xFFB45309),
    danger: Color(0xFFB91C1C),
    info: Color(0xFF1D4ED8),
    navSurface: Color(0xFF0F1E2E),
    navText: Color(0xFFE2E8F0),
    navMuted: Color(0xFF94A3B8),
    navSelected: Color(0xFF1B3B4C),
    navSelectedText: Color(0xFF5EEAD4),
    isDark: false,
  );

  /// Dark mode palette from the brand sheet.
  static const AppColors dark = AppColors._(
    primary: Color(0xFFE2E8F0),
    onPrimary: Color(0xFF0B1117),
    secondary: Color(0xFF60A5FA),
    accent: Color(0xFF26A69A),
    onAccent: Color(0xFF06231F),
    background: Color(0xFF0B1117),
    surface: Color(0xFF131C26),
    elevated: Color(0xFF1B2735),
    fieldFill: Color(0xFF0F1822),
    textPrimary: Color(0xFFF1F5F9),
    textSecondary: Color(0xFF94A3B8),
    textMuted: Color(0xFF64748B),
    border: Color(0xFF263445),
    success: Color(0xFF34D399),
    warning: Color(0xFFFBBF24),
    danger: Color(0xFFF87171),
    info: Color(0xFF38BDF8),
    navSurface: Color(0xFF0E1720),
    navText: Color(0xFFE2E8F0),
    navMuted: Color(0xFF7C8CA1),
    navSelected: Color(0xFF17323E),
    navSelectedText: Color(0xFF5EEAD4),
    isDark: true,
  );

  static AppColors of(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  static AppColors forBrightness(Brightness brightness) {
    return brightness == Brightness.dark ? dark : light;
  }

  /// Semantic colour for a strength level, used by the generator meter.
  Color strengthColor(double score) {
    if (score >= 0.8) {
      return success;
    }
    if (score >= 0.55) {
      return accent;
    }
    if (score >= 0.35) {
      return warning;
    }
    return danger;
  }
}

/// Convenience accessor used across the UI: `context.colors.surface`.
extension AppColorsContext on BuildContext {
  AppColors get colors => AppColors.of(this);
}
