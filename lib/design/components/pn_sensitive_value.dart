import 'package:flutter/material.dart';

import '../../core/constants/app_metrics.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import 'pn_foundation.dart';

/// Masked secret with explicit reveal and copy controls.
///
/// Secrets are masked by default everywhere in the app. Copying is deliberate
/// and reported so the user always knows a secret went to the clipboard.
class PnSensitiveValue extends StatefulWidget {
  const PnSensitiveValue({
    super.key,
    required this.value,
    this.label,
    this.onCopy,
    this.emptyLabel = 'Not set',
    this.large = false,
    this.maxLines = 1,
    this.onGenerate,
  });

  final String value;
  final String? label;
  final Future<void> Function()? onCopy;
  final String emptyLabel;
  final bool large;
  final int maxLines;
  final VoidCallback? onGenerate;

  @override
  State<PnSensitiveValue> createState() => _PnSensitiveValueState();
}

class _PnSensitiveValueState extends State<PnSensitiveValue> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final isEmpty = widget.value.isEmpty;
    final maskLength = widget.value.length.clamp(8, 28);
    final masked = List<String>.filled(maskLength, '•').join();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (widget.label != null) ...<Widget>[
          Text(
            widget.label!.toUpperCase(),
            style: textTheme.labelSmall?.copyWith(
              letterSpacing: 0.7,
              color: colors.textMuted,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Expanded(
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: widget.large ? AppSpacing.md : AppSpacing.sm,
                  vertical: widget.large ? AppSpacing.md : AppSpacing.xs + 2,
                ),
                decoration: BoxDecoration(
                  color: colors.elevated,
                  borderRadius: AppRadii.allXs,
                  border:
                      Border.all(color: colors.border, width: AppBorders.width),
                ),
                child: Text(
                  isEmpty
                      ? widget.emptyLabel
                      : (_revealed ? widget.value : masked),
                  maxLines: widget.maxLines,
                  overflow: TextOverflow.ellipsis,
                  style: isEmpty
                      ? textTheme.bodyMedium?.copyWith(color: colors.textMuted)
                      : AppTypography.mono(
                          context,
                          size: widget.large ? 16 : 13,
                          weight: FontWeight.w500,
                        ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            if (!isEmpty)
              PnIconButton(
                icon: _revealed
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                tooltip: _revealed ? 'Hide value' : 'Show value',
                onPressed: () => setState(() => _revealed = !_revealed),
              ),
            if (widget.onCopy != null && !isEmpty)
              PnIconButton(
                icon: Icons.copy_rounded,
                tooltip: 'Copy',
                onPressed: () => widget.onCopy!(),
              ),
            if (widget.onGenerate != null)
              PnIconButton(
                icon: Icons.auto_awesome_outlined,
                tooltip: 'Generate a password',
                onPressed: widget.onGenerate,
              ),
          ],
        ),
      ],
    );
  }
}
