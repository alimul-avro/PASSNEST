import 'dart:typed_data';

/// Wrapper around key material that supports best-effort zeroization.
///
/// Limitation (documented in SECURITY_IMPLEMENTATION_NOTES.md): Dart cannot
/// guarantee that intermediate copies made by the VM, the GC, or plugin
/// boundaries are wiped. Zeroization here reduces the window in which key
/// bytes stay readable inside our own buffers; it is not a memory-lock
/// guarantee. We never claim otherwise to the user.
class SecretBytes {
  SecretBytes(this._bytes);

  SecretBytes.from(List<int> bytes) : _bytes = Uint8List.fromList(bytes);

  final Uint8List _bytes;
  bool _destroyed = false;

  bool get isDestroyed => _destroyed;

  Uint8List get bytes {
    if (_destroyed) {
      throw StateError('Secret key material has already been cleared.');
    }
    return _bytes;
  }

  SecretBytes copy() => SecretBytes(Uint8List.fromList(_bytes));

  /// Overwrites the buffer with zeroes.
  void destroy() {
    if (_destroyed) {
      return;
    }
    _bytes.fillRange(0, _bytes.length, 0);
    _destroyed = true;
  }
}

/// Clears a mutable byte buffer if it is not null.
void wipeBytes(Uint8List? buffer) {
  if (buffer == null) {
    return;
  }
  buffer.fillRange(0, buffer.length, 0);
}
