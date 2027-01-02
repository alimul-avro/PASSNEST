import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../core/errors/app_exception.dart';
import '../core/security/secure_random.dart';
import '../crypto/key_comparison.dart';
import 'fast_argon2.dart';
import 'kdbx_ciphers.dart';

enum KdbxCipher {
  aes256('31c1f2e6bf714350be5805216afc5aff', 16, 'AES-256'),
  chaCha20('d6038a2b8b6f4cb5a524339a31dbb59a', 12, 'ChaCha20'),
  twofish('ad68f29f576f4bb9a36ad47af965346c', 16, 'Twofish-256');

  const KdbxCipher(this.uuid, this.ivLength, this.label);

  final String uuid;
  final int ivLength;
  final String label;

  Uint8List run(Uint8List key, Uint8List iv, Uint8List data,
      {required bool encrypt}) {
    if (iv.length != ivLength) {
      throw const CorruptedVaultException();
    }
    if (this != chaCha20 && !encrypt && data.length % 16 != 0) {
      throw const CorruptedVaultException();
    }
    switch (this) {
      case KdbxCipher.aes256:
        return KdbxCiphers.aesCbc(key, iv, data, encrypt: encrypt);
      case KdbxCipher.twofish:
        return KdbxCiphers.twofishCbc(key, iv, data, encrypt: encrypt);
      case KdbxCipher.chaCha20:
        return KdbxCiphers.chaCha20(key, iv, data);
    }
  }
}

/// How the credentials are turned into the key of a database.
class KdbxKdf {
  const KdbxKdf._({
    required this.uuid,
    required this.salt,
    this.rounds = 0,
    this.memoryKib = 0,
    this.iterations = 0,
    this.lanes = 1,
    this.version = 0x13,
    this.secret,
    this.associatedData,
  });

  static const String aesUuid3 = 'c9d9f39a628a4460bf740d08c18a4fea';
  static const String aesUuid4 = '7c02bb8279a74ac0927d114a00648238';
  static const String argon2dUuid = 'ef636ddf8c29444b91f7a9a403e30a0c';
  static const String argon2idUuid = '9e298b1956db4773b23dfc3ec6f0a1e6';

  /// Limits for values read from a file, so that a crafted one can't use up
  /// all memory or never finish.
  static const int maxMemoryKib = 1024 * 1024;
  static const int maxBlocks = 64 * 1024 * 1024;
  static const int maxRounds = 2000000000;

  /// Three times the memory and more passes than the OWASP baseline.
  factory KdbxKdf.argon2id({
    int memoryKib = 65536,
    int iterations = 8,
    int lanes = 2,
  }) =>
      KdbxKdf._(
        uuid: argon2idUuid,
        salt: SecureRandomSource.bytes(32),
        memoryKib: memoryKib,
        iterations: iterations,
        lanes: lanes,
      );

  final String uuid;
  final Uint8List salt;
  final int rounds;
  final int memoryKib;
  final int iterations;
  final int lanes;
  final int version;
  final Uint8List? secret;
  final Uint8List? associatedData;

  bool get isAes => uuid == aesUuid3 || uuid == aesUuid4;

  String get label => isAes
      ? 'AES-KDF Â· $rounds rounds'
      : '${uuid == argon2dUuid ? 'Argon2d' : 'Argon2id'} Â· '
          '${memoryKib ~/ 1024} MiB Â· $iterations passes Â· p$lanes';

  /// Below the OWASP baseline, so the security page can recommend an upgrade.
  bool get isWeak => isAes
      ? rounds < 600000
      : memoryKib < 19456 || memoryKib * iterations < 19456 * 2;

  KdbxKdf withNewSalt() => KdbxKdf._(
        uuid: uuid,
        salt: SecureRandomSource.bytes(32),
        rounds: rounds,
        memoryKib: memoryKib,
        iterations: iterations,
        lanes: lanes,
        version: version,
        secret: secret,
        associatedData: associatedData,
      );

  Uint8List transform(Uint8List compositeKey) {
    if (isAes) {
      return aesKdf(compositeKey, salt, rounds);
    }
    return FastArgon2.derive(
      type: uuid == argon2dUuid ? FastArgon2.typeD : FastArgon2.typeId,
      password: compositeKey,
      salt: salt,
      memoryKib: memoryKib,
      iterations: iterations,
      lanes: lanes,
      version: version,
      secret: secret,
      associatedData: associatedData,
    );
  }

