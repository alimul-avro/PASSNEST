import 'package:flutter/widgets.dart';

import '../autofill/autofill_coordinator.dart';
import '../backup/backup_codec.dart';
import '../backup/backup_file_gateway.dart';
import '../backup/backup_service.dart';
import '../core/app_version.dart';
import '../core/constants/app_metrics.dart';
import '../crypto/vault_crypto_engine.dart';
import '../data/preferences_store.dart';
import '../data/secure_key_store.dart';
import '../data/vault_storage.dart';
import '../design/theme/theme_controller.dart';
import '../import/import_service.dart';
import 'auth_service.dart';
import 'auto_lock_service.dart';
import 'biometric_service.dart';
import 'clipboard_service.dart';
import 'vault_controller.dart';
import 'vault_session.dart';

/// Composition root. Everything is constructed once and injected downwards;
/// no screen reaches for globals or singletons.
class AppServices {
  AppServices({
    required this.session,
    required this.vault,
    required this.authService,
    required this.settings,
    required this.preferences,
    required this.biometrics,
    required this.clipboard,
    required this.autoLock,
    required this.backup,
    required this.importService,
    required this.autofill,
    required this.storage,
    required this.cryptoEngine,
    required this.appVersion,
  });

  final VaultSession session;
  final VaultController vault;
  final AuthService authService;
  final SettingsController settings;
  final PreferencesStore preferences;
  final BiometricService biometrics;
  final ClipboardService clipboard;
  final AutoLockService autoLock;
  final BackupService backup;
  final ImportService importService;
  final AutofillCoordinator autofill;
  final VaultStorage storage;
  final VaultCryptoEngine cryptoEngine;
  final String appVersion;

  static const String appName = 'PASSNEST';
  static const String tagline = 'Your Passwords. Your Privacy. Your Nest.';

  /// Builds the object graph. Optional overrides keep this testable without
  /// changing production behaviour.
  static Future<AppServices> bootstrap({
    VaultStorage? storageOverride,
    PreferencesStore? preferencesOverride,
    VaultCryptoEngine? cryptoEngineOverride,
    SecureKeyStore? secureKeyStoreOverride,
    BackupFileGateway? fileGatewayOverride,
    BiometricService? biometricsOverride,
    String appVersion = kAppVersion,
  }) async {
    final preferences = preferencesOverride ?? await PreferencesStore.open();
    final storage = storageOverride ?? await VaultStorage.openDefault();
    final cryptoEngine = cryptoEngineOverride ?? PassNestCryptoEngine();
    final secureKeyStore = secureKeyStoreOverride ?? SecureKeyStore();
    final settings = SettingsController(preferences);
    final authService = AuthService(preferences: preferences);
    final session = VaultSession(
      storage: storage,
      cryptoEngine: cryptoEngine,
      authService: authService,
      secureKeyStore: secureKeyStore,
    );
    final vault = VaultController(session: session);
    final biometrics =
        biometricsOverride ?? BiometricService(keyStore: secureKeyStore);
    final clipboard = ClipboardService(settings: settings);
    final autoLock = AutoLockService(session: session, settings: settings);
    final backup = BackupService(
      codec: BackupCodec(engine: cryptoEngine),
      fileGateway: fileGatewayOverride ?? const FilePickerBackupGateway(),
      appVersion: appVersion,
    );
    const importService = ImportService();
    final autofill = AutofillCoordinator(
      session: session,
      vault: vault,
      autoLock: autoLock,
      settings: settings,
      preferences: preferences,
      appVersion: appVersion,
    );

    await session.initialize();
    autoLock.start();
    autofill.start();

    return AppServices(
      session: session,
      vault: vault,
      authService: authService,
      settings: settings,
      preferences: preferences,
      biometrics: biometrics,
      clipboard: clipboard,
      autoLock: autoLock,
      backup: backup,
      importService: importService,
      autofill: autofill,
      storage: storage,
      cryptoEngine: cryptoEngine,
      appVersion: appVersion,
    );
  }

  Future<void> dispose() async {
    autofill.dispose();
    autoLock.dispose();
    clipboard.dispose();
    vault.dispose();
    session.dispose();
  }
}

/// Inherited access to the service graph.
class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.services, required super.child});

  final AppServices services;

  static AppServices of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope is missing from the widget tree.');
    return scope!.services;
  }

  static AppServices? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<AppScope>()?.services;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) => services != oldWidget.services;
}

/// Standard page padding that adapts to the available width.
class PageInsets {
  const PageInsets._();

  static EdgeInsets all(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < Breakpoints.mobile) {
      return const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.xxl,
      );
    }
    if (width < Breakpoints.desktop) {
      return const EdgeInsets.all(AppSpacing.xxl);
    }
    return const EdgeInsets.fromLTRB(
        AppSpacing.xxxl, AppSpacing.xxl, AppSpacing.xxxl, AppSpacing.xxxl);
  }
}
