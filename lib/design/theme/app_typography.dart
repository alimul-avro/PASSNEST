import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Typography tokens.
///
/// Inter is used for all UI text (headings, body, buttons, labels).
/// JetBrains Mono is reserved for machine-readable secrets: passwords,
/// passphrases, recovery codes, license keys and tabular numbers.
class AppTypography {
  const AppTypography._();

  static const String uiFamily = 'Inter';
  static const String monoFamily = 'JetBrainsMono';

  static TextStyle mono(
    BuildContext context, {
    double size = 14,
    FontWeight weight = FontWeight.w400,
    Color? color,
  }) {
    final colors = AppColors.of(context);
    return TextStyle(
      fontFamily: monoFamily,
      fontFamilyFallback: const <String>['Consolas', 'Menlo', 'monospace'],
      fontSize: size,
      fontWeight: weight,
      color: color ?? colors.textPrimary,
      letterSpacing: 0.2,
      height: 1.4,
    );
  }

  static TextTheme textTheme(AppColors colors) {
    TextStyle base(double size, FontWeight weight, double height) => TextStyle(
          fontFamily: uiFamily,
          fontFamilyFallback: const <String>[
            'Segoe UI',
            'Roboto',
            'sans-serif'
          ],
          fontSize: size,
          fontWeight: weight,
          height: height,
          letterSpacing: -0.01 * size / 10,
        );

    return TextTheme(
      displaySmall: base(32, FontWeight.w700, 1.15)
          .copyWith(color: colors.textPrimary, letterSpacing: -0.6),
      headlineMedium: base(26, FontWeight.w700, 1.2)
          .copyWith(color: colors.textPrimary, letterSpacing: -0.4),
      headlineSmall: base(22, FontWeight.w600, 1.25)
          .copyWith(color: colors.textPrimary, letterSpacing: -0.3),
      titleLarge:
          base(18, FontWeight.w600, 1.3).copyWith(color: colors.textPrimary),
      titleMedium:
          base(15, FontWeight.w600, 1.35).copyWith(color: colors.textPrimary),
      titleSmall:
          base(13, FontWeight.w600, 1.4).copyWith(color: colors.textSecondary),
      bodyLarge:
          base(15, FontWeight.w400, 1.5).copyWith(color: colors.textPrimary),
      bodyMedium:
          base(14, FontWeight.w400, 1.5).copyWith(color: colors.textSecondary),
      bodySmall:
          base(12, FontWeight.w400, 1.45).copyWith(color: colors.textMuted),
      labelLarge: base(14, FontWeight.w600, 1.2)
          .copyWith(color: colors.textPrimary, letterSpacing: 0.1),
      labelMedium: base(12, FontWeight.w500, 1.2)
          .copyWith(color: colors.textSecondary, letterSpacing: 0.2),
      labelSmall: base(11, FontWeight.w500, 1.2)
          .copyWith(color: colors.textMuted, letterSpacing: 0.4),
    );
  }
}