  static KdbxKdf _fromDictionary(Map<String, Object> d) {
    T need<T>(String key) {
      final v = d[key];
      if (v is! T) {
        throw const CorruptedVaultException(
            'The key derivation settings of this database are damaged.');
      }
      return v;
    }

    final uuid = bytesToHex(need<Uint8List>(r'$UUID'));
    final salt = need<Uint8List>('S');
    if (uuid == aesUuid3 || uuid == aesUuid4) {
      final rounds = need<int>('R');
      if (salt.length != 32 || rounds < 1 || rounds > maxRounds) {
        throw const CorruptedVaultException();
      }
      return KdbxKdf._(uuid: uuid, salt: salt, rounds: rounds);
    }
    if (uuid != argon2dUuid && uuid != argon2idUuid) {
      throw const UnsupportedFormatException(
          'This database uses a key derivation that PASSNEST does not know.');
    }
    final memory = need<int>('M') ~/ 1024;
    final iterations = need<int>('I');
    final lanes = need<int>('P');
    final version = need<int>('V');
    if (lanes < 1 ||
        lanes > 64 ||
        memory < 8 * lanes ||
        iterations < 1 ||
        salt.length < 8 ||
        (version != 0x10 && version != 0x13)) {
      throw const CorruptedVaultException(
          'The key derivation settings of this database are not valid.');
    }
    if (memory > maxMemoryKib || memory * iterations > maxBlocks) {
      throw const UnsupportedFormatException(
          'This database asks for more memory or time than PASSNEST allows '
          'when opening a file.');
    }
    return KdbxKdf._(
      uuid: uuid,
      salt: salt,
      memoryKib: memory,
      iterations: iterations,
      lanes: lanes,
      version: version,
      secret: d['K'] as Uint8List?,
      associatedData: d['A'] as Uint8List?,
    );
  }

  Uint8List _toDictionary() {
    final w = _VariantWriter()..bytes(r'$UUID', hexToBytes(uuid));
    if (isAes) {
      w
        ..uint64('R', rounds)
        ..bytes('S', salt);
    } else {
      w
        ..uint64('I', iterations)
        ..uint64('M', memoryKib * 1024)
        ..uint32('P', lanes)
        ..bytes('S', salt)
        ..uint32('V', version);
      if (secret != null) {
        w.bytes('K', secret!);
      }
      if (associatedData != null) {
        w.bytes('A', associatedData!);
      }
    }
    return w.finish();
  }
}

/// The settings of a database file, without any secret.
class KdbxSettings {
  const KdbxSettings({
    required this.kdf,
    this.cipher = KdbxCipher.aes256,
    this.compressed = true,
    this.major = 4,
    this.minor = 0,
    this.publicCustomData,
  });

  final KdbxKdf kdf;
  final KdbxCipher cipher;
  final bool compressed;

  /// The format this was read from. Files are always written as KDBX 4.
  final int major;
  final int minor;
  final Uint8List? publicCustomData;

  KdbxSettings copyWith({KdbxKdf? kdf, KdbxCipher? cipher, int? major}) =>
      KdbxSettings(
        kdf: kdf ?? this.kdf,
        cipher: cipher ?? this.cipher,
        compressed: compressed,
        major: major ?? this.major,
        minor: minor,
        publicCustomData: publicCustomData,
      );
}

/// What is inside a database file after decryption. Values marked as protected
/// are still covered by the inner stream.
class KdbxPayload {
  const KdbxPayload({
    required this.xml,
    required this.innerStreamId,
    required this.innerStreamKey,
    this.binaries = const <Uint8List>[],
  });

  final Uint8List xml;
  final int innerStreamId;
  final Uint8List innerStreamKey;
  final List<Uint8List> binaries;
}

/// Reads KDBX 3 and 4 files, and writes KDBX 4 files.
class KdbxFile {
  KdbxFile._(this.settings, this._header, this._bytes, this._bodyStart,
      this._masterSeed, this._iv,
      [this._streamKey, this._streamStart, this._streamId = 2]);

  static const int _signature1 = 0x9aa2d903;
  static const int _signature2 = 0xb54bfb67;
  static const int _maxInflated = 512 * 1024 * 1024;

  final KdbxSettings settings;
  final Uint8List _header;
  final Uint8List _bytes;
  final int _bodyStart;
  final Uint8List _masterSeed;
  final Uint8List _iv;
  final Uint8List? _streamKey;
  final Uint8List? _streamStart;
  final int _streamId;

  static bool looksLikeKdbx(Uint8List bytes) {
    if (bytes.length < 12) {
      return false;
    }
    final d = ByteData.sublistView(bytes);
    return d.getUint32(0, Endian.little) == _signature1 &&
        d.getUint32(4, Endian.little) == _signature2;
  }

