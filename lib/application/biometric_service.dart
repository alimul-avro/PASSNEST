import 'dart:io';
import 'dart:typed_data';

import 'package:local_auth/local_auth.dart';

import '../core/errors/app_exception.dart';
import '../core/security/safe_logger.dart';
import '../data/secure_key_store.dart';

enum BiometricStatus {
  available,
  notEnrolled,
  noHardware,
  unsupported,
  error,
}

/// Narrow seam over the platform prompt.
///
/// The production implementation is [LocalAuthBiometricPrompt]; tests provide
/// an in-memory implementation so they never depend on plugin-only types. This
/// does not weaken the security path: the key store and the AEAD decryption stay
/// real in every test.
abstract class BiometricPrompt {
  Future<bool> isDeviceSupported();

  Future<bool> get canCheckBiometrics;

  Future<List<BiometricType>> getAvailableBiometrics();

  Future<bool> authenticate({
    required String reason,
    required bool biometricOnly,
  });
}

/// `local_auth` backed prompt: Android BiometricPrompt and Windows Hello.
class LocalAuthBiometricPrompt implements BiometricPrompt {
  LocalAuthBiometricPrompt({LocalAuthentication? authentication})
      : _authentication = authentication ?? LocalAuthentication();

  final LocalAuthentication _authentication;

  @override
  Future<bool> isDeviceSupported() => _authentication.isDeviceSupported();

  @override
  Future<bool> get canCheckBiometrics => _authentication.canCheckBiometrics;

  @override
  Future<List<BiometricType>> getAvailableBiometrics() =>
      _authentication.getAvailableBiometrics();

  @override
  Future<bool> authenticate({
    required String reason,
    required bool biometricOnly,
  }) {
    return _authentication.authenticate(
      localizedReason: reason,
      options: AuthenticationOptions(
        biometricOnly: biometricOnly,
        stickyAuth: true,
      ),
    );
  }
}

/// Native biometric integration.
///
/// Android: BiometricPrompt via the AndroidX biometric library, restricted to
/// strong biometrics (fingerprint / secure face unlock). Devices that only have
/// weak face unlock fall back to the master passphrase.
///
/// Windows: Windows Hello through UserConsentVerifier. The Windows plugin does
/// not accept the `biometricOnly` flag; Windows Hello may therefore accept a
/// PIN for a device that has no biometric sensor. PASSNEST describes this
/// accurately instead of claiming a fingerprint-only prompt.
///
/// The biometric result is only a gate. It releases the OS-protected device key
/// from [SecureKeyStore]; the vault data is still decrypted with real AEAD and
/// a real data key. No biometric data is ever read, stored or transmitted.
class BiometricService {
  BiometricService({
    required SecureKeyStore keyStore,
    BiometricPrompt? prompt,
  })  : _keyStore = keyStore,
        _prompt = prompt ?? LocalAuthBiometricPrompt();

  final SecureKeyStore _keyStore;
  final BiometricPrompt _prompt;

  Future<BiometricStatus> status() async {
    try {
      final supported = await _prompt.isDeviceSupported();
      if (!supported) {
        return BiometricStatus.unsupported;
      }
      final canCheck = await _prompt.canCheckBiometrics;
      if (!canCheck) {
        return BiometricStatus.noHardware;
      }
      final available = await _prompt.getAvailableBiometrics();
      if (available.isEmpty) {
        return BiometricStatus.notEnrolled;
      }
      return BiometricStatus.available;
    } catch (error) {
      SafeLogger.securityEvent('biometric_status_failed',
          code: error.runtimeType.toString());
      return BiometricStatus.error;
    }
  }

  Future<bool> hasEnrollment() => _keyStore.hasDeviceKey();

  /// Shows the native prompt. Returns false for cancellation or failure; the
  /// caller must always keep the master passphrase path available.
  Future<bool> authenticate({required String reason}) async {
    try {
      return await _prompt.authenticate(
        reason: reason,
        // Android: strong biometrics only. Windows: the plugin ignores this
        // flag, so it is set to false there to avoid an unsupported-option
        // error on some Windows versions.
        biometricOnly: !Platform.isWindows,
      );
    } catch (error) {
      SafeLogger.securityEvent('biometric_prompt_failed',
          code: error.runtimeType.toString());
      return false;
    }
  }

  /// Stores the vault data key in OS-protected storage after a successful
  /// biometric prompt. Called only while the vault is unlocked.
  Future<void> enroll(Uint8List dataKey) async {
    final status = await this.status();
    if (status != BiometricStatus.available) {
      throw BiometricUnavailableException(_messageFor(status));
    }
    final confirmed = await authenticate(
      reason: 'Confirm your identity to enable biometric unlock',
    );
    if (!confirmed) {
      throw const BiometricFailedException(
          'Biometric unlock was not enabled because authentication did not succeed.');
    }
    await _keyStore.writeDeviceKey(dataKey);
  }

  Future<Uint8List?> readEnrolledKey() async {
    final available = await status();
    if (available != BiometricStatus.available) {
      return null;
    }
    return _keyStore.readDeviceKey();
  }

  Future<void> removeEnrollment() => _keyStore.deleteDeviceKey();

  /// Authenticates and returns the device key, or null when the user cancelled,
  /// the hardware failed, or no enrollment exists.
  Future<Uint8List?> authenticateAndReadKey() async {
    final key = await _keyStore.readDeviceKey();
    if (key == null) {
      return null;
    }
    final confirmed = await authenticate(reason: 'Unlock your PASSNEST vault');
    if (!confirmed) {
      return null;
    }
    return key;
  }

  String _messageFor(BiometricStatus status) {
    switch (status) {
      case BiometricStatus.available:
        return '';
      case BiometricStatus.notEnrolled:
        return 'Set up a fingerprint, face unlock or Windows Hello in your device settings first.';
      case BiometricStatus.noHardware:
        return 'This device does not report biometric hardware.';
      case BiometricStatus.unsupported:
        return 'Biometric unlock is not supported on this device.';
      case BiometricStatus.error:
        return 'Biometric unlock could not be checked on this device.';
    }
  }
}
