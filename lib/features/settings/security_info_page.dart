import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/utils/formatters.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/layout/responsive.dart';
import '../../design/theme/app_colors.dart';

/// Plain-language description of how PASSNEST protects data, and of its limits.
/// No certification is claimed and none is implied.
class SecurityInfoPage extends StatelessWidget {
  const SecurityInfoPage({super.key});

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final colors = context.colors;
    final kdf = services.session.kdfParameters;

    return PnPageScaffold(
      title: 'Security information',
      subtitle:
          'How the vault is protected, and what that protection does not cover.',
      maxWidth: 760,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const _Section(
            title: 'Encryption',
            body:
                'Vault contents are encrypted with AES-256-GCM (96-bit random nonce per write, '
                '128-bit authentication tag). The format version, schema version, write counter '
                'and key-derivation parameters are authenticated as associated data, so changing '
                'any of them makes decryption fail instead of silently weakening the vault.',
          ),
          const _Section(
            title: 'Master passphrase and key hierarchy',
            body:
                'Your master passphrase is never stored. It is converted to bytes and passed to '
                'Argon2id together with a random 16-byte salt. The derived 256-bit key-encryption '
                'key wraps a random 256-bit data key, which in turn encrypts the vault. Changing '
                'the passphrase re-wraps the data key under a new salt; it does not re-encrypt the '
                'contents with a passphrase-derived key.',
          ),
          _Section(
            title: 'Current parameters',
            body: kdf == null
                ? 'The vault is locked, so its parameters are not loaded.'
                : '${kdf.summaryLabel}\nSalt: ${kdf.salt.length} bytes (random per vault)\n'
                    'Cipher: AES-256-GCM\nNonce: 96-bit random, unique per write',
            mono: kdf != null,
          ),
          _Section(
            title: 'Local storage',
            body:
                'The encrypted vault is a single file in this user account\'s private application '
                'data folder (${services.storage.vaultFile.path}). Writes are atomic: the new '
                'file is written and flushed first, the previous file is rotated to a .bak copy, '
                'and only then is the new file moved into place. No plaintext is written to '
                'temporary files, journals or databases, because no database is used.',
          ),
          const _Section(
            title: 'Clipboard',
            body:
                'Copied secrets can be cleared automatically after a timeout you choose. PASSNEST '
                'clears the clipboard only when it still contains the exact value it copied. It '
                'cannot remove copies retained by third-party clipboard managers, keyboard '
                'utilities or operating-system clipboard history.',
          ),
          const _Section(
            title: 'Biometric unlock',
            body:
                'Biometrics are a convenience gate, not an extra layer of cryptography. A '
                'successful biometric check releases a device-bound copy of the vault data key '
                'from the OS keystore (Android Keystore or Windows DPAPI). No fingerprint, face '
                'or biometric template is ever read, stored or transmitted by PASSNEST. If the '
                'stored key cannot open the vault — for example after a device change — it is '
                'discarded and the master passphrase is required.',
          ),
          const _Section(
            title: 'Automatic locking',
            body:
                'The vault locks after a configurable period without input, when the app is sent '
                'to the background (optional), and when it resumes after being suspended longer '
                'than the timeout. Locking clears the data key, drops the decrypted document, '
                'closes any open detail or edit screen and clears a pending clipboard value. '
                'Redrawing the previous content behind a lock overlay is not how locking works '
                'here: the vault UI is replaced.',
          ),
          const _Section(
            title: 'Backups',
            body:
                'Backups are encrypted with a separate passphrase and contain no biometric or '
                'device-bound material. They are portable between Windows and Android. Restoring '
                're-encrypts the contents with a fresh data key and the master passphrase you '
                'choose on the restoring device.',
          ),
          const _Section(
            title: 'What PASSNEST does not protect against',
            body:
                'A compromised operating system, malware running as your user, a hardware keylogger, '
                'or someone who knows your master passphrase can reach the vault while it is '
                'unlocked. An attacker who copies the encrypted file can attempt offline guessing; '
                'Argon2id makes each guess expensive but cannot make a weak passphrase strong. '
                'There is no protection against a determined attacker with physical control of an '
                'unlocked device.',
          ),
          const _Section(
            title: 'No certification claim',
            body:
                'PASSNEST has not been independently audited or certified. It uses standard, '
                'published primitives from a maintained cryptography package and keeps its '
                'security-critical decisions documented, but that is not the same as a third-party '
                'security audit.',
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: <Widget>[
              Icon(Icons.wifi_off_rounded, size: 13, color: colors.textMuted),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'No network permission is requested on Android and no HTTP client is linked into the app.',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: colors.textMuted),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          PnInfoRow(
            label: 'Generated',
            value: Formats.dateTime(DateTime.now()),
            mono: true,
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.body, this.mono = false});

  final String title;
  final String body;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: PnCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            PnSectionHeader(title: title),
            const SizedBox(height: AppSpacing.sm),
            SelectableText(
              body,
              style: mono
                  ? Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontFamily: 'JetBrainsMono',
                        height: 1.6,
                        color: colors.textSecondary,
                      )
                  : Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colors.textSecondary,
                        height: 1.6,
                      ),
            ),
          ],
        ),
      ),
    );
  }
}
