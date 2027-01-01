import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../autofill/android_autofill_bridge.dart';
import '../../autofill/windows_autofill_bridge.dart';
import '../../core/constants/app_metrics.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/components/pn_inputs.dart';
import '../../design/theme/app_colors.dart';
import '../../design/theme/app_typography.dart';
import 'extension_install_dialog.dart';

/// Cross-platform Autofill Setup, Status, Supported Browsers & Troubleshooting.
class AutofillScreen extends StatefulWidget {
  const AutofillScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<AutofillScreen> createState() => _AutofillScreenState();
}

class _AutofillScreenState extends State<AutofillScreen> {
  AndroidAutofillStatus _androidStatus = AndroidAutofillStatus.unavailable;
  WindowsNativeMessagingStatus _windowsStatus =
      WindowsNativeMessagingStatus.unavailable;
  final TextEditingController _customExtIdController = TextEditingController();
  bool _loading = true;
  bool _busy = false;
  bool _initialized = false;
  late final List<InstalledBrowser> _browsers =
      _isWindows ? InstalledBrowser.find() : const <InstalledBrowser>[];

  bool get _isAndroid => !kIsWeb && Platform.isAndroid;
  bool get _isWindows => !kIsWeb && Platform.isWindows;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _refreshStatus();
    }
  }

  @override
  void dispose() {
    _customExtIdController.dispose();
    super.dispose();
  }

  Future<void> _refreshStatus() async {
    final services = AppScope.of(context);
    setState(() => _loading = true);
    final android = await services.autofill.android.getStatus();
    final windows = await services.autofill.windows.getStatus();
    final savedCustomIds = services.preferences.readAllowedExtensionIds();
    if (!mounted) {
      return;
    }
    setState(() {
      _androidStatus = android;
      _windowsStatus = windows;
      _customExtIdController.text = savedCustomIds.join(', ');
      _loading = false;
    });
  }

  Future<void> _openAndroidSettings() async {
    final services = AppScope.of(context);
    final opened = await services.autofill.android.openAutofillSettings();
    if (!mounted) {
      return;
    }
    if (!opened) {
      showPnToast(
        context,
        'Open Android Settings → Passwords, passkeys & autofill → select PASSNEST.',
        kind: PnToastKind.warning,
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (mounted) {
      await _refreshStatus();
    }
  }

  Future<void> _registerWindowsHost() async {
    final services = AppScope.of(context);
    setState(() => _busy = true);
    final extraIds = _customExtIdController.text
        .split(RegExp(r'[\s,;]+'))
        .map((s) => s.trim().toLowerCase())
        .where((s) => RegExp(r'^[a-p]{32}$').hasMatch(s))
        .toList(growable: false);

    final res = await services.autofill.windows.registerNativeMessagingHosts(
      extraExtensionIds: extraIds,
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _windowsStatus = res.status;
      _busy = false;
    });
    if (res.ok) {
      showPnToast(
        context,
        'Native Messaging Host registered for Edge, Chrome, Brave and Firefox.',
        kind: PnToastKind.success,
      );
    } else {
      showPnToast(
        context,
        res.error ?? 'Could not register Native Messaging Host.',
        kind: PnToastKind.error,
      );
    }
  }

  Future<void> _unregisterWindowsHost() async {
    final services = AppScope.of(context);
    setState(() => _busy = true);
    final res =
        await services.autofill.windows.unregisterNativeMessagingHosts();
    if (!mounted) {
      return;
    }
    setState(() {
      _windowsStatus = res.status;
      _busy = false;
    });
    showPnToast(context, 'Native Messaging Host registration removed.');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return ListView(
      padding: PageInsets.all(context),
      children: <Widget>[
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (!widget.embedded) ...<Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text('Autofill',
                                style:
                                    Theme.of(context).textTheme.headlineSmall),
                            const SizedBox(height: AppSpacing.xxs),
                            Text(
                              'Native Android Autofill Service & Windows Browser Extension via local-only IPC.',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(color: colors.textMuted),
                            ),
                          ],
                        ),
                      ),
                      PnButton(
                        label: 'Refresh status',
                        icon: Icons.refresh_rounded,
                        variant: PnButtonVariant.secondary,
                        compact: true,
                        onPressed: _loading ? null : _refreshStatus,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                ],
                _buildStatusCard(context),
                const SizedBox(height: AppSpacing.md),
                if (_isAndroid) ...<Widget>[
                  _buildAndroidSetupCard(context),
                  const SizedBox(height: AppSpacing.md),
                  _buildWindowsSetupCard(context),
                ] else ...<Widget>[
                  _buildWindowsSetupCard(context),
                  const SizedBox(height: AppSpacing.md),
                  _buildAndroidSetupCard(context),
                ],
                const SizedBox(height: AppSpacing.md),
                _buildSupportedBrowsersCard(context),
                const SizedBox(height: AppSpacing.md),
                _buildTroubleshootingCard(context),
                const SizedBox(height: AppSpacing.xxl),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStatusCard(BuildContext context) {
    final colors = context.colors;

    String statusLabel;
    Color statusColor;
    if (_loading) {
      statusLabel = 'Checking…';
      statusColor = colors.textMuted;
    } else if (_isAndroid) {
      statusLabel = _androidStatus.enabled
          ? 'Android Autofill Active'
          : (_androidStatus.supported
              ? 'Not enabled in Android Settings'
              : 'Unsupported Android version');
      statusColor = _androidStatus.enabled ? colors.success : colors.warning;
    } else if (_isWindows) {
      statusLabel =
          _windowsStatus.pipeRunning && _windowsStatus.anyBrowserRegistered
              ? 'Windows IPC Ready'
              : (_windowsStatus.pipeRunning
                  ? 'IPC running · Host not registered'
                  : 'Windows IPC inactive');
      statusColor =
          _windowsStatus.pipeRunning && _windowsStatus.anyBrowserRegistered
              ? colors.success
              : colors.warning;
    } else {
      statusLabel = 'Platform idle';
      statusColor = colors.textMuted;
    }

    return PnCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          PnSectionHeader(
            title: 'Autofill status',
            subtitle:
                'Logins, one-time codes and passkeys in your browser and apps, only where they belong.',
            trailing: PnBadge(label: statusLabel, color: statusColor),
          ),
          const SizedBox(height: AppSpacing.md),
          PnInfoRow(
            label: 'Platform',
            value: _isWindows
                ? 'Windows Desktop (Named Pipe + Native Messaging)'
                : (_isAndroid
                    ? 'Android (API ${_androidStatus.apiLevel} · Autofill Framework)'
                    : Platform.operatingSystem),
          ),
          const PnInfoRow(
            label: 'Matching safety',
            value:
                'Normalized hostname · Punycode/IDN protection · multi-tenant suffix isolation · no substring matching',
          ),
          const PnInfoRow(
            label: 'Vault lock enforcement',
            value:
                'Locked vaults reject credential requests until authenticated with master passphrase or biometrics',
          ),
        ],
      ),
    );
  }

  Widget _buildWindowsSetupCard(BuildContext context) {
    final colors = context.colors;

    return PnCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          PnSectionHeader(
            title: 'Windows Browser Extension Setup',
            subtitle:
                'Connects Edge, Chrome, Brave, and Firefox to PASSNEST via Native Messaging over a user-scoped Windows Named Pipe (no HTTP server).',
            trailing: PnBadge(
              label: _isWindows
                  ? (_windowsStatus.anyBrowserRegistered
                      ? 'Host registered'
                      : 'Setup required')
                  : 'Windows only',
              color: _windowsStatus.anyBrowserRegistered
                  ? colors.success
                  : colors.textMuted,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (_isWindows) ...<Widget>[
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: <Widget>[
                for (final browser in _browsers)
                  PnButton(
                    label: 'Install in ${browser.name}',
                    icon: Icons.extension_outlined,
                    onPressed: _busy
                        ? null
                        : () async {
                            await installExtension(context, browser);
                            if (mounted) {
                              await _refreshStatus();
                            }
                          },
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            PnInfoRow(
              label: 'Local IPC pipe',
              value: _windowsStatus.pipeRunning
                  ? 'Active (current-user SID DACL + session token)'
                  : 'Not running',
            ),
            PnInfoRow(
              label: 'Native Messaging Host',
              value: _windowsStatus.nmhPath.isEmpty
                  ? 'passnest_nmh.exe (not detected)'
                  : _windowsStatus.nmhPath,
              mono: true,
            ),
            PnInfoRow(
              label: 'Default Chromium ID',
              value: WindowsAutofillBridge.defaultChromiumExtensionId,
              mono: true,
            ),
            PnInfoRow(
              label: 'Firefox Extension ID',
              value: WindowsAutofillBridge.defaultFirefoxExtensionId,
              mono: true,
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: <Widget>[
                PnBadge(
                  label:
                      'Edge: ${_windowsStatus.edgeRegistered ? 'Registered' : 'Not registered'}',
                  color: _windowsStatus.edgeRegistered
                      ? colors.success
                      : colors.textMuted,
                ),
                PnBadge(
                  label:
                      'Chrome: ${_windowsStatus.chromeRegistered ? 'Registered' : 'Not registered'}',
                  color: _windowsStatus.chromeRegistered
                      ? colors.success
                      : colors.textMuted,
                ),
                PnBadge(
                  label:
                      'Brave: ${_windowsStatus.braveRegistered ? 'Registered' : 'Not registered'}',
                  color: _windowsStatus.braveRegistered
                      ? colors.success
                      : colors.textMuted,
                ),
                PnBadge(
                  label:
                      'Firefox: ${_windowsStatus.firefoxRegistered ? 'Registered' : 'Not registered'}',
                  color: _windowsStatus.firefoxRegistered
                      ? colors.success
                      : colors.textMuted,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            PnTextField(
              controller: _customExtIdController,
              label: 'Additional Chromium Extension IDs (optional)',
              hint: 'Only needed if repackaged without manifest key',
              mono: true,
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: <Widget>[
                PnButton(
                  label:
                      _busy ? 'Registering…' : 'Register Native Messaging Host',
                  icon: Icons.extension_outlined,
                  loading: _busy,
                  onPressed: _busy ? null : _registerWindowsHost,
                ),
                if (_windowsStatus.anyBrowserRegistered)
                  PnButton(
                    label: 'Unregister',
                    variant: PnButtonVariant.secondary,
                    onPressed: _busy ? null : _unregisterWindowsHost,
                  ),
              ],
            ),
            if (!_windowsStatus.nmhExists) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              const PnNotice(
                title: 'passnest_nmh.exe missing beside passnest.exe',
                message:
                    'Rebuild the Windows application with "flutter build windows --release" so passnest_nmh.exe is placed alongside passnest.exe.',
                tone: PnToastKind.warning,
                icon: Icons.build_outlined,
              ),
            ],
            const SizedBox(height: AppSpacing.md),
          ],
          Text(
            'Browser extension installation steps:',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'The buttons above lead through this. By hand:\n'
            '1. Click "Register Native Messaging Host" above (writes per-user HKCU registry keys; no admin rights required).\n'
            '2. Open edge://extensions, chrome://extensions, or brave://extensions and turn on Developer mode.\n'
            '3. Click "Load unpacked" and choose the folder browser_extension next to passnest.exe.\n'
            '4. Pin the PASSNEST extension icon to your toolbar. Keep PASSNEST open and unlocked when autofilling.\n'
            '5. Logins, one-time codes, new passwords and passkeys then appear in the fields of websites. '
            'Shortcuts: Alt+Shift+U fills the login, Alt+Shift+O the code, Alt+Shift+G a new password.\n'
            '6. For Firefox (128 or newer), use the package passnest-extension-firefox.zip from the release page with about:debugging.',
            style: AppTypography.mono(
              context,
              size: 11.5,
              color: colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAndroidSetupCard(BuildContext context) {
    final colors = context.colors;

    return PnCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          PnSectionHeader(
            title: 'Android Autofill Setup',
            subtitle:
                'Native Android Autofill Framework service (no accessibility hacks).',
            trailing: PnBadge(
              label: _isAndroid
                  ? (_androidStatus.enabled ? 'Enabled' : 'Disabled')
                  : 'Android only',
              color: _androidStatus.enabled ? colors.success : colors.textMuted,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (_isAndroid) ...<Widget>[
            Row(
              children: <Widget>[
                PnButton(
                  label: _androidStatus.enabled
                      ? 'Open Android Autofill Settings'
                      : 'Enable PASSNEST Autofill',
                  icon: Icons.phonelink_lock_rounded,
                  onPressed: _openAndroidSettings,
                ),
              ],
            ),
            if (_androidStatus.apiLevel >= 34) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: Alignment.centerLeft,
                child: PnButton(
                  label: 'Use PASSNEST for passkeys',
                  icon: Icons.key_rounded,
                  variant: PnButtonVariant.secondary,
                  onPressed: () async {
                    final opened = await AppScope.of(context)
                        .autofill
                        .android
                        .openPasskeySettings();
                    if (!opened && context.mounted) {
                      showPnToast(
                          context,
                          'Open Android Settings → Passwords, passkeys & '
                          'accounts, and turn on PASSNEST.',
                          kind: PnToastKind.warning);
                    }
                  },
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
          ],
          const PnInfoRow(
            label: 'Step 1',
            value:
                'Open Android Settings → Passwords, passkeys & accounts (or System → Languages & input → Autofill service).',
          ),
          const PnInfoRow(
            label: 'Step 2',
            value: 'Select "PASSNEST Autofill" as your preferred service.',
          ),
          const PnInfoRow(
            label: 'Step 3',
            value:
                'Open any app or browser login form, tap the username or password field, and choose PASSNEST.',
          ),
          const PnInfoRow(
            label: 'Step 4',
            value:
                'Authenticate with your master passphrase or fingerprint/face unlock, then pick the matching account.',
          ),
        ],
      ),
    );
  }

  Widget _buildSupportedBrowsersCard(BuildContext context) {
    return PnCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: const <Widget>[
          PnSectionHeader(
            title: 'Supported browsers & platforms',
            subtitle: 'Officially supported autofill targets.',
          ),
          SizedBox(height: AppSpacing.md),
          PnInfoRow(
            label: 'Windows browsers',
            value:
                'Microsoft Edge (MV3) · Google Chrome (MV3) · Brave Browser (MV3) · Mozilla Firefox (MV3)',
          ),
          PnInfoRow(
            label: 'Android apps & browsers',
            value:
                'Native Android apps, Chrome, Edge, Brave, Firefox, Samsung Internet, and standard Android WebViews',
          ),
          PnInfoRow(
            label: 'Multi-step logins',
            value:
                'Supported on both Windows extension (DOM observer + manual fill) and Android (single-field username/password steps)',
          ),
        ],
      ),
    );
  }

  Widget _buildTroubleshootingCard(BuildContext context) {
    return PnCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: const <Widget>[
          PnSectionHeader(
            title: 'Troubleshooting',
            subtitle: 'Common checks when autofill suggestions do not appear.',
          ),
          SizedBox(height: AppSpacing.md),
          PnInfoRow(
            label: 'Vault is locked',
            value:
                'PASSNEST never releases credentials while locked. Unlock your vault with your master passphrase or biometrics.',
          ),
          PnInfoRow(
            label: 'Domain mismatch',
            value:
                'Verify the saved Website URL matches the site domain. Lookalike domains and sibling hosting subdomains (e.g. github.io) are intentionally isolated.',
          ),
          PnInfoRow(
            label: 'Custom web login forms',
            value:
                'Click inside the username or password field, open the PASSNEST extension popup, and use "Fill this field".',
          ),
          PnInfoRow(
            label: 'Desktop app restarted',
            value:
                'When PASSNEST restarts, it creates a fresh ephemeral IPC session token automatically; click Refresh in the extension popup.',
          ),
          PnInfoRow(
            label: 'Android browser autofill',
            value:
                'In Chrome/Edge on Android, ensure Settings → Autofill services is set to "Autofill using another service" if Chrome hides third-party providers.',
          ),
        ],
      ),
    );
  }
}
