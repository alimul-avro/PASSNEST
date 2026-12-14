import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants/app_metrics.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';

/// Label above an input, matching the design system (no floating labels).
class PnLabel extends StatelessWidget {
  const PnLabel(this.text, {super.key, this.required = false, this.hint});

  final String text;
  final bool required;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs + 2),
      child: Row(
        children: <Widget>[
          Text(
            text,
            style: textTheme.labelMedium?.copyWith(
              color: colors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (required)
            Text(
              ' *',
              style: textTheme.labelMedium?.copyWith(color: colors.danger),
            ),
          if (hint != null) ...<Widget>[
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                hint!,
                style: textTheme.bodySmall?.copyWith(color: colors.textMuted),
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class PnTextField extends StatelessWidget {
  const PnTextField({
    super.key,
    required this.controller,
    this.label,
    this.hint,
    this.helper,
    this.errorText,
    this.obscure = false,
    this.maxLines = 1,
    this.minLines,
    this.keyboardType,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
    this.enabled = true,
    this.prefixIcon,
    this.suffix,
    this.mono = false,
    this.inputFormatters,
    this.readOnly = false,
    this.onTap,
    this.maxLength,
    this.required = false,
    this.textCapitalization = TextCapitalization.none,
  });

  final TextEditingController controller;
  final String? label;
  final String? hint;
  final String? helper;
  final String? errorText;
  final bool obscure;
  final int maxLines;
  final int? minLines;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final bool enabled;
  final IconData? prefixIcon;
  final Widget? suffix;
  final bool mono;
  final List<TextInputFormatter>? inputFormatters;
  final bool readOnly;
  final VoidCallback? onTap;
  final int? maxLength;
  final bool required;
  final TextCapitalization textCapitalization;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = mono
        ? AppTypography.mono(context, size: 14, weight: FontWeight.w500)
        : Theme.of(context).textTheme.bodyLarge;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (label != null) PnLabel(label!, required: required, hint: hint),
        TextField(
          controller: controller,
          obscureText: obscure,
          maxLines: obscure ? 1 : maxLines,
          minLines: obscure ? 1 : minLines,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          autofocus: autofocus,
          enabled: enabled,
          readOnly: readOnly,
          onTap: onTap,
          maxLength: maxLength,
          inputFormatters: inputFormatters,
          textCapitalization: textCapitalization,
          style: style,
          cursorColor: colors.accent,
          decoration: InputDecoration(
            hintText: hint,
            helperText: helper,
            helperMaxLines: 3,
            errorText: errorText,
            errorMaxLines: 3,
            prefixIcon: prefixIcon == null
                ? null
                : Icon(prefixIcon, size: 17, color: colors.textMuted),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 40,
              minHeight: 24,
            ),
            suffixIcon: suffix,
            counterText: '',
          ),
        ),
      ],
    );
  }
}

/// Search field with a clear button.
class PnSearchField extends StatelessWidget {
  const PnSearchField({
    super.key,
    required this.controller,
    this.hint = 'Search',
    this.onChanged,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        return TextField(
          controller: controller,
          onChanged: onChanged,
          autofocus: autofocus,
          style: Theme.of(context).textTheme.bodyLarge,
          cursorColor: colors.accent,
          decoration: InputDecoration(
            hintText: hint,
            prefixIcon:
                Icon(Icons.search_rounded, size: 18, color: colors.textMuted),
            prefixIconConstraints:
                const BoxConstraints(minWidth: 40, minHeight: 24),
            suffixIcon: value.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: Icon(Icons.close_rounded,
                        size: 16, color: colors.textMuted),
                    onPressed: () {
                      controller.clear();
                      onChanged?.call('');
                    },
                  ),
          ),
        );
      },
    );
  }
}

/// Switch row used in settings.
class PnSwitchRow extends StatelessWidget {
  const PnSwitchRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title,
                    style: textTheme.titleSmall
                        ?.copyWith(color: colors.textPrimary)),
                const SizedBox(height: AppSpacing.xxs),
                Text(subtitle, style: textTheme.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.lg),
          Switch(
            value: value,
            onChanged: onChanged,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ],
      ),
    );
  }
}

