import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../design/brand/passnest_logo.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/layout/responsive.dart';
import '../../design/theme/app_colors.dart';

/// About and privacy information. States plainly what PASSNEST does and does
/// not claim.
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final colors = context.colors;

    return PnPageScaffold(
      title: 'About PASSNEST',
      maxWidth: 720,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          PnCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const PassNestLogo(markSize: 40),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  AppServices.tagline,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: colors.accent,
                      ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Version ${services.appVersion} · vault schema v1 · backup format v1',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: colors.textMuted),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'PASSNEST is a local-first password manager for Windows and Android. It stores '
                  'passwords, secure notes, identification details, recovery codes, Wi-Fi '
                  'credentials and software licenses in one encrypted vault on your device.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colors.textSecondary,
                        height: 1.6,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          const PnCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                PnSectionHeader(
                  title: 'Privacy facts',
                  subtitle: 'Not marketing copy: what the code actually does.',
                ),
                SizedBox(height: AppSpacing.md),
                _Fact(
                  icon: Icons.wifi_off_rounded,
                  text:
                      'Internet access is a switch in the settings. It is only used to look for updates and, when you '
                      'start it, to check for leaked passwords. No analytics, telemetry, ads or crash reporting.',
                ),
                _Fact(
                  icon: Icons.account_circle_outlined,
                  text:
                      'No account, no sign-in server, no cloud sync and no vendor access to your vault.',
                ),
                _Fact(
                  icon: Icons.lock_outline_rounded,
                  text:
                      'Your database is a KeePass file (.kdbx) that KeePassXC and other apps can open too. It is '
                      'encrypted with AES-256 or ChaCha20, with a key that Argon2 makes from your passphrase.',
                ),
                _Fact(
                  icon: Icons.storage_rounded,
                  text:
                      'Your data is in one encrypted file, in the private folder of the app or where you put it.',
                ),
                _Fact(
                  icon: Icons.key_off_outlined,
                  text:
                      'There is no passphrase reset and no recovery key. A forgotten master passphrase means an '
                      'unreachable vault, unless you have an encrypted backup.',
                ),
                _Fact(
                  icon: Icons.fingerprint_rounded,
                  text:
                      'Biometric unlock releases a device-bound key held by the operating system. PASSNEST never '
                      'stores biometric data.',
                ),
                _Fact(
                  icon: Icons.verified_outlined,
                  text:
                      'PASSNEST is not independently certified or audited. Treat it as careful engineering, not as '
                      'a guarantee.',
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          const PnNotice(
            title: 'Backups are your responsibility',
            message:
                'Export an encrypted backup regularly and keep at least two copies. If this device is lost, '
                'stolen or fails, the backup file and its passphrase are the only way to recover your data.',
            tone: PnToastKind.warning,
            icon: Icons.backup_outlined,
          ),
          const SizedBox(height: AppSpacing.md),
          PnCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const PnSectionHeader(
                  title: 'Third-party components',
                  subtitle:
                      'Local cryptography, storage and platform integration only.',
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'The cryptography comes from the `cryptography` and `pointycastle` packages, and from code in '
                  'PASSNEST for KeePass files that is tested against published results. '
                  'Biometric prompts use `local_auth`; device-bound key storage uses '
                  '`flutter_secure_storage`. Neither package performs network requests in normal '
                  'operation. Frameworks and fonts are bundled with the application.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                        height: 1.6,
                      ),
                ),
                const SizedBox(height: AppSpacing.md),
                PnButton(
                  label: 'View open-source licenses',
                  icon: Icons.description_outlined,
                  variant: PnButtonVariant.secondary,
                  onPressed: () {
                    showLicensePage(
                      context: context,
                      applicationName: 'PASSNEST',
                      applicationVersion: services.appVersion,
                      applicationLegalese:
                          'Local-first password manager. Your Passwords. Your Privacy. Your Nest.',
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          Center(
            child: Text(
              'PASSNEST · no cloud, no account, no telemetry',
              style: Theme.of(context)
                  .textTheme
                  .labelSmall
                  ?.copyWith(color: colors.textMuted, letterSpacing: 0.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 15, color: colors.accent),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                    height: 1.5,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
