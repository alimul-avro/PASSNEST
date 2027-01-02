import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashes;
import 'package:cryptography/cryptography.dart' show Ed25519, SimpleKeyPairData;
import 'package:pointycastle/export.dart';

import '../../core/errors/app_exception.dart';
import '../../core/security/secure_random.dart';
import '../models/vault_field.dart';
import '../models/vault_record.dart';

String toBase64Url(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

Uint8List fromBase64Url(String text) {
  try {
    return base64Url.decode(base64Url.normalize(text));
  } on FormatException {
    throw const ValidationException('The website sent something unreadable.');
  }
}

/// The answer to a website that creates a passkey.
typedef PasskeyAttestation = ({
  Uint8List attestationObject,
  Uint8List authenticatorData,
  Uint8List publicKey,
});

/// A passkey, stored under the same attribute names as in KeePassXC, so that
/// both apps can use it.
class Passkey {
  const Passkey({
    required this.credentialId,
    required this.relyingParty,
    required this.userName,
    required this.userHandle,
    required this.privateKeyPem,
    this.backupEligible = true,
    this.backedUp = true,
  });

  final Uint8List credentialId;
  final String relyingParty;
  final String userName;
  final Uint8List userHandle;
  final String privateKeyPem;
  final bool backupEligible;
  final bool backedUp;

  static const String prefix = 'KPEX_PASSKEY_';
  static const String _id = '${prefix}CREDENTIAL_ID';
  static const String _oldId = '${prefix}GENERATED_USER_ID';
  static const String _key = '${prefix}PRIVATE_KEY_PEM';
  static const String _party = '${prefix}RELYING_PARTY';
  static const String _user = '${prefix}USERNAME';
  static const String _handle = '${prefix}USER_HANDLE';
  static const String _eligible = '${prefix}FLAG_BE';
  static const String _backedUp = '${prefix}FLAG_BS';

  static const int es256 = -7;

  static bool isPasskeyField(VaultField field) =>
      field.isCustom && field.label.startsWith(prefix);

  /// Makes a passkey with a new key.
  factory Passkey.create({
    required String relyingParty,
    required String userName,
    required Uint8List userHandle,
  }) {
    final order = _curve.n;
    BigInt secret;
    do {
      secret = _toInt(SecureRandomSource.bytes(32));
    } while (secret == BigInt.zero || secret >= order);
    return Passkey(
      credentialId: SecureRandomSource.bytes(32),
      relyingParty: relyingParty,
      userName: userName,
      userHandle: userHandle,
      privateKeyPem: _toPem(_fromInt(secret)),
    );
  }

  static Passkey? of(VaultRecord record) {
    final values = <String, String>{
      for (final field in record.fields)
        if (isPasskeyField(field)) field.label: field.value,
    };
    final id = values[_id] ?? values[_oldId] ?? '';
    final key = values[_key] ?? '';
    final party = values[_party] ?? '';
    if (id.isEmpty || key.isEmpty || party.isEmpty) {
      return null;
    }
    try {
      return Passkey(
        credentialId: fromBase64Url(id),
        relyingParty: party,
        userName: values[_user] ?? record.valueOf('username'),
        userHandle: fromBase64Url(values[_handle] ?? ''),
        privateKeyPem: key,
        backupEligible: values[_eligible] == '1',
        backedUp: values[_backedUp] == '1',
      );
    } on ValidationException {
      return null;
    }
  }

  List<VaultField> toFields() {
    VaultField field(String name, String value, {bool secret = false}) =>
        VaultField(
          key: 'custom:$name',
          label: name,
          value: value,
          kind: secret ? FieldKind.secret : FieldKind.text,
          sensitive: secret,
          isCustom: true,
        );
    return <VaultField>[
      field(_user, userName),
      field(_id, toBase64Url(credentialId), secret: true),
      field(_key, privateKeyPem, secret: true),
      field(_party, relyingParty),
      field(_handle, toBase64Url(userHandle), secret: true),
      field(_eligible, backupEligible ? '1' : '0'),
      field(_backedUp, backedUp ? '1' : '0'),
    ];
  }

  Uint8List _authenticatorData({required bool verified, Uint8List? attested}) {
    final flags = 0x01 |
        (verified ? 0x04 : 0) |
        (backupEligible ? 0x08 : 0) |
        (backedUp ? 0x10 : 0) |
        (attested == null ? 0 : 0x40);
    return Uint8List.fromList(<int>[
      ...hashes.sha256.convert(utf8.encode(relyingParty)).bytes,
      flags,
      // PASSNEST doesn't count, like other synced passkeys.
      0, 0, 0, 0,
      ...?attested,
    ]);
  }

  /// What a website gets when it creates this passkey.
  PasskeyAttestation attest({required bool verified}) {
    final point = _publicPoint(_readPem(privateKeyPem).key);
    final cose = <int>[
      0xa5, // five pairs
      0x01, 0x02, // key type: elliptic curve
      0x03, 0x26, // algorithm: ES256
      0x20, 0x01, // curve: P-256
      0x21, 0x58, 0x20, ...point.sublist(1, 33),
      0x22, 0x58, 0x20, ...point.sublist(33),
    ];
    final data = _authenticatorData(
      verified: verified,
      attested: Uint8List.fromList(<int>[
        ...Uint8List(16), // no model number
        credentialId.length >> 8,
        credentialId.length & 0xff,
        ...credentialId,
        ...cose,
      ]),
    );
    return (
      attestationObject: Uint8List.fromList(<int>[
        0xa3,
        ..._cborText('fmt'),
        ..._cborText('none'),
        ..._cborText('attStmt'),
        0xa0,
        ..._cborText('authData'),
        0x59,
        data.length >> 8,
        data.length & 0xff,
        ...data,
      ]),
      authenticatorData: data,
      publicKey: Uint8List.fromList(<int>[..._spkiStart, ...point]),
    );
  }

  /// Signs in: signs the question of the website.
  Future<({Uint8List authenticatorData, Uint8List signature})> sign(
      List<int> clientDataJson,
      {required bool verified,
      Uint8List? clientDataHash}) async {
    final data = _authenticatorData(verified: verified);
    final message = Uint8List.fromList(<int>[
      ...data,
      ...clientDataHash ?? hashes.sha256.convert(clientDataJson).bytes,
    ]);
    final key = _readPem(privateKeyPem);
    if (key.isEd25519) {
      final algorithm = Ed25519();
      final pair = await algorithm.newKeyPairFromSeed(key.key);
      final signature = await algorithm.sign(message, keyPair: pair);
      if (pair is SimpleKeyPairData) {
        pair.destroy();
      }
      return (
        authenticatorData: data,
        signature: Uint8List.fromList(signature.bytes),
      );
    }
    final signer = ECDSASigner(SHA256Digest(), HMac(SHA256Digest(), 64))
      ..init(true, PrivateKeyParameter(ECPrivateKey(_toInt(key.key), _curve)));
    final signature = signer.generateSignature(message) as ECSignature;
    final r = _derInteger(signature.r);
    final s = _derInteger(signature.s);
    return (
      authenticatorData: data,
      signature:
          Uint8List.fromList(<int>[0x30, r.length + s.length, ...r, ...s]),
    );
  }

  static final ECDomainParameters _curve = ECCurve_secp256r1();

  static const List<int> _algorithm = <int>[
    0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01, //
    0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07,
  ];
  static const List<int> _spkiStart = <int>[
    0x30, 0x59, ..._algorithm, 0x03, 0x42, 0x00, //
  ];

  static List<int> _cborText(String text) =>
      <int>[0x60 + text.length, ...ascii.encode(text)];

  static Uint8List _publicPoint(Uint8List secret) =>
      (_curve.G * _toInt(secret))!.getEncoded(false);

  static BigInt _toInt(List<int> bytes) => bytes.fold(
      BigInt.zero, (value, byte) => (value << 8) | BigInt.from(byte));

  static Uint8List _fromInt(BigInt value) {
    final out = Uint8List(32);
    var rest = value;
    for (var i = 31; i >= 0; i--) {
      out[i] = (rest & BigInt.from(0xff)).toInt();
      rest >>= 8;
    }
    return out;
  }

  static List<int> _derInteger(BigInt value) {
    final bytes = _fromInt(value).skipWhile((b) => b == 0).toList();
    if (bytes.isEmpty || bytes.first >= 0x80) {
      bytes.insert(0, 0);
    }
    return <int>[0x02, bytes.length, ...bytes];
  }

  static String _toPem(Uint8List secret) {
    final der = <int>[
      0x30, 0x81, 0x87, 0x02, 0x01, 0x00, ..._algorithm, //
      0x04, 0x6d, 0x30, 0x6b, 0x02, 0x01, 0x01, 0x04, 0x20, ...secret,
      0xa1, 0x44, 0x03, 0x42, 0x00, ..._publicPoint(secret),
    ];
    final text = base64.encode(der);
    final lines = <String>[
      for (var i = 0; i < text.length; i += 64)
        text.substring(i, i + 64 > text.length ? text.length : i + 64),
    ];
    return '-----BEGIN PRIVATE KEY-----\n${lines.join('\n')}\n'
        '-----END PRIVATE KEY-----\n';
  }

  /// Reads the two kinds of keys that PASSNEST can sign with.
  static ({Uint8List key, bool isEd25519}) _readPem(String pem) {
    const unusable = ValidationException(
        'This passkey has a kind of key that PASSNEST can\'t use yet.');
    try {
      final der = base64.decode(pem
          .replaceAll(RegExp('-----[A-Z ]+-----'), '')
          .replaceAll(RegExp(r'\s'), ''));
      final parts = _children(_children(der).single.body);
      final algorithm = _children(parts[1].body);
      final kind = algorithm.first.body;
      if (_same(kind, const <int>[0x2b, 0x65, 0x70])) {
        return (key: _children(parts[2].body).single.body, isEd25519: true);
      }
      if (!_same(parts[1].body, _algorithm.sublist(2))) {
        throw unusable;
      }
      final inner = _children(_children(parts[2].body).single.body);
      final secret = _toInt(inner[1].body);
      if (secret == BigInt.zero || secret >= _curve.n) {
        throw unusable;
      }
      return (key: _fromInt(secret), isEd25519: false);
    } on FormatException {
      throw unusable;
    } on RangeError {
      throw unusable;
    } on StateError {
      throw unusable;
    }
  }

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }

  static List<({int tag, Uint8List body})> _children(Uint8List der) {
    final out = <({int tag, Uint8List body})>[];
    var at = 0;
    while (at < der.length) {
      final tag = der[at++];
      var length = der[at++];
      if (length >= 0x80) {
        var count = length & 0x7f;
        if (count == 0 || count > 3) {
          throw const FormatException();
        }
        length = 0;
        while (count-- > 0) {
          length = length << 8 | der[at++];
        }
      }
      out.add((tag: tag, body: Uint8List.sublistView(der, at, at + length)));
      at += length;
    }
    return out;
  }
}
