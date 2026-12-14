import 'package:flutter/material.dart';

import '../../domain/models/record_type.dart';
import '../../design/theme/app_colors.dart';

/// Icon for a record type.
IconData iconForRecordType(RecordType type) {
  switch (type) {
    case RecordType.login:
      return Icons.key_rounded;
    case RecordType.secureNote:
      return Icons.sticky_note_2_outlined;
    case RecordType.identity:
      return Icons.badge_outlined;
    case RecordType.recoveryCodes:
      return Icons.shield_outlined;
    case RecordType.wifi:
      return Icons.wifi_rounded;
    case RecordType.license:
      return Icons.workspace_premium_outlined;
  }
}

/// Stable tint per record type. Uses brand semantic colours only.
Color tintForRecordType(BuildContext context, RecordType type) {
  final colors = AppColors.of(context);
  switch (type) {
    case RecordType.login:
      return colors.accent;
    case RecordType.secureNote:
      return colors.secondary;
    case RecordType.identity:
      return colors.info;
    case RecordType.recoveryCodes:
      return colors.warning;
    case RecordType.wifi:
      return colors.success;
    case RecordType.license:
      return colors.textSecondary;
  }
}

/// Small icon tile used in lists and detail headers.
class RecordTypeBadge extends StatelessWidget {
  const RecordTypeBadge({super.key, required this.type, this.size = 38});

  final RecordType type;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tint = tintForRecordType(context, type);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color:
            tint.withValues(alpha: AppColors.of(context).isDark ? 0.16 : 0.08),
        borderRadius: BorderRadius.circular(size * 0.24),
        border: Border.all(color: tint.withValues(alpha: 0.28), width: 1),
      ),
      child: Icon(iconForRecordType(type), size: size * 0.46, color: tint),
    );
  }
}
