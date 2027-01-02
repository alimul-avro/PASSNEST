import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/errors/app_exception.dart';
import '../core/security/safe_logger.dart';

/// Device-bound key storage for biometric unlock.
///
/// On Android this is backed by EncryptedSharedPreferences with an
/// Android-Keystore-managed AES key. On Windows it is backed by DPAPI-protected
/// storage for the current OS user. Both protect the stored value at rest and
/// leave it unreadable to other users and other devices.
///
/// What this is: a convenience key so biometric unlock does not require typing
/// the master passphrase. What this is not: extra cryptographic protection
/// against an attacker who already controls the operating-system account. That
/// limitation is stated in the About and Security screens.
class SecureKeyStore {
  SecureKeyStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  static const String _deviceKeyPrefix = 'passnest.deviceVaultKey.v1';

  /// Names the database that is open, so that each one has its own key. Empty
  /// for the vault that existed before PASSNEST could open several.
  String scope = '';

  String get _deviceKeyName => '$_deviceKeyPrefix$scope';

  /// Other small secrets of this device, such as the keys of paired devices.
  Future<String?> readSecret(String name) => _storage.read(key: name);

  Future<void> writeSecret(String name, String? value) => value == null
      ? _storage.delete(key: name)
      : _storage.write(key: name, value: value);

  final FlutterSecureStorage _storage;

  Future<bool> hasDeviceKey() async {
    try {
      final value = await _storage.read(key: _deviceKeyName);
      return value != null && value.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> writeDeviceKey(Uint8List keyBytes) async {
    try {
      await _storage.write(
        key: _deviceKeyName,
        value: base64Encode(keyBytes),
      );
    } catch (error) {
      throw const StorageException(
          'The device key could not be stored securely on this device.');
    }
  }

  Future<Uint8List?> readDeviceKey() async {
    try {
      final value = await _storage.read(key: _deviceKeyName);
      if (value == null || value.isEmpty) {
        return null;
      }
      return base64Decode(value);
    } catch (_) {
      // A changed biometric enrollment or a reset keystore can make the stored
      // value unreadable. That is a recoverable condition: fall back to the
      // master passphrase and re-enroll.
      SafeLogger.securityEvent('device_key_unreadable');
      return null;
    }
  }

  Future<void> deleteDeviceKey() async {
    try {
      await _storage.delete(key: _deviceKeyName);
    } catch (_) {
      // Nothing else to do; the caller always falls back to the passphrase.
    }
  }
}
