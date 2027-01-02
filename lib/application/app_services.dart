import 'dart:io';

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
import '../core/platform/system_bridge.dart';
import '../sync/local_sync_service.dart';
import 'auth_service.dart';
import 'auto_lock_service.dart';
import 'auto_type_service.dart';
import 'biometric_service.dart';
import 'clipboard_service.dart';
import 'database_service.dart';
import 'vault_controller.dart';
import 'vault_session.dart';

/// Composition root. Everything is constructed once and injected downwards;
/// no screen reaches for globals or singletons.
class AppServices {
  AppServices({
    required this.session,
    required this.databases,
    required this.sync,
    required this.autoType,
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
    required this.cryptoEngine,
    required this.appVersion,
  });

  final VaultSession session;
  final DatabaseService databases;
  final LocalSyncService sync;
  final AutoTypeService autoType;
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
  VaultStorage get storage => session.storage;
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
      clipboard: clipboard,
    );

    final databases = DatabaseService(
      session: session,
      home: storage,
      preferences: preferences,
    );

    final sync = LocalSyncService(
      session: session,
      vault: vault,
      settings: settings,
      folder: File(storage.path).parent.path,
      // The windows for autofill have an engine of their own. Only the app
      // itself is connected.
      allowed: WidgetsBinding.instance.platformDispatcher.defaultRouteName !=
          '/autofill',
    );
    final autoType = AutoTypeService(
      session: session,
      focusWindow: autofill.windows.focusDesktopWindow,
    );

    await databases.start();
    autoLock.start();
    autofill.start();
    _followSystem(settings, autoLock, autoType);

    return AppServices(
      session: session,
      databases: databases,
      sync: sync,
      autoType: autoType,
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
      cryptoEngine: cryptoEngine,
      appVersion: appVersion,
    );
  }

  /// Connects the settings with the functions of the system.
  static void _followSystem(SettingsController settings,
      AutoLockService autoLock, AutoTypeService autoType) {
    final system = SystemBridge.instance;
    system.onSystemLocked = () {
      if (settings.settings.lockOnSystemLock) {
        autoLock.lockNow();
      }
    };
    system.onLock = autoLock.lockNow;
    system.onAutoType = autoType.request;
    bool? protected;
    bool? shortcut;
    void apply() {
      final now = settings.settings;
      if (protected != now.screenProtection) {
        protected = now.screenProtection;
        system.setScreenProtection(now.screenProtection);
      }
      if (shortcut != now.autoTypeShortcut) {
        shortcut = now.autoTypeShortcut;
        system.setHotkey(now.autoTypeShortcut);
      }
    }

    settings.addListener(apply);
    apply();
  }

  Future<void> dispose() async {
    sync.dispose();
    autoType.dispose();
    autofill.dispose();
    autoLock.dispose();
    clipboard.dispose();
    vault.dispose();
    databases.dispose();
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
