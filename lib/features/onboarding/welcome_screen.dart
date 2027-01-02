import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/theme/app_colors.dart';
import '../auth/auth_scaffold.dart';
import '../backup/restore_flow_page.dart';
import '../databases/open_database.dart';
import 'create_passphrase_screen.dart';

/// First screen for a device without a vault.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AuthScaffold(
      maxWidth: 430,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const AuthHeading(
            eyebrow: 'Private password manager',
            title: 'Your Passwords.\nYour Privacy.\nYour Nest.',
            subtitle:
                'PASSNEST keeps your passwords, notes and codes in one encrypted KeePass database (.kdbx) on your own devices.',
          ),
          const SizedBox(height: AppSpacing.xxl),
          const AuthFeatureRow(
            icon: Icons.wifi_off_rounded,
            title: 'No account, no cloud',
            message:
                'Nothing is uploaded or measured. Internet access is off until you allow it.',
          ),
          const AuthFeatureRow(
            icon: Icons.lock_outline_rounded,
            title: 'Sealed on disk',
            message:
                'Argon2id and AES-256 or ChaCha20, readable by KeePassXC too.',
          ),
          const AuthFeatureRow(
            icon: Icons.sync_lock_rounded,
            title: 'Syncs without a cloud',
            message:
                'Your PC and phone can sync directly over your own network.',
          ),
          const SizedBox(height: AppSpacing.sm),
          PnButton(
            label: 'Create my vault',
            icon: Icons.add_rounded,
            expand: true,
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const CreatePassphraseScreen(),
                ),
              );
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          PnButton(
            label: 'Open a KeePass database',
            variant: PnButtonVariant.secondary,
            icon: Icons.folder_open_rounded,
            expand: true,
            onPressed: () => openDatabaseFile(context),
          ),
          const SizedBox(height: AppSpacing.sm),
          PnButton(
            label: 'Restore an encrypted backup',
            variant: PnButtonVariant.secondary,
            icon: Icons.settings_backup_restore_rounded,
            expand: true,
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const RestoreFlowPage(
                    mode: RestoreFlowMode.freshInstall,
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: AppSpacing.xl),
          Text(
            'There is no password reset. Your master passphrase and your encrypted '
            'backups are the only ways back into this vault.',
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: colors.textMuted, height: 1.5),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            AppServices.tagline,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colors.textMuted,
                  letterSpacing: 0.4,
                ),
          ),
        ],
      ),
    );
  }
}
