import 'dart:convert';

/// Deterministic JSON encoding used for authenticated associated data (AAD).
///
/// Map keys are sorted recursively and no insignificant whitespace is emitted,
/// so the same logical header always produces byte-identical AAD on Windows and
/// Android. If this function changes, previously encrypted files would stop
/// authenticating, so it is versioned through the file format version.
String canonicalJson(Object? value) {
  final buffer = StringBuffer();
  _write(value, buffer);
  return buffer.toString();
}

void _write(Object? value, StringBuffer buffer) {
  if (value == null) {
    buffer.write('null');
    return;
  }
  if (value is String) {
    buffer.write(jsonEncode(value));
    return;
  }
  if (value is bool) {
    buffer.write(value ? 'true' : 'false');
    return;
  }
  if (value is int) {
    buffer.write(value.toString());
    return;
  }
  if (value is double) {
    if (!value.isFinite) {
      throw ArgumentError('Non-finite numbers are not canonical JSON.');
    }
    buffer.write(value.toString());
    return;
  }
  if (value is List) {
    buffer.write('[');
    for (var i = 0; i < value.length; i++) {
      if (i > 0) {
        buffer.write(',');
      }
      _write(value[i], buffer);
    }
    buffer.write(']');
    return;
  }
  if (value is Map) {
    final keys = <String>[];
    for (final key in value.keys) {
      if (key is! String) {
        throw ArgumentError('Canonical JSON requires string map keys.');
      }
      keys.add(key);
    }
    keys.sort();
    buffer.write('{');
    for (var i = 0; i < keys.length; i++) {
      if (i > 0) {
        buffer.write(',');
      }
      buffer.write(jsonEncode(keys[i]));
      buffer.write(':');
      _write(value[keys[i]], buffer);
    }
    buffer.write('}');
    return;
  }
  throw ArgumentError(
      'Unsupported value for canonical JSON: ${value.runtimeType}');
}
