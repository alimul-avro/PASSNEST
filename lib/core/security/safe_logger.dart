import 'package:flutter/foundation.dart';

/// Deliberately minimal logging.
///
/// PASSNEST never writes passphrases, derived keys, secret field values,
/// ciphertext, or backup passphrases anywhere — including debug output.
/// Callers may only pass an event name plus a short list of non-secret
/// technical identifiers (record types, error codes, counts).
class SafeLogger {
  const SafeLogger._();

  static const Set<String> _allowedKeys = <String>{
    'code',
    'count',
    'type',
    'version',
    'platform',
    'step',
    'durationMs',
  };

  static void debugEvent(String event, {Map<String, Object?>? fields}) {
    if (!kDebugMode) {
      return;
    }
    if (fields == null || fields.isEmpty) {
      debugPrint('[passnest] $event');
      return;
    }
    final safe = <String>[];
    fields.forEach((key, value) {
      if (!_allowedKeys.contains(key)) {
        return;
      }
      if (value is String && value.length > 64) {
        return;
      }
      safe.add('$key=$value');
    });
    debugPrint(
        '[passnest] $event${safe.isEmpty ? '' : ' (${safe.join(', ')})'}');
  }

  static void securityEvent(String event, {String? code}) {
    debugEvent(event,
        fields: code == null ? null : <String, Object?>{'code': code});
  }
}
