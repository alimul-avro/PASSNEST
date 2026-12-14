import 'dart:typed_data';

/// Constant-time comparison for key material and authentication tags.
///
/// A plain `==` on byte lists can return early on the first mismatch, which
/// leaks timing information. This compares every byte regardless of where the
/// difference occurs.
bool constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) {
    return false;
  }
  var difference = 0;
  for (var i = 0; i < a.length; i++) {
    difference |= a[i] ^ b[i];
  }
  return difference == 0;
}

/// Convenience overload used when verifying an unwrapped data key.
bool constantTimeEqualsBytes(Uint8List a, Uint8List b) =>
    constantTimeEquals(a, b);
