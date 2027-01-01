import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../application/biometric_service.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/errors/app_exception.dart';
import '../../core/services/update_widgets.dart';
import '../../core/utils/formatters.dart';
import '../../data/vault_storage.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/components/pn_inputs.dart';
import '../../design/layout/responsive.dart';
import '../../design/theme/app_colors.dart';
import '../../design/theme/app_typography.dart';
import '../../domain/models/app_settings.dart';
import '../shell/shell_section.dart';
import 'about_page.dart';
import 'change_passphrase_page.dart';
import 'security_info_page.dart';

/// Security, appearance, data and about controls.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.onOpenSection});

  final ValueChanged<ShellSection> onOpenSection;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  BiometricStatus? _biometricStatus;
  bool _enrolled = false;
  bool _biometricBusy = false;
  bool _probed = false;
  Future<VaultStorageInfo?>? _storageInfo;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_probed) {
      return;
    }
    _probed = true;
    _probe();
  }

  Future<void> _probe() async {
    final services = AppScope.of(context);
    setState(() => _storageInfo = services.session.storageInfo());
    final status = await services.biometrics.status();
    final enrolled = await services.biometrics.hasEnrollment();
    if (!mounted) {
      return;
    }
    setState(() {
      _biometricStatus = status;
      _enrolled = enrolled;
    });
  }

  String get _biometricSubtitle {
    switch (_biometricStatus) {
      case null:
        return 'Checking this device…';
      case BiometricStatus.available:
        return _enrolled
            ? 'Biometric unlock is set up on this device.'
            : 'Use your fingerprint, face unlock or Windows Hello instead of typing the passphrase.';
      case BiometricStatus.notEnrolled:
        return 'Set up a fingerprint, face unlock or Windows Hello in system settings first.';
      case BiometricStatus.noHardware:
        return 'This device does not report biometric hardware.';
      case BiometricStatus.unsupported:
        return 'Biometric unlock is not supported on this device.';
      case BiometricStatus.error:
        return 'Could not query biometric support on this device.';
    }
  }

  bool get _biometricPossible => _biometricStatus == BiometricStatus.available;

  Future<void> _toggleBiometric(bool value) async {
    final services = AppScope.of(context);
    setState(() => _biometricBusy = true);
    try {
      if (value) {
        await services.biometrics
            .enroll(services.session.requireDataKey().bytes);
        await services.settings.setBiometricUnlockEnabled(true);
        if (mounted) {
          setState(() => _enrolled = true);
          showPnToast(context, 'Biometric unlock enabled',
              kind: PnToastKind.success);
        }
      } else {
        await services.biometrics.removeEnrollment();
        await services.settings.setBiometricUnlockEnabled(false);
        if (mounted) {
          setState(() => _enrolled = false);
          showPnToast(context, 'Biometric unlock removed');
        }
      }
    } catch (error) {
      if (mounted) {
        showPnToast(context, safeErrorMessage(error), kind: PnToastKind.error);
      }
    } finally {
      if (mounted) {
        setState(() => _biometricBusy = false);
      }
    }
  }

  Future<void> _deleteVault() async {
    final services = AppScope.of(context);
    final first = await showPnConfirmDialog(
      context,
      title: 'Delete this vault?',
      message:
          'The encrypted vault file on this device will be removed. Export an encrypted backup '
          'first if there is any chance you will need this data. This cannot be undone.',
      confirmLabel: 'Continue',
      destructive: true,
    );
    if (!first || !mounted) {
      return;
    }
    final second = await showPnConfirmDialog(
      context,
      title: 'Last confirmation',
      message:
          'Every item, category and setting tied to this vault will be gone. There is no '
          'recovery without a backup and its passphrase.',
      confirmLabel: 'Delete everything',
      destructive: true,
    );
    if (!second || !mounted) {
      return;
    }
    try {
      await services.biometrics.removeEnrollment();
      await services.settings.setBiometricUnlockEnabled(false);
      await services.vault.deleteVault();
      if (mounted) {
        showPnToast(context, 'Vault deleted', kind: PnToastKind.warning);
      }
    } catch (error) {
      if (mounted) {
        showPnToast(context, safeErrorMessage(error), kind: PnToastKind.error);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final colors = context.colors;
    final settings = services.settings.settings;
    final mobile = context.isMobileLayout;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text('Settings', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          'Appearance, security, data and privacy controls.',
          style: Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(color: colors.textMuted),
        ),
        const SizedBox(height: AppSpacing.xl),
        _SettingsCard(
          title: 'Appearance',
          subtitle: 'The theme can follow the system or be chosen manually.',
          children: <Widget>[
            const SizedBox(height: AppSpacing.sm),
            PnSegmentedControl<AppThemeMode>(
              value: settings.themeMode,
              items: const <({
                AppThemeMode value,
                String label,
                IconData? icon
              })>[
                (
                  value: AppThemeMode.system,
                  label: 'System',
                  icon: Icons.brightness_auto_rounded
                ),
                (
                  value: AppThemeMode.light,
                  label: 'Light',
                  icon: Icons.light_mode_outlined
                ),
                (
                  value: AppThemeMode.dark,
                  label: 'Dark',
                  icon: Icons.dark_mode_outlined
                ),
              ],
              onChanged: (mode) => services.settings.setThemeMode(mode),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        _SettingsCard(
          title: 'Security',
          subtitle: 'Locking, biometrics and clipboard behaviour.',
          children: <Widget>[
            PnSelectRow<int>(
              title: 'Auto-lock after inactivity',
              subtitle: 'The vault locks and clears sensitive state.',
              value: settings.autoLockMinutes,
              items: kAutoLockMinuteOptions
                  .map((minutes) => (
                        value: minutes,
                        label: minutes == 1 ? '1 minute' : '$minutes minutes',
                      ))
                  .toList(growable: false),
              onChanged: (value) => services.settings.setAutoLockMinutes(value),
            ),
            const Divider(),
            PnSwitchRow(
              title: 'Lock when the app goes to the background',
              subtitle:
                  'Recommended. On Android the vault locks when the app is hidden; on Windows when it is minimised.',
              value: settings.lockOnBackground,
              onChanged: (value) =>
                  services.settings.setLockOnBackground(value),
            ),
            const Divider(),
            PnSelectRow<int>(
              title: 'Clear copied secrets after',
              subtitle:
                  'PASSNEST clears only values it copied. Clipboard managers may keep their own copies.',
              value: settings.clipboardClearSeconds,
              items: kClipboardSecondOptions
                  .map((seconds) => (
                        value: seconds,
                        label: seconds == 0
                            ? 'Never (not recommended)'
                            : '$seconds seconds',
                      ))
                  .toList(growable: false),
              onChanged: (value) =>
                  services.settings.setClipboardClearSeconds(value),
            ),
            const Divider(),
            PnSwitchRow(
              title: 'Biometric unlock',
              subtitle: _biometricBusy
                  ? 'Waiting for the system prompt…'
                  : _biometricSubtitle,
              value: _enrolled && settings.biometricUnlockEnabled,
              onChanged: _biometricPossible && !_biometricBusy
                  ? _toggleBiometric
                  : null,
            ),
            const Divider(),
            _ActionRow(
              icon: Icons.lock_reset_rounded,
              title: 'Change master passphrase',
              subtitle: 'Re-wraps the vault key with a new Argon2id salt.',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ChangePassphrasePage(),
                ),
              ),
            ),
            _ActionRow(
              icon: Icons.lock_outline_rounded,
              title: 'Lock vault now',
              subtitle: 'Closes the vault and clears the clipboard.',
              onTap: () => services.autoLock.lockNow(),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        const _SettingsCard(
          title: 'Updates',
          subtitle: 'New versions come from GitHub and are checked before they install.',
          children: <Widget>[UpdateSettings()],
        ),
        const SizedBox(height: AppSpacing.md),
        _SettingsCard(
          title: 'Generator defaults',
          subtitle:
              'Remembered locally: length, character types and passphrase options.',
          children: <Widget>[
            _ActionRow(
              icon: Icons.auto_awesome_outlined,
              title: 'Open the generator',
              subtitle: '${settings.generatorLength} characters · '
                  '${[
                if (settings.generatorUppercase) 'A-Z',
                if (settings.generatorLowercase) 'a-z',
                if (settings.generatorDigits) '0-9',
                if (settings.generatorSymbols) 'symbols',
              ].join(', ')}'
                  '${settings.generatorAvoidAmbiguous ? ' · no ambiguous' : ''}',
              onTap: () => widget.onOpenSection(ShellSection.generator),
            ),
            _ActionRow(
              icon: Icons.short_text_rounded,
              title: 'Passphrase defaults',
              subtitle:
                  '${settings.passphraseWords} words · separator "${settings.passphraseSeparator == ' ' ? 'space' : settings.passphraseSeparator}"'
                  '${settings.passphraseIncludeNumber ? ' · number' : ''}',
              onTap: () => widget.onOpenSection(ShellSection.generator),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        _SettingsCard(
          title: 'Vault',
          subtitle: 'Encrypted local storage and cryptographic parameters.',
          children: <Widget>[
            FutureBuilder<VaultStorageInfo?>(
              future: _storageInfo,
              builder: (context, snapshot) {
                final info = snapshot.data;
                return Column(
                  children: <Widget>[
                    PnInfoRow(
                      label: 'File',
                      value: info?.path ?? services.storage.vaultFile.path,
                      mono: true,
                    ),
                    PnInfoRow(
                      label: 'Size',
                      value: info == null ? '—' : formatBytes(info.sizeBytes),
                      mono: true,
                    ),
                    PnInfoRow(
                      label: 'Modified',
                      value: info == null
                          ? '—'
                          : Formats.dateTime(info.modifiedAt),
                      mono: true,
                    ),
                  ],
                );
              },
            ),
            const Divider(),
            PnInfoRow(
              label: 'Key derivation',
              value: services.session.kdfParameters?.summaryLabel ??
                  'Argon2id (vault locked)',
            ),
            const PnInfoRow(
              label: 'Encryption',
              value: 'AES-256-GCM · 96-bit nonce · 128-bit tag',
            ),
            PnInfoRow(
              label: 'Vault schema',
              value: 'v${services.vault.document.schemaVersion}',
              mono: true,
            ),
            PnInfoRow(
              label: 'Created',
              value: Formats.dateTime(services.vault.document.createdAt),
            ),
            PnInfoRow(
              label: 'Contents',
              value:
                  '${services.vault.records.length} items · ${services.vault.document.categories.length} categories',
            ),
            const PnInfoRow(
              label: 'Backup format',
              value: 'passnest.backup v1 (.pnvault)',
            ),
            const SizedBox(height: AppSpacing.sm),
            _ActionRow(
              icon: Icons.file_download_outlined,
              title: 'Import passwords',
              subtitle: 'Browser CSV and universal CSV import with preview.',
              onTap: () => widget.onOpenSection(ShellSection.importData),
            ),
            _ActionRow(
              icon: Icons.phonelink_lock_rounded,
              title: 'Autofill',
              subtitle: 'Android Autofill Service and Windows browser extension setup.',
              onTap: () => widget.onOpenSection(ShellSection.autofill),
            ),
            _ActionRow(
              icon: Icons.settings_backup_restore_rounded,
              title: 'Backup & restore',
              subtitle: services.settings.lastBackupAt == null
                  ? 'No backup created yet — your only recovery path is missing.'
                  : 'Last backup ${Formats.relative(services.settings.lastBackupAt)}.',
              onTap: () => widget.onOpenSection(ShellSection.backup),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        _SettingsCard(
          title: 'Data',
          subtitle: 'Deleting the vault is permanent.',
          children: <Widget>[
            _ActionRow(
              icon: Icons.delete_forever_outlined,
              title: 'Delete vault from this device',
              subtitle:
                  'Removes the encrypted vault and biometric enrollment. Requires confirmation twice.',
              destructive: true,
              onTap: _deleteVault,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        _SettingsCard(
          title: 'About',
          subtitle: 'Privacy information and version details.',
          children: <Widget>[
            _ActionRow(
              icon: Icons.shield_outlined,
              title: 'Security information',
              subtitle:
                  'Encryption, key hierarchy, limitations and honest claims.',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SecurityInfoPage(),
                ),
              ),
            ),
            _ActionRow(
              icon: Icons.info_outline_rounded,
              title: 'About PASSNEST',
              subtitle: 'Version ${services.appVersion} · offline by design.',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const AboutPage()),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: Row(
                children: <Widget>[
                  Icon(Icons.wifi_off_rounded,
                      size: 12, color: colors.textMuted),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      'No network access · no account · no telemetry',
                      style: AppTypography.mono(
                        context,
                        size: 10.5,
                        color: colors.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xxl),
      ],
    );

    if (mobile) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.md,
          AppSpacing.lg,
          AppSpacing.xxl,
        ),
        children: <Widget>[content],
      );
    }

    return ListView(
      padding: PageInsets.all(context),
      children: <Widget>[
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: content,
          ),
        ),
      ],
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({
    required this.title,
    required this.subtitle,
    required this.children,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return PnCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          PnSectionHeader(title: title, subtitle: subtitle),
          const SizedBox(height: AppSpacing.sm),
          ...children,
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tint = destructive ? colors.danger : colors.accent;
    return Material(
      color: Colors.transparent,
      borderRadius: AppRadii.allSm,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadii.allSm,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 17, color: tint),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            color: destructive ? colors.danger : null,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(subtitle,
                        style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded,
                  size: 18, color: colors.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}