  /// Reads the part that is not encrypted.
  static KdbxFile parse(Uint8List bytes) {
    try {
      return _parse(bytes);
    } on RangeError {
      throw const CorruptedVaultException('This database file is incomplete.');
    }
  }

  static KdbxFile _parse(Uint8List bytes) {
    if (!looksLikeKdbx(bytes)) {
      throw const UnsupportedFormatException(
          'This is not a KDBX database. Older KeePass 1 files (.kdb) must be '
          'converted with KeePassXC first.');
    }
    final d = ByteData.sublistView(bytes);
    final major = d.getUint16(10, Endian.little);
    if (major != 3 && major != 4) {
      throw UnsupportedVersionException(
          'This database uses KDBX $major, which PASSNEST cannot open yet.');
    }
    var at = 12;
    final fields = <int, Uint8List>{};
    while (true) {
      final id = d.getUint8(at++);
      final int size;
      if (major == 4) {
        size = d.getUint32(at, Endian.little);
        at += 4;
      } else {
        size = d.getUint16(at, Endian.little);
        at += 2;
      }
      final value =
          Uint8List.fromList(Uint8List.sublistView(bytes, at, at + size));
      at += size;
      if (id == 0) {
        break;
      }
      fields[id] = value;
    }
    Uint8List need(int id) =>
        fields[id] ??
        (throw const CorruptedVaultException(
            'The header of this database is incomplete.'));
    int uint32(int id) =>
        ByteData.sublistView(need(id)).getUint32(0, Endian.little);

    final cipherId = bytesToHex(need(2));
    final cipher = KdbxCipher.values.firstWhere((c) => c.uuid == cipherId,
        orElse: () => throw const UnsupportedFormatException(
            'This database uses a cipher that PASSNEST does not know.'));
    final KdbxKdf kdf;
    if (major == 4) {
      kdf = KdbxKdf._fromDictionary(_readDictionary(need(11)));
    } else {
      kdf = KdbxKdf._fromDictionary(<String, Object>{
        r'$UUID': hexToBytes(KdbxKdf.aesUuid3),
        'S': need(5),
        'R': ByteData.sublistView(need(6)).getUint64(0, Endian.little),
      });
    }
    return KdbxFile._(
      KdbxSettings(
        kdf: kdf,
        cipher: cipher,
        compressed: uint32(3) == 1,
        major: major,
        minor: major == 4 ? d.getUint16(8, Endian.little) : 0,
        publicCustomData: fields[12],
      ),
      Uint8List.sublistView(bytes, 0, at),
      bytes,
      at,
      need(4),
      need(7),
      major == 3 ? need(8) : null,
      major == 3 ? need(9) : null,
      major == 3 ? uint32(10) : 0,
    );
  }

  /// SHA-256 of the header, which KDBX 3 files repeat inside the XML.
  Uint8List get headerHash => Uint8List.fromList(sha256.convert(_header).bytes);

  /// Decrypts with the key that [KdbxKdf.transform] returned.
  KdbxPayload decrypt(Uint8List transformedKey) {
    try {
      return settings.major == 4
          ? _decrypt4(transformedKey)
          : _decrypt3(transformedKey);
    } on RangeError {
      throw const CorruptedVaultException('This database file is incomplete.');
    }
  }

