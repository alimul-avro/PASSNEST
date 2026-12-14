/// Lightweight, offline input validation. No network lookups.
class Validators {
  const Validators._();

  static const int minPassphraseLength = 12;
  static const int recommendedPassphraseLength = 16;

  static bool isBlank(String? value) => value == null || value.trim().isEmpty;

  static String? requiredText(String? value, {String label = 'This field'}) {
    if (isBlank(value)) {
      return '$label is required.';
    }
    return null;
  }

  static String? title(String? value) {
    if (isBlank(value)) {
      return 'Give this item a name.';
    }
    if (value!.trim().length > 120) {
      return 'Keep the name under 120 characters.';
    }
    return null;
  }

  static final RegExp _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$');

  static String? email(String? value) {
    if (isBlank(value)) {
      return null;
    }
    if (!_emailPattern.hasMatch(value!.trim())) {
      return 'Enter a valid email address.';
    }
    return null;
  }

  static String? url(String? value) {
    if (isBlank(value)) {
      return null;
    }
    final candidate = value!.trim();
    final uri = Uri.tryParse(candidate);
    if (uri == null ||
        !uri.hasScheme ||
        !(uri.isScheme('http') || uri.isScheme('https'))) {
      return 'Use a full address starting with https://';
    }
    if (uri.host.isEmpty) {
      return 'Use a full address starting with https://';
    }
    return null;
  }

  static String? phone(String? value) {
    if (isBlank(value)) {
      return null;
    }
    final digits = value!.replaceAll(RegExp(r'[^0-9+]'), '');
    if (digits.length < 5) {
      return 'Enter a valid phone number.';
    }
    return null;
  }

  /// Basic ISO date validation for `YYYY-MM-DD` fields.
  static String? isoDate(String? value) {
    if (isBlank(value)) {
      return null;
    }
    final parsed = DateTime.tryParse(value!.trim());
    if (parsed == null) {
      return 'Use the format YYYY-MM-DD.';
    }
    return null;
  }

  /// Validates the master passphrase *before* it is used for key derivation.
  /// Only structural requirements are enforced here; entropy is assessed by
  /// PasswordStrength and surfaced as guidance.
  static String? masterPassphrase(String? value,
      {int minLength = minPassphraseLength}) {
    if (value == null || value.isEmpty) {
      return 'Choose a master passphrase.';
    }
    if (value.length < minLength) {
      return 'Use at least $minLength characters.';
    }
    if (value.trim().length != value.length) {
      return 'A leading or trailing space is easy to mistype. Remove it.';
    }
    if (value.length > 512) {
      return 'Keep the passphrase under 512 characters.';
    }
    return null;
  }
}
