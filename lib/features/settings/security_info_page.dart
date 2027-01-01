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
    final kdf = services.session.kdfParameters;

    return PnPageScaffold(
      title: 'Security information',
      subtitle:
          'How the vault is protected, and what that protection does not cover.',
      maxWidth: 760,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _Section(
            title: 'Encryption',
            body: services.session.isKdbx
                ? 'Your database is a KeePass file (.kdbx, version 4). It is encrypted with '
                    'AES-256 or ChaCha20 under a new random key for each write. Each block has '
                    'an HMAC-SHA-256, so a changed file doesn\'t open. Passwords are encrypted '
                    'a second time inside of it.'
                : 'This vault has the older format of PASSNEST: AES-256-GCM with a new random '
                    'nonce for each write. You can convert it to a KeePass database (.kdbx) in '
                    'the settings.',
          ),
          _Section(
            title: 'Master passphrase',
            body: services.session.isKdbx
                ? 'Your master passphrase is never stored. Argon2 turns it, together with your '
                    'key file if you use one, into the key of the database. Argon2 needs much '
                    'memory and time for each try, which slows down anyone who guesses. New '
                    'databases get a setting that takes about a second on this device.'
                : 'Your master passphrase is never stored. Argon2id turns it into a key that '
                    'protects the random key of the vault.',
          ),
          if (kdf != null)
            _Section(
              title: 'Current parameters',
              body: '${kdf.summaryLabel}\n'
                  'Salt: ${kdf.salt.length} bytes (random per vault)',
              mono: true,
            ),
          _Section(
            title: 'Where your data is',
            body:
                'In one encrypted file: ${services.storage.vaultFile.path}\n\n'
                'PASSNEST writes a new file first and then puts it in the place of the old one, '
                'so that a power cut can\'t damage it. Older copies are kept next to it. Nothing '
                'unencrypted is written to the disk, except for what you export yourself.',
          ),
          const _Section(
            title: 'Internet access',
            body:
                'PASSNEST uses the internet for two things, and only while "Internet access" is '
                'on in the settings. It looks for updates on GitHub. And when you start the '
                'check for leaked passwords, it sends the first 5 of 40 characters of a '
                'fingerprint (SHA-1) of each password to haveibeenpwned.com, which answers with '
                'hundreds of possible matches. Your passwords and accounts are never sent.',
          ),
          const _Section(
            title: 'Local sync',
            body:
                'Local sync is off until you turn it on. It connects your own devices directly in '
                'your network, and not through a server. Two devices have to be paired with a '
                'code first. Everything between them is encrypted from end to end, and addresses '
                'outside of private networks are refused.',
          ),
          const _Section(
            title: 'Clipboard',
            body:
                'Copied secrets can be cleared automatically after a timeout you choose. PASSNEST '
                'clears the clipboard only when it still contains the exact value it copied. '
                'Secrets are marked so that the clipboard history of Windows and the preview of '
                'Android leave them out. Clipboard managers of other makers may ignore that.',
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
                'to the background (optional), when Windows is locked or goes to sleep '
                '(optional), and when it resumes after being suspended longer '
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