/// Dropdown row used in settings (auto-lock, clipboard timeout).
class PnSelectRow<T> extends StatelessWidget {
  const PnSelectRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.items,
    required this.onChanged,
    this.enabled = true,
  });

  final String title;
  final String subtitle;
  final T value;
  final List<({T value, String label})> items;
  final ValueChanged<T>? onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title,
                    style: textTheme.titleSmall
                        ?.copyWith(color: colors.textPrimary)),
                const SizedBox(height: AppSpacing.xxs),
                Text(subtitle, style: textTheme.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.lg),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            decoration: BoxDecoration(
              color: colors.fieldFill,
              borderRadius: AppRadii.allSm,
              border: Border.all(color: colors.border, width: AppBorders.width),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<T>(
                value: value,
                isDense: true,
                borderRadius: AppRadii.allSm,
                dropdownColor: colors.surface,
                icon: Icon(Icons.expand_more_rounded,
                    size: 18, color: colors.textMuted),
                style:
                    textTheme.bodyMedium?.copyWith(color: colors.textPrimary),
                onChanged: enabled && onChanged != null
                    ? (next) {
                        if (next != null) {
                          onChanged!(next);
                        }
                      }
                    : null,
                items: items
                    .map((item) => DropdownMenuItem<T>(
                          value: item.value,
                          child: Text(item.label),
                        ))
                    .toList(growable: false),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Labelled slider with a monospace value readout.
class PnSliderRow extends StatelessWidget {
  const PnSliderRow({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.suffix,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int>? onChanged;
  final String? suffix;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(child: Text(label, style: textTheme.titleSmall)),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xxs,
              ),
              decoration: BoxDecoration(
                color: colors.elevated,
                borderRadius: AppRadii.allXs,
                border:
                    Border.all(color: colors.border, width: AppBorders.width),
              ),
              child: Text(
                suffix == null ? '$value' : '$value $suffix',
                style: AppTypography.mono(context,
                    size: 12, weight: FontWeight.w500),
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3,
            activeTrackColor: colors.accent,
            inactiveTrackColor: colors.elevated,
            thumbColor: colors.accent,
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
          ),
          child: Slider(
            value: value.toDouble(),
            min: min.toDouble(),
            max: max.toDouble(),
            divisions: max - min,
            onChanged:
                onChanged == null ? null : (next) => onChanged!(next.round()),
          ),
        ),
      ],
    );
  }
}

/// Generic segmented control (theme selection, generator mode).
class PnSegmentedControl<T> extends StatelessWidget {
  const PnSegmentedControl({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.expand = true,
  });

  final T value;
  final List<({T value, String label, IconData? icon})> items;
  final ValueChanged<T> onChanged;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: colors.elevated,
        borderRadius: AppRadii.allSm,
        border: Border.all(color: colors.border, width: AppBorders.width),
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: items.map((item) {
          final selected = item.value == value;
          final child = Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                if (item.icon != null) ...<Widget>[
                  Icon(item.icon,
                      size: 14,
                      color: selected ? colors.accent : colors.textMuted),
                  const SizedBox(width: AppSpacing.xs + 2),
                ],
                Text(
                  item.label,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: selected ? colors.accent : colors.textSecondary,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                ),
              ],
            ),
          );
          final button = Material(
            color: selected ? colors.surface : Colors.transparent,
            borderRadius: AppRadii.allXs,
            child: InkWell(
              borderRadius: AppRadii.allXs,
              onTap: () => onChanged(item.value),
              child: child,
            ),
          );
          return expand ? Expanded(child: button) : button;
        }).toList(growable: false),
      ),
    );
  }
}

/// Checkbox row with a supporting description.
class PnCheckRow extends StatelessWidget {
  const PnCheckRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return InkWell(
      onTap: onChanged == null ? null : () => onChanged!(!value),
      borderRadius: AppRadii.allXs,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SizedBox(
              height: 22,
              width: 22,
              child: Checkbox(
                value: value,
                onChanged: onChanged == null
                    ? null
                    : (next) => onChanged!(next ?? false),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title,
                      style: textTheme.bodyMedium?.copyWith(
                        color: colors.textPrimary,
                      )),
                  if (subtitle != null)
                    Text(subtitle!, style: textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
