import 'package:flutter/material.dart';

/// Top-level destinations of the shell.
///
/// Kept in its own file so screens can reference a destination without
/// importing the whole shell (avoids an import cycle).
enum ShellSection {
  dashboard,
  vault,
  favorites,
  categories,
  secureNotes,
  generator,
  health,
  importData,
  autofill,
  sync,
  backup,
  recycleBin,
  settings;

  String get label {
    switch (this) {
      case ShellSection.dashboard:
        return 'Dashboard';
      case ShellSection.vault:
        return 'All items';
      case ShellSection.favorites:
        return 'Favorites';
      case ShellSection.categories:
        return 'Categories';
      case ShellSection.secureNotes:
        return 'Secure notes';
      case ShellSection.generator:
        return 'Generator';
      case ShellSection.health:
        return 'Password health';
      case ShellSection.sync:
        return 'Local sync';
      case ShellSection.recycleBin:
        return 'Recycle bin';
      case ShellSection.importData:
        return 'Import';
      case ShellSection.autofill:
        return 'Autofill';
      case ShellSection.backup:
        return 'Backup & restore';
      case ShellSection.settings:
        return 'Settings';
    }
  }

  IconData get icon {
    switch (this) {
      case ShellSection.dashboard:
        return Icons.space_dashboard_outlined;
      case ShellSection.vault:
        return Icons.key_rounded;
      case ShellSection.favorites:
        return Icons.star_border_rounded;
      case ShellSection.categories:
        return Icons.folder_outlined;
      case ShellSection.secureNotes:
        return Icons.sticky_note_2_outlined;
      case ShellSection.generator:
        return Icons.auto_awesome_outlined;
      case ShellSection.health:
        return Icons.health_and_safety_outlined;
      case ShellSection.sync:
        return Icons.sync_lock_rounded;
      case ShellSection.recycleBin:
        return Icons.delete_outline_rounded;
      case ShellSection.importData:
        return Icons.file_download_outlined;
      case ShellSection.autofill:
        return Icons.phonelink_lock_rounded;
      case ShellSection.backup:
        return Icons.settings_backup_restore_rounded;
      case ShellSection.settings:
        return Icons.settings_outlined;
    }
  }
}
