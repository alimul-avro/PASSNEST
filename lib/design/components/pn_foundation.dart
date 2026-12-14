import 'package:flutter/material.dart';

import '../../core/constants/app_metrics.dart';
import '../theme/app_colors.dart';

enum PnButtonVariant { primary, secondary, ghost, danger }

/// The single button component used across PASSNEST.
class PnButton extends StatelessWidget {
  const PnButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = PnButtonVariant.primary,
    this.icon,
    this.trailingIcon,
    this.loading = false,
    this.expand = false,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final PnButtonVariant variant;
  final IconData? icon;
  final IconData? trailingIcon;
  final bool loading;
  final bool expand;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final bool enabled = onPressed != null && !loading;

    Color background;
    Color foreground;
    Color? borderColor;
    switch (variant) {
      case PnButtonVariant.primary:
        background = colors.isDark ? colors.accent : colors.primary;
        foreground = colors.isDark ? colors.onAccent : colors.onPrimary;
        borderColor = null;
        break;
      case PnButtonVariant.secondary:
        background = colors.elevated;
        foreground = colors.textPrimary;
        borderColor = colors.border;
        break;
      case PnButtonVariant.ghost:
        background = Colors.transparent;
        foreground = colors.textSecondary;
        borderColor = null;
        break;
      case PnButtonVariant.danger:
        background = Colors.transparent;
        foreground = colors.danger;
        borderColor = colors.danger.withValues(alpha: 0.55);
        break;
    }
    if (!enabled) {
      background = colors.elevated;
      foreground = colors.textMuted;
      borderColor = colors.border;
    }

    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (loading)
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(foreground),
            ),
          )
        else if (icon != null)
          Icon(icon, size: 17, color: foreground),
        if (loading || icon != null) const SizedBox(width: AppSpacing.sm),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.labelLarge?.copyWith(color: foreground),
          ),
        ),
        if (trailingIcon != null) ...<Widget>[
          const SizedBox(width: AppSpacing.sm),
          Icon(trailingIcon, size: 16, color: foreground),
        ],
      ],
    );

    final padding = compact
        ? const EdgeInsets.symmetric(
            horizontal: AppSpacing.md, vertical: AppSpacing.sm)
        : const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg, vertical: AppSpacing.md);

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadii.allSm,
          side: BorderSide(
            color: borderColor ?? Colors.transparent,
            width: AppBorders.width,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onPressed : null,
          child: Padding(padding: padding, child: content),
        ),
      ),
    );
  }
}

/// Compact icon button used in toolbars and list rows.
class PnIconButton extends StatelessWidget {
  const PnIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.color,
    this.size = 18,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;
  final double size;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final effective =
        onPressed == null ? colors.textMuted : (color ?? colors.textSecondary);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? colors.elevated : Colors.transparent,
        borderRadius: AppRadii.allXs,
        child: InkWell(
          onTap: onPressed,
          borderRadius: AppRadii.allXs,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Icon(icon, size: size, color: effective),
          ),
        ),
      ),
    );
  }
}

/// Flat surface with a 1px structural border.
class PnCard extends StatelessWidget {
  const PnCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.onTap,
    this.background,
    this.borderColor,
    this.radius = AppRadii.md,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? background;
  final Color? borderColor;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final content = Padding(padding: padding, child: child);
    return Material(
      color: background ?? colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(
          color: borderColor ?? colors.border,
          width: AppBorders.width,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap == null ? content : InkWell(onTap: onTap, child: content),
    );
  }
}

class PnSectionHeader extends StatelessWidget {
  const PnSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.padding = EdgeInsets.zero,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: textTheme.titleMedium),
                if (subtitle != null) ...<Widget>[
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    subtitle!,
                    style:
                        textTheme.bodySmall?.copyWith(color: colors.textMuted),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class PnBadge extends StatelessWidget {
  const PnBadge({
    super.key,
    required this.label,
    this.color,
    this.icon,
  });

  final String label;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tint = color ?? colors.accent;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs + 1,
      ),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.12),
        borderRadius: AppRadii.allXs,
        border: Border.all(
            color: tint.withValues(alpha: 0.35), width: AppBorders.width),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 12, color: tint),
            const SizedBox(width: AppSpacing.xs),
          ],
          Text(
            label,
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: tint, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class PnChip extends StatelessWidget {
  const PnChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
    this.onRemove,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final foreground = selected ? colors.accent : colors.textSecondary;
    return Material(
      color: selected ? colors.accent.withValues(alpha: 0.10) : colors.surface,
      shape: StadiumBorder(
        side: BorderSide(
          color:
              selected ? colors.accent.withValues(alpha: 0.5) : colors.border,
          width: AppBorders.width,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs + 2,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: 13, color: foreground),
                const SizedBox(width: AppSpacing.xs + 2),
              ],
              Text(
                label,
                style: Theme.of(context)
                    .textTheme
                    .labelMedium
                    ?.copyWith(color: foreground),
              ),
              if (onRemove != null) ...<Widget>[
                const SizedBox(width: AppSpacing.xs),
                GestureDetector(
                  onTap: onRemove,
                  child: Icon(Icons.close_rounded, size: 13, color: foreground),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class PnEmptyState extends StatelessWidget {
  const PnEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: colors.elevated,
                borderRadius: AppRadii.allMd,
                border:
                    Border.all(color: colors.border, width: AppBorders.width),
              ),
              child: Icon(icon, size: 26, color: colors.textMuted),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(title,
                style: textTheme.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.xs),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Text(
                message,
                style: textTheme.bodyMedium?.copyWith(color: colors.textMuted),
                textAlign: TextAlign.center,
              ),
            ),
            if (action != null) ...<Widget>[
              const SizedBox(height: AppSpacing.lg),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// Square initials avatar with a stable tint.
class PnAvatar extends StatelessWidget {
  const PnAvatar({
    super.key,
    required this.initials,
    this.color,
    this.size = 38,
    this.icon,
  });

  final String initials;
  final Color? color;
  final double size;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tint = color ?? colors.accent;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: colors.isDark ? 0.18 : 0.10),
        borderRadius: BorderRadius.circular(size * 0.24),
        border: Border.all(
            color: tint.withValues(alpha: 0.30), width: AppBorders.width),
      ),
      child: icon != null
          ? Icon(icon, size: size * 0.5, color: tint)
          : Text(
              initials,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: tint,
                    fontWeight: FontWeight.w700,
                    fontSize: size * 0.34,
                  ),
            ),
    );
  }
}

class PnStatTile extends StatelessWidget {
  const PnStatTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.tint,
    this.onTap,
    this.caption,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color? tint;
  final VoidCallback? onTap;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final accent = tint ?? colors.accent;
    return PnCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 15, color: accent),
              const SizedBox(width: AppSpacing.xs + 2),
              Expanded(
                child: Text(
                  label.toUpperCase(),
                  style: textTheme.labelSmall?.copyWith(
                    color: colors.textMuted,
                    letterSpacing: 0.6,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            value,
            style: textTheme.headlineSmall?.copyWith(
              fontFamily: 'JetBrainsMono',
              fontWeight: FontWeight.w600,
            ),
          ),
          if (caption != null) ...<Widget>[
            const SizedBox(height: AppSpacing.xxs),
            Text(
              caption!,
              style: textTheme.bodySmall?.copyWith(color: colors.textMuted),
            ),
          ],
        ],
      ),
    );
  }
}
