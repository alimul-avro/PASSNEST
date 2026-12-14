import 'package:flutter/material.dart';

import '../../core/constants/app_metrics.dart';
import 'app_colors.dart';
import 'app_typography.dart';

/// Builds the Material theme for a given palette. Component styling is kept
/// minimal and flat: 1px structural borders, 8-12px radii, no gradients,
/// no glassmorphism.
class AppTheme {
  const AppTheme._();

  static ThemeData light() => _build(AppColors.light, Brightness.light);

  static ThemeData dark() => _build(AppColors.dark, Brightness.dark);

  static ThemeData _build(AppColors colors, Brightness brightness) {
    final textTheme = AppTypography.textTheme(colors);

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: colors.isDark ? colors.accent : colors.primary,
      onPrimary: colors.isDark ? colors.onAccent : colors.onPrimary,
      secondary: colors.secondary,
      onSecondary: colors.isDark ? colors.onPrimary : Colors.white,
      error: colors.danger,
      onError: colors.isDark ? const Color(0xFF2B0A0A) : Colors.white,
      surface: colors.surface,
      onSurface: colors.textPrimary,
      outline: colors.border,
      outlineVariant: colors.border,
      surfaceContainerHighest: colors.elevated,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: AppTypography.uiFamily,
      fontFamilyFallback: const <String>['Segoe UI', 'Roboto', 'sans-serif'],
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colors.background,
      canvasColor: colors.background,
      dividerColor: colors.border,
      splashFactory: InkSparkle.splashFactory,
      textTheme: textTheme,
      primaryTextTheme: textTheme,
      visualDensity: VisualDensity.standard,
      dividerTheme: DividerThemeData(
        color: colors.border,
        thickness: AppBorders.width,
        space: AppBorders.width,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: colors.background,
        foregroundColor: colors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.fieldFill,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.md,
        ),
        hintStyle: textTheme.bodyMedium?.copyWith(color: colors.textMuted),
        labelStyle: textTheme.labelMedium,
        floatingLabelStyle:
            textTheme.labelMedium?.copyWith(color: colors.accent),
        errorStyle: textTheme.bodySmall?.copyWith(color: colors.danger),
        helperStyle: textTheme.bodySmall,
        border: OutlineInputBorder(
          borderRadius: AppRadii.allSm,
          borderSide: BorderSide(color: colors.border, width: AppBorders.width),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadii.allSm,
          borderSide: BorderSide(color: colors.border, width: AppBorders.width),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadii.allSm,
          borderSide: BorderSide(color: colors.accent, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: AppRadii.allSm,
          borderSide: BorderSide(color: colors.danger, width: AppBorders.width),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: AppRadii.allSm,
          borderSide: BorderSide(color: colors.danger, width: 1.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: colors.isDark ? colors.accent : colors.primary,
          foregroundColor: colors.isDark ? colors.onAccent : colors.onPrimary,
          disabledBackgroundColor: colors.elevated,
          disabledForegroundColor: colors.textMuted,
          elevation: 0,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.md,
          ),
          textStyle: textTheme.labelLarge,
          shape: const RoundedRectangleBorder(borderRadius: AppRadii.allSm),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.textPrimary,
          side: BorderSide(color: colors.border, width: AppBorders.width),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.md,
          ),
          textStyle: textTheme.labelLarge,
          shape: const RoundedRectangleBorder(borderRadius: AppRadii.allSm),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.accent,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          textStyle: textTheme.labelLarge,
          shape: const RoundedRectangleBorder(borderRadius: AppRadii.allXs),
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
        side: BorderSide(color: colors.border, width: 1.5),
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return colors.isDark ? colors.accent : colors.primary;
          }
          return Colors.transparent;
        }),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return colors.isDark ? colors.onAccent : Colors.white;
          }
          return colors.textMuted;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return colors.accent;
          }
          return colors.elevated;
        }),
        trackOutlineColor: WidgetStateProperty.all(colors.border),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colors.isDark ? colors.elevated : colors.primary,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: colors.isDark ? colors.textPrimary : Colors.white,
        ),
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.allSm),
        insetPadding: const EdgeInsets.all(AppSpacing.lg),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: colors.isDark ? colors.elevated : colors.primary,
          borderRadius: AppRadii.allXs,
          border: Border.all(color: colors.border, width: AppBorders.width),
        ),
        textStyle: textTheme.bodySmall?.copyWith(
          color: colors.isDark ? colors.textPrimary : Colors.white,
        ),
        waitDuration: const Duration(milliseconds: 500),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: WidgetStateProperty.all(8),
        radius: const Radius.circular(4),
        thumbColor: WidgetStateProperty.all(
          colors.border.withValues(alpha: 0.9),
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: colors.textSecondary,
        textColor: colors.textPrimary,
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.allSm),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colors.accent,
        linearTrackColor: colors.elevated,
        circularTrackColor: colors.elevated,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colors.surface,
        indicatorColor: colors.isDark ? colors.navSelected : colors.elevated,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.labelSmall?.copyWith(
            color: selected ? colors.accent : colors.textMuted,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: selected ? colors.accent : colors.textMuted,
          );
        }),
      ),
    );
  }
}
