import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:xml/xml.dart';

import '../core/errors/app_exception.dart';
import '../core/security/secure_random.dart';
import 'kdbx_ciphers.dart';

/// Key files as KeePass and KeePassXC define them.
class KeyFile {
  const KeyFile._();

  /// The 32 bytes that [content] adds to the key of a database.
  ///
  /// Recognizes XML key files (versions 1 and 2), 32 raw bytes, and 64 hex
  /// digits. Any other file counts with its SHA-256.
  static Uint8List keyOf(Uint8List content) {
    if (content.isEmpty) {
      throw const ValidationException('That key file is empty.');
    }
    final fromXml = _fromXml(content);
    if (fromXml != null) {
      return fromXml;
    }
    if (content.length == 32) {
      return Uint8List.fromList(content);
    }
    if (content.length == 64) {
      final text = latin1.decode(content);
      if (RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(text)) {
        return hexToBytes(text);
      }
    }
    return Uint8List.fromList(sha256.convert(content).bytes);
  }

  static Uint8List? _fromXml(Uint8List content) {
    if (content.length > 64 * 1024) {
      return null;
    }
    final XmlDocument document;
    try {
      var text = utf8.decode(content);
      if (text.startsWith('\ufeff')) {
        text = text.substring(1);
      }
      if (!text.trimLeft().startsWith('<')) {
        return null;
      }
      document = XmlDocument.parse(text);
    } on FormatException {
      return null;
    }
    final root = document.rootElement;
    final data = root.getElement('Key')?.getElement('Data');
    if (root.name.local != 'KeyFile' || data == null) {
      return null;
    }
    final version =
        root.getElement('Meta')?.getElement('Version')?.innerText.trim() ??
            '1.00';
    final text = data.innerText.replaceAll(RegExp(r'\s'), '');
    try {
      if (version.startsWith('1')) {
        final key = base64.decode(text);
        return key.length == 32 ? key : null;
      }
      if (version.startsWith('2')) {
        final key = hexToBytes(text);
        final check = data.getAttribute('Hash')?.toLowerCase();
        if (check != null &&
            check != bytesToHex(sha256.convert(key).bytes.sublist(0, 4))) {
          throw const CorruptedVaultException('That key file is damaged.');
        }
        return key;
      }
    } on FormatException {
      throw const CorruptedVaultException('That key file is damaged.');
    }
    return null;
  }

  /// A new random key file, version 2, that KeePassXC and KeePass also accept.
  static Uint8List create() {
    final key = SecureRandomSource.bytes(32);
    final hex = bytesToHex(key).toUpperCase();
    final check =
        bytesToHex(sha256.convert(key).bytes.sublist(0, 4)).toUpperCase();
    final groups = <String>[
      for (var i = 0; i < 64; i += 8) hex.substring(i, i + 8),
    ];
    return utf8.encode('<?xml version="1.0" encoding="utf-8"?>\n'
        '<KeyFile>\n'
        '\t<Meta>\n\t\t<Version>2.0</Version>\n\t</Meta>\n'
        '\t<Key>\n\t\t<Data Hash="$check">\n'
        '\t\t\t${groups.sublist(0, 4).join(' ')}\n'
        '\t\t\t${groups.sublist(4).join(' ')}\n'
        '\t\t</Data>\n\t</Key>\n</KeyFile>\n');
  }

  /// Combines a password and a key file into the key of a database. Either of
  /// them may be missing, but not both.
  static Uint8List compositeKey({String? password, Uint8List? keyFileKey}) {
    if ((password == null || password.isEmpty) && keyFileKey == null) {
      throw const InvalidPassphraseException(
          'Enter the password, or choose a key file.');
    }
    return sha256All(<List<int>>[
      if (password != null && password.isNotEmpty)
        sha256.convert(utf8.encode(password)).bytes,
      if (keyFileKey != null) keyFileKey,
    ]);
  }
}
