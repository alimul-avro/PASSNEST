/// Error categories used for user-facing messaging.
///
/// Security rule: exceptions never carry the master passphrase, derived keys,
/// plaintext secrets or ciphertext. Messages are fixed, non-secret strings.
enum AppErrorCode {
  invalidPassphrase,
  invalidBackupPassphrase,
  corruptedVault,
  authenticationFailed,
  unsupportedFormat,
  unsupportedVersion,
  validation,
  biometricUnavailable,
  biometricFailed,
  biometricNotEnrolled,
  secureStorage,
  storage,
  backup,
  vaultLocked,
  noVault,
  internal,
}

class AppException implements Exception {
  const AppException(this.code, this.message, {this.cause});

  final AppErrorCode code;
  final String message;

  /// Underlying error, kept for diagnostics. It must never contain secrets.
  final Object? cause;

  String get userMessage => message;

  @override
  String toString() => 'AppException(${code.name})';
}

class InvalidPassphraseException extends AppException {
  const InvalidPassphraseException(
      [String message = 'That master passphrase is not correct.'])
      : super(AppErrorCode.invalidPassphrase, message);
}

class InvalidBackupPassphraseException extends AppException {
  const InvalidBackupPassphraseException(
      [String message = 'That backup passphrase is not correct.'])
      : super(AppErrorCode.invalidBackupPassphrase, message);
}

/// AEAD tag verification failed, or the ciphertext is not authentic.
class AuthenticationFailedException extends AppException {
  const AuthenticationFailedException(
      [String message =
          'The encrypted data could not be authenticated. It may be corrupted or tampered with.'])
      : super(AppErrorCode.authenticationFailed, message);
}

class CorruptedVaultException extends AppException {
  const CorruptedVaultException(
      [String message = 'The vault file is damaged and cannot be read.'])
      : super(AppErrorCode.corruptedVault, message);
}

class UnsupportedFormatException extends AppException {
  const UnsupportedFormatException(
      [String message = 'This file is not a PASSNEST file.'])
      : super(AppErrorCode.unsupportedFormat, message);
}

class UnsupportedVersionException extends AppException {
  const UnsupportedVersionException(
      [String message =
          'This file was created by a newer version of PASSNEST.'])
      : super(AppErrorCode.unsupportedVersion, message);
}

class ValidationException extends AppException {
  const ValidationException(String message)
      : super(AppErrorCode.validation, message);
}

class BiometricUnavailableException extends AppException {
  const BiometricUnavailableException(
      [String message = 'Biometric unlock is not available on this device.'])
      : super(AppErrorCode.biometricUnavailable, message);
}

class BiometricFailedException extends AppException {
  const BiometricFailedException(
      [String message = 'Biometric authentication was not completed.'])
      : super(AppErrorCode.biometricFailed, message);
}

class VaultLockedException extends AppException {
  const VaultLockedException([String message = 'The vault is locked.'])
      : super(AppErrorCode.vaultLocked, message);
}

class StorageException extends AppException {
  const StorageException(
      [String message = 'PASSNEST could not access the local vault storage.',
      Object? cause])
      : super(AppErrorCode.storage, message, cause: cause);
}

class BackupException extends AppException {
  const BackupException(String message, {super.cause})
      : super(AppErrorCode.backup, message);
}

class InternalException extends AppException {
  const InternalException(
      [String message = 'Something went wrong. The vault was not modified.'])
      : super(AppErrorCode.internal, message);
}

/// Maps any thrown object to a safe user message. Never echoes raw errors,
/// stack traces, or input values, because they may contain secrets.
String safeErrorMessage(Object error) {
  if (error is AppException) {
    return error.userMessage;
  }
  return 'Something went wrong. No changes were saved.';
}
