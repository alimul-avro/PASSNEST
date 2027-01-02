import 'dart:async';

import 'package:flutter/material.dart';

import 'application/app_services.dart';
import 'design/components/pn_feedback.dart';
import 'design/theme/app_theme.dart';
import 'features/autofill/android_autofill_auth_screen.dart';
import 'features/autofill/passkey_dialog.dart';
import 'features/autotype/auto_type_dialog.dart';
import 'features/onboarding/onboarding_flow.dart';
import 'features/shell/home_shell.dart';
import 'features/sync/phone_unlock_dialog.dart';
import 'features/unlock/unlock_screen.dart';
import 'application/vault_session.dart';
import 'design/brand/passnest_logo.dart';
import 'design/theme/app_colors.dart';
import 'core/constants/app_metrics.dart';
import 'core/services/update_widgets.dart';

/// Root widget. Owns the theme, the service scope and the vault gate.
class PassNestApp extends StatefulWidget {
  const PassNestApp({super.key, required this.services});

  final AppServices services;

  @override
  State<PassNestApp> createState() => _PassNestAppState();
}

class _PassNestAppState extends State<PassNestApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    widget.services.session.addListener(_handleSessionState);
    widget.services.autoType.addListener(_showAutoType);
    widget.services.autofill.windows.passkeys.addListener(_showPasskey);
    widget.services.sync.phoneUnlock.addListener(_showPhoneAsk);
    widget.services.sync.news.addListener(_showNews);
  }

  /// Tells what another device just changed.
  void _showNews() {
    final text = widget.services.sync.news.value;
    final at = _navigatorKey.currentState?.overlay?.context;
    if (text != null &&
        at != null &&
        at.mounted &&
        widget.services.session.isUnlocked &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.hidden) {
      showPnToast(at, text, kind: PnToastKind.success);
    }
  }

  bool _phoneAskOpen = false;

  /// On a phone: asks whether a PC may be unlocked.
  Future<void> _showPhoneAsk() async {
    final unlock = widget.services.sync.phoneUnlock;
    if (_phoneAskOpen || unlock.ask == null) {
      return;
    }
    _phoneAskOpen = true;
    await WidgetsBinding.instance.endOfFrame;
    final at = _navigatorKey.currentContext;
    if (at != null && at.mounted && widget.services.session.isUnlocked) {
      await showPhoneAskDialog(at);
    }
    _phoneAskOpen = false;
  }

  /// Asks about a website that wants to use a passkey.
  Future<void> _showPasskey() async {
    final passkeys = widget.services.autofill.windows.passkeys;
    final request = passkeys.pending;
    if (request == null) {
      return;
    }
    await WidgetsBinding.instance.endOfFrame;
    final at = _navigatorKey.currentContext;
    if (at != null &&
        at.mounted &&
        passkeys.pending == request &&
        widget.services.session.isUnlocked) {
      await showPasskeyDialog(at);
    }
  }

  bool _autoTypeOpen = false;

  /// Asks what to type into the window where the shortcut was pressed.
  Future<void> _showAutoType() async {
    final autoType = widget.services.autoType;
    if (_autoTypeOpen ||
        autoType.pending == null ||
        !widget.services.session.isUnlocked) {
      return;
    }
    _autoTypeOpen = true;
    await WidgetsBinding.instance.endOfFrame;
    final at = _navigatorKey.currentContext;
    if (at != null && at.mounted && widget.services.session.isUnlocked) {
      await showAutoTypeDialog(at);
    }
    _autoTypeOpen = false;
  }

  @override
  void dispose() {
    widget.services.session.removeListener(_handleSessionState);
    widget.services.autoType.removeListener(_showAutoType);
    widget.services.autofill.windows.passkeys.removeListener(_showPasskey);
    widget.services.sync.phoneUnlock.removeListener(_showPhoneAsk);
    widget.services.sync.news.removeListener(_showNews);
    super.dispose();
  }

  /// On lock: dismiss every pushed route (record forms, detail pages, dialogs)
  /// and clear the clipboard, so no previously displayed secret can remain
  /// visible above the lock screen.
  void _handleSessionState() {
    if (widget.services.session.isUnlocked) {
      unawaited(_showAutoType());
      return;
    }
    unawaited(widget.services.clipboard.clearNow());
    _navigatorKey.currentState?.popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final isAndroidAutofillLaunch =
        WidgetsBinding.instance.platformDispatcher.defaultRouteName ==
            '/autofill';
    return AppScope(
      services: widget.services,
      child: AnimatedBuilder(
        animation: widget.services.settings,
        builder: (context, _) {
          final settings = widget.services.settings;
          return MaterialApp(
            title: 'PASSNEST',
            navigatorKey: _navigatorKey,
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: settings.themeMode,
            home: isAndroidAutofillLaunch
                ? const AndroidAutofillAuthScreen()
                : const VaultGate(),
            builder: (context, child) => UpdateGate(
              child: child ?? const SizedBox.shrink(),
            ),
          );
        },
      ),
    );
  }
}

/// Switches between first-run setup, the lock screen and the vault.
class VaultGate extends StatefulWidget {
  const VaultGate({super.key});

  @override
  State<VaultGate> createState() => _VaultGateState();
}

class _VaultGateState extends State<VaultGate> {
  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    return AnimatedBuilder(
      animation: services.session,
      builder: (context, _) {
        final session = services.session;
        switch (session.state) {
          case VaultState.initializing:
            return const _SplashScreen(message: 'Opening your vault…');
          case VaultState.needsSetup:
            return const OnboardingFlow();
          case VaultState.locked:
            return const UnlockScreen();
          case VaultState.unlocked:
            return Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (_) => services.autoLock.registerActivity(),
              onPointerSignal: (_) => services.autoLock.registerActivity(),
              child: const HomeShell(),
            );
        }
      },
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.background,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const PassNestMark(size: 64),
            const SizedBox(height: AppSpacing.xl),
            Text(
              'PASSNEST',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    letterSpacing: 2.4,
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              AppServices.tagline,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: colors.textMuted),
            ),
            const SizedBox(height: AppSpacing.xxl),
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              message,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: colors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}