  KdbxPayload _decrypt4(Uint8List transformedKey) {
    final d = ByteData.sublistView(_bytes);
    var at = _bodyStart;
    final hash = Uint8List.sublistView(_bytes, at, at + 32);
    final mac = Uint8List.sublistView(_bytes, at + 32, at + 64);
    at += 64;
    if (!constantTimeEquals(hash, headerHash)) {
      throw const CorruptedVaultException(
          'The header of this database is damaged.');
    }
    final macKey = _macKey(_masterSeed, transformedKey);
    if (!constantTimeEquals(
        mac, Hmac(sha256, _blockKey(-1, macKey)).convert(_header).bytes)) {
      throw const InvalidPassphraseException(
          'Wrong password or key file, or the file was changed.');
    }
    final body = BytesBuilder(copy: false);
    for (var index = 0;; index++) {
      final blockMac = Uint8List.sublistView(_bytes, at, at + 32);
      final size = d.getUint32(at + 32, Endian.little);
      final data = Uint8List.sublistView(_bytes, at + 36, at + 36 + size);
      at += 36 + size;
      if (!constantTimeEquals(blockMac, _blockMac(index, macKey, data))) {
        throw const CorruptedVaultException(
            'Part of this database is damaged or was changed.');
      }
      if (size == 0) {
        break;
      }
      body.add(data);
    }
    Uint8List plain;
    try {
      plain = settings.cipher.run(
          sha256All(<List<int>>[_masterSeed, transformedKey]),
          _iv,
          body.takeBytes(),
          encrypt: false);
    } on FormatException {
      throw const CorruptedVaultException();
    }
    if (settings.compressed) {
      plain = inflate(plain);
    }

    final inner = ByteData.sublistView(plain);
    var streamId = 0;
    var streamKey = Uint8List(0);
    final binaries = <Uint8List>[];
    at = 0;
    while (true) {
      final id = inner.getUint8(at);
      final size = inner.getUint32(at + 1, Endian.little);
      final value = Uint8List.sublistView(plain, at + 5, at + 5 + size);
      at += 5 + size;
      if (id == 0) {
        break;
      } else if (id == 1) {
        streamId = ByteData.sublistView(value).getUint32(0, Endian.little);
      } else if (id == 2) {
        streamKey = value;
      } else if (id == 3) {
        binaries.add(Uint8List.fromList(Uint8List.sublistView(value, 1)));
      }
    }
    return KdbxPayload(
      xml: Uint8List.sublistView(plain, at),
      innerStreamId: streamId,
      innerStreamKey: streamKey,
      binaries: binaries,
    );
  }

  KdbxPayload _decrypt3(Uint8List transformedKey) {
    const wrong = InvalidPassphraseException(
        'Wrong password or key file, or the file is damaged.');
    final Uint8List plain;
    try {
      plain = settings.cipher.run(
          sha256All(<List<int>>[_masterSeed, transformedKey]),
          _iv,
          Uint8List.sublistView(_bytes, _bodyStart),
          encrypt: false);
    } on FormatException {
      throw wrong;
    }
    final start = _streamStart!;
    if (plain.length < start.length ||
        !constantTimeEquals(
            start, Uint8List.sublistView(plain, 0, start.length))) {
      throw wrong;
    }
    final d = ByteData.sublistView(plain);
    var at = start.length;
    final body = BytesBuilder(copy: false);
    while (true) {
      final hash = Uint8List.sublistView(plain, at + 4, at + 36);
      final size = d.getUint32(at + 36, Endian.little);
      final data = Uint8List.sublistView(plain, at + 40, at + 40 + size);
      at += 40 + size;
      if (size == 0) {
        break;
      }
      if (!constantTimeEquals(hash, sha256.convert(data).bytes)) {
        throw const CorruptedVaultException(
            'Part of this database is damaged.');
      }
      body.add(data);
    }
    final bytes = body.takeBytes();
    return KdbxPayload(
      xml: settings.compressed ? inflate(bytes) : bytes,
      innerStreamId: _streamId,
      innerStreamKey: _streamKey!,
    );
  }

  /// Encrypts [payload] as KDBX 4, with a new master seed and nonce every time.
  static Uint8List write(
      KdbxSettings settings, Uint8List transformedKey, KdbxPayload payload) {
    final seed = SecureRandomSource.bytes(32);
    final iv = SecureRandomSource.bytes(settings.cipher.ivLength);
    final header = BytesBuilder()
      ..add(_uint32(_signature1))
      ..add(_uint32(_signature2))
      ..add(_uint32(4 << 16 | settings.minor));
    void field(int id, List<int> value) => header
      ..addByte(id)
      ..add(_uint32(value.length))
      ..add(value);
    field(2, hexToBytes(settings.cipher.uuid));
    field(3, _uint32(settings.compressed ? 1 : 0));
    field(4, seed);
    field(7, iv);
    field(11, settings.kdf._toDictionary());
    if (settings.publicCustomData != null) {
      field(12, settings.publicCustomData!);
    }
    field(0, const <int>[13, 10, 13, 10]);
    final head = header.takeBytes();

    final inner = BytesBuilder(copy: false);
    void innerField(int id, List<int> value) => inner
      ..addByte(id)
      ..add(_uint32(value.length))
      ..add(value);
    innerField(1, _uint32(payload.innerStreamId));
    innerField(2, payload.innerStreamKey);
    for (final binary in payload.binaries) {
      innerField(
          3,
          Uint8List(binary.length + 1)
            ..[0] = 1
            ..setAll(1, binary));
    }
    innerField(0, const <int>[]);
    inner.add(payload.xml);
    var plain = inner.takeBytes();
    if (settings.compressed) {
      plain = Uint8List.fromList(gzip.encode(plain));
    }
    final sealed = settings.cipher.run(
        sha256All(<List<int>>[seed, transformedKey]), iv, plain,
        encrypt: true);

    final macKey = _macKey(seed, transformedKey);
    final out = BytesBuilder(copy: false)
      ..add(head)
      ..add(sha256.convert(head).bytes)
      ..add(Hmac(sha256, _blockKey(-1, macKey)).convert(head).bytes);
    const blockSize = 1024 * 1024;
    var index = 0;
    for (var at = 0; at < sealed.length; at += blockSize) {
      final end =
          at + blockSize < sealed.length ? at + blockSize : sealed.length;
      final data = Uint8List.sublistView(sealed, at, end);
      out
        ..add(_blockMac(index++, macKey, data))
        ..add(_uint32(data.length))
        ..add(data);
    }
    out
      ..add(_blockMac(index, macKey, Uint8List(0)))
      ..add(_uint32(0));
    return out.takeBytes();
  }

