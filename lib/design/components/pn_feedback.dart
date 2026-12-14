import 'package:flutter/material.dart';

import '../../core/constants/app_metrics.dart';
import '../../core/utils/formatters.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';

enum PnToastKind { info, success, warning, error }

/// Shows a transient message. Never include a secret value in [message].
void showPnToast(
  BuildContext context,
  String message, {
  PnToastKind kind = PnToastKind.info,
}) {
  final colors = AppColors.of(context);
  final IconData icon;
  final Color tint;
  switch (kind) {
    case PnToastKind.success:
      icon = Icons.check_circle_outline_rounded;
      tint = colors.success;
      break;
    case PnToastKind.warning:
      icon = Icons.warning_amber_rounded;
      tint = colors.warning;
      break;
    case PnToastKind.error:
      icon = Icons.error_outline_rounded;
      tint = colors.danger;
      break;
    case PnToastKind.info:
      icon = Icons.info_outline_rounded;
      tint = colors.info;
      break;
  }
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 3),
      content: Row(
        children: <Widget>[
          Icon(icon, size: 18, color: tint),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(message)),
        ],
      ),
    ),
  );
}

/// Confirmation dialog. Returns true only when the user confirms.
Future<bool> showPnConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
  String cancelLabel = 'Cancel',
  bool destructive = false,
}) async {
  final colors = context.colors;
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Text(
          message,
          style: Theme.of(dialogContext)
              .textTheme
              .bodyMedium
              ?.copyWith(color: AppColors.of(dialogContext).textSecondary),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(cancelLabel),
        ),
        ElevatedButton(
          style: destructive
              ? ElevatedButton.styleFrom(
                  backgroundColor: colors.danger,
                  foregroundColor: Colors.white,
                )
              : null,
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Single-line text prompt (used for category names).
Future<String?> showPnTextPrompt(
  BuildContext context, {
  required String title,
  required String message,
  required String label,
  String initialValue = '',
  String confirmLabel = 'Save',
}) async {
  final controller = TextEditingController(text: initialValue);
  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) {
      String? error;
      return StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  message,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.lg),
                TextField(
                  controller: controller,
                  autofocus: true,
                  maxLength: 40,
                  decoration: InputDecoration(
                    labelText: label,
                    errorText: error,
                    counterText: '',
                  ),
                  onSubmitted: (value) {
                    final trimmed = value.trim();
                    if (trimmed.isEmpty) {
                      setState(() => error = 'Enter a name.');
                      return;
                    }
                    Navigator.of(dialogContext).pop(trimmed);
                  },
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                final trimmed = controller.text.trim();
                if (trimmed.isEmpty) {
                  setState(() => error = 'Enter a name.');
                  return;
                }
                Navigator.of(dialogContext).pop(trimmed);
              },
              child: Text(confirmLabel),
            ),
          ],
        ),
      );
    },
  );
  controller.dispose();
  return result;
}

/// Segmented strength meter with a label and optional suggestion line.
class PnStrengthMeter extends StatelessWidget {
  const PnStrengthMeter({
    super.key,
    required this.score,
    required this.label,
    this.entropyBits,
    this.suggestion,
  });

  final double score;
  final String label;
  final double? entropyBits;
  final String? suggestion;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tint = colors.strengthColor(score);
    const segments = 5;
    final filled = (score * segments).ceil().clamp(0, segments);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Row(
                children: List<Widget>.generate(segments, (index) {
                  final active = index < filled;
                  return Expanded(
                    child: Container(
                      height: 4,
                      margin:
                          EdgeInsets.only(right: index == segments - 1 ? 0 : 3),
                      decoration: BoxDecoration(
                        color: active ? tint : colors.elevated,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  );
                }),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: tint,
                    fontWeight: FontWeight.w600,
                  ),
            ),
            if (entropyBits != null) ...<Widget>[
              const SizedBox(width: AppSpacing.xs),
              Text(
                '${entropyBits!.round()} bits',
                style: AppTypography.mono(
                  context,
                  size: 11,
                  color: colors.textMuted,
                ),
              ),
            ],
          ],
        ),
        if (suggestion != null && suggestion!.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpacing.xs),
          Text(
            suggestion!,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: colors.textMuted),
          ),
        ],
      ],
    );
  }
}

/// Inline notice used for security warnings and explanations.
class PnNotice extends StatelessWidget {
  const PnNotice({
    super.key,
    required this.message,
    this.icon = Icons.info_outline_rounded,
    this.tone = PnToastKind.info,
    this.title,
  });

  final String message;
  final IconData icon;
  final PnToastKind tone;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final Color tint;
    switch (tone) {
      case PnToastKind.success:
        tint = colors.success;
        break;
      case PnToastKind.warning:
        tint = colors.warning;
        break;
      case PnToastKind.error:
        tint = colors.danger;
        break;
      case PnToastKind.info:
        tint = colors.info;
        break;
    }
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: colors.isDark ? 0.10 : 0.06),
        borderRadius: AppRadii.allSm,
        border: Border.all(
            color: tint.withValues(alpha: 0.30), width: AppBorders.width),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 16, color: tint),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (title != null) ...<Widget>[
                  Text(
                    title!,
                    style: textTheme.labelMedium?.copyWith(
                      color: tint,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                ],
                Text(
                  message,
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Standard loading state.
class PnLoading extends StatelessWidget {
  const PnLoading({super.key, this.message});

  final String? message;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
          if (message != null) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            Text(
              message!,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: colors.textMuted),
            ),
          ],
        ],
      ),
    );
  }
}

/// Key/value row used on detail and information screens.
class PnInfoRow extends StatelessWidget {
  const PnInfoRow({
    super.key,
    required this.label,
    required this.value,
    this.mono = false,
    this.valueColor,
    this.labelWidth = 132,
  });

  final String label;
  final String value;
  final bool mono;
  final Color? valueColor;
  final double labelWidth;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: labelWidth,
            child: Text(
              label,
              style: textTheme.bodySmall?.copyWith(color: colors.textMuted),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: mono
                  ? AppTypography.mono(context,
                      size: 12, color: valueColor ?? colors.textPrimary)
                  : textTheme.bodyMedium?.copyWith(
                      color: valueColor ?? colors.textPrimary,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Human-readable file size.
String formatBytes(int bytes) {
  if (bytes < 1024) {
    return '$bytes B';
  }
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// Convenience: relative time with a fallback.
String describeTimestamp(DateTime? value) => Formats.relative(value);