  static Uint8List _macKey(Uint8List seed, Uint8List transformedKey) =>
      sha512All(<List<int>>[
        seed,
        transformedKey,
        const <int>[1],
      ]);

  static Uint8List _uint64(int v) =>
      (ByteData(8)..setUint64(0, v, Endian.little)).buffer.asUint8List();

  static Uint8List _uint32(int v) =>
      (ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List();

  static Uint8List _blockKey(int index, Uint8List macKey) =>
      sha512All(<List<int>>[_uint64(index), macKey]);

  static List<int> _blockMac(int index, Uint8List macKey, Uint8List data) =>
      Hmac(sha256, _blockKey(index, macKey)).convert(
          <int>[..._uint64(index), ..._uint32(data.length), ...data]).bytes;

  static Uint8List inflate(Uint8List data) {
    final out = BytesBuilder(copy: false);

    try {
      // Chunks, so that a small crafted file can't fill the memory.
      final collected = _LimitedSink(out, _maxInflated);
      final decoder = gzip.decoder.startChunkedConversion(collected);
      const step = 64 * 1024;
      for (var at = 0; at < data.length; at += step) {
        decoder.add(Uint8List.sublistView(
            data, at, at + step < data.length ? at + step : data.length));
      }
      decoder.close();
    } on FormatException {
      throw const CorruptedVaultException('This database is damaged.');
    }
    return out.takeBytes();
  }

  static Map<String, Object> _readDictionary(Uint8List bytes) {
    final d = ByteData.sublistView(bytes);
    if (d.getUint16(0, Endian.little) & 0xff00 != 0x0100) {
      throw const UnsupportedFormatException();
    }
    final out = <String, Object>{};
    var at = 2;
    while (true) {
      final type = d.getUint8(at++);
      if (type == 0) {
        return out;
      }
      final nameLength = d.getUint32(at, Endian.little);
      final name = utf8
          .decode(Uint8List.sublistView(bytes, at + 4, at + 4 + nameLength));
      at += 4 + nameLength;
      final length = d.getUint32(at, Endian.little);
      final value = Uint8List.fromList(
          Uint8List.sublistView(bytes, at + 4, at + 4 + length));
      at += 4 + length;
      final v = ByteData.sublistView(value);
      out[name] = switch (type) {
        0x04 => v.getUint32(0, Endian.little),
        0x05 => v.getUint64(0, Endian.little),
        0x08 => value[0] != 0,
        0x0c => v.getInt32(0, Endian.little),
        0x0d => v.getInt64(0, Endian.little),
        0x18 => utf8.decode(value),
        _ => value,
      };
    }
  }
}

class _LimitedSink extends ByteConversionSinkBase {
  _LimitedSink(this._out, this._limit);

  final BytesBuilder _out;
  final int _limit;

  @override
  void add(List<int> chunk) {
    _out.add(chunk);
    if (_out.length > _limit) {
      throw const CorruptedVaultException(
          'This database is too large to open safely.');
    }
  }

  @override
  void close() {}
}

class _VariantWriter {
  final BytesBuilder _out = BytesBuilder()..add(const <int>[0x00, 0x01]);

  void _entry(int type, String name, List<int> value) {
    final key = utf8.encode(name);
    _out
      ..addByte(type)
      ..add(KdbxFile._uint32(key.length))
      ..add(key)
      ..add(KdbxFile._uint32(value.length))
      ..add(value);
  }

  void uint32(String name, int v) => _entry(0x04, name, KdbxFile._uint32(v));
  void uint64(String name, int v) => _entry(0x05, name, KdbxFile._uint64(v));
  void bytes(String name, List<int> v) => _entry(0x42, name, v);

  Uint8List finish() => (_out..addByte(0)).takeBytes();
}
