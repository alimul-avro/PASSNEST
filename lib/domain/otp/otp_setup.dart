import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../models/vault_field.dart';
import '../models/vault_record.dart';

enum OtpType { totp, hotp, steam }

/// The setup of a one-time code (RFC 4226 and RFC 6238, and Steam Guard).
class OtpSetup {
  const OtpSetup({
    required this.secret,
    this.type = OtpType.totp,
    this.algorithm = 'SHA1',
    this.digits = 6,
    this.period = 30,
    this.counter = 0,
    this.issuer = '',
    this.account = '',
  });

  final Uint8List secret;
  final OtpType type;

  /// SHA1, SHA256 or SHA512.
  final String algorithm;
  final int digits;
  final int period;

  /// Only for [OtpType.hotp].
  final int counter;
  final String issuer;
  final String account;

  static const String fieldKey = 'otp';
  static const String _steamLetters = '23456789BCDFGHJKMNPQRTVWXY';
  static const String _base32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

  /// Reads an otpauth:// address, the form of older KeePass plugins
  /// (key=...&step=...&size=...), or a bare secret.
  static OtpSetup? parse(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    try {
      if (trimmed.toLowerCase().startsWith('otpauth://')) {
        return _fromUri(Uri.parse(trimmed));
      }
      if (trimmed.contains('key=')) {
        final q = Uri.splitQueryString(trimmed);
        return _checked(
          secret: q['key'] ?? '',
          digits: q['size'],
          period: q['step'],
          algorithm: q['otpHashMode'],
          type: '${q['type']}'.toLowerCase() == 'steam'
              ? OtpType.steam
              : OtpType.totp,
        );
      }
      return _checked(secret: trimmed);
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  static OtpSetup? _fromUri(Uri uri) {
    final q = uri.queryParameters;
    final label = uri.pathSegments.join('/');
    final colon = label.indexOf(':');
    return _checked(
      secret: q['secret'] ?? '',
      digits: q['digits'],
      period: q['period'],
      counter: q['counter'],
      algorithm: q['algorithm'],
      type: '${q['encoder']}'.toLowerCase() == 'steam' || uri.host == 'steam'
          ? OtpType.steam
          : uri.host == 'hotp'
              ? OtpType.hotp
              : OtpType.totp,
      issuer: q['issuer'] ?? (colon > 0 ? label.substring(0, colon) : ''),
      account: label.substring(colon + 1).trim(),
    );
  }

  static OtpSetup? _checked({
    required String secret,
    String? digits,
    String? period,
    String? counter,
    String? algorithm,
    OtpType type = OtpType.totp,
    String issuer = '',
    String account = '',
  }) {
    final key = decodeBase32(secret);
    final d = int.tryParse(digits ?? '') ?? 6;
    final p = int.tryParse(period ?? '') ?? 30;
    var a =
        (algorithm ?? 'SHA1').toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    a = a.replaceFirst('HMAC', '');
    if (key == null ||
        key.isEmpty ||
        d < 4 ||
        d > 10 ||
        p < 1 ||
        p > 86400 ||
        !const <String>['SHA1', 'SHA256', 'SHA512'].contains(a)) {
      return null;
    }
    return OtpSetup(
      secret: key,
      type: type,
      algorithm: a,
      digits: type == OtpType.steam ? 5 : d,
      period: p,
      counter: int.tryParse(counter ?? '') ?? 0,
      issuer: issuer,
      account: account,
    );
  }

  /// The setup in an item, also when an older KeePass app saved it.
  static OtpSetup? of(VaultRecord record) {
    final own = record.valueOf(fieldKey);
    if (own.isNotEmpty) {
      return parse(own);
    }
    String? custom(String label) {
      for (final field in record.fields) {
        if (field.isCustom && field.label == label && field.value.isNotEmpty) {
          return field.value;
        }
      }
      return null;
    }

    final seed = custom('TOTP Seed');
    if (seed != null) {
      final settings = (custom('TOTP Settings') ?? '30;6').split(';');
      final steam = settings.length > 1 && settings[1] == 'S';
      return _checked(
        secret: seed,
        period: settings.first,
        digits: steam || settings.length < 2 ? null : settings[1],
        type: steam ? OtpType.steam : OtpType.totp,
      );
    }
    final timed = custom('TimeOtp-Secret-Base32');
    if (timed != null) {
      return _checked(
        secret: timed,
        digits: custom('TimeOtp-Length'),
        period: custom('TimeOtp-Period'),
        algorithm: custom('TimeOtp-Algorithm'),
      );
    }
    return null;
  }

  /// The field that keeps [setup] in an item.
  static VaultField toField(String value) => VaultField(
        key: fieldKey,
        label: 'One-time code',
        value: value,
        kind: FieldKind.otp,
        sensitive: true,
      );

  /// The code for [time], or for the next counter.
  String codeAt(DateTime time) {
    final step = type == OtpType.hotp
        ? counter
        : time.millisecondsSinceEpoch ~/ 1000 ~/ period;
    final message = ByteData(8)
      ..setUint32(0, step ~/ 0x100000000)
      ..setUint32(4, step % 0x100000000);
    final hash = switch (algorithm) {
      'SHA256' => sha256,
      'SHA512' => sha512,
      _ => sha1,
    };
    final mac = Hmac(hash, secret).convert(message.buffer.asUint8List()).bytes;
    final at = mac.last & 0xf;
    var number = (mac[at] & 0x7f) << 24 |
        mac[at + 1] << 16 |
        mac[at + 2] << 8 |
        mac[at + 3];
    if (type == OtpType.steam) {
      final code = StringBuffer();
      for (var i = 0; i < 5; i++) {
        code.write(_steamLetters[number % _steamLetters.length]);
        number ~/= _steamLetters.length;
      }
      return '$code';
    }
    var limit = 1;
    for (var i = 0; i < digits; i++) {
      limit *= 10;
    }
    return '${number % limit}'.padLeft(digits, '0');
  }

  int secondsLeft(DateTime time) =>
      period - time.millisecondsSinceEpoch ~/ 1000 % period;

  OtpSetup next() => OtpSetup(
        secret: secret,
        type: type,
        algorithm: algorithm,
        digits: digits,
        period: period,
        counter: counter + 1,
        issuer: issuer,
        account: account,
      );

  /// The address that authenticator apps and KeePassXC understand.
  String toUri({String issuer = '', String account = ''}) {
    final by = this.issuer.isEmpty ? issuer : this.issuer;
    final who = this.account.isEmpty ? account : this.account;
    final label = <String>[if (by.isNotEmpty) by, who.isEmpty ? 'none' : who]
        .map(Uri.encodeComponent)
        .join(':');
    final query = <String, String>{
      'secret': encodeBase32(secret),
      if (by.isNotEmpty) 'issuer': by,
      'algorithm': algorithm,
      'digits': '$digits',
      if (type == OtpType.hotp) 'counter': '$counter' else 'period': '$period',
      if (type == OtpType.steam) 'encoder': 'steam',
    }.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&');
    return 'otpauth://${type == OtpType.hotp ? 'hotp' : 'totp'}/$label?$query';
  }

  /// Null when [text] isn't Base32. Spaces and dashes are fine.
  static Uint8List? decodeBase32(String text) {
    final clean =
        text.toUpperCase().replaceAll(RegExp(r'[\s-]'), '').replaceAll('=', '');
    final out = BytesBuilder();
    var bits = 0;
    var value = 0;
    for (var i = 0; i < clean.length; i++) {
      final digit = _base32.indexOf(clean[i]);
      if (digit < 0) {
        return null;
      }
      value = (value << 5 | digit) & 0xfff;
      bits += 5;
      if (bits >= 8) {
        bits -= 8;
        out.addByte(value >> bits & 0xff);
      }
    }
    return out.takeBytes();
  }

  static String encodeBase32(List<int> bytes) {
    final out = StringBuffer();
    var bits = 0;
    var value = 0;
    for (final byte in bytes) {
      value = (value << 8 | byte) & 0xfff;
      bits += 8;
      while (bits >= 5) {
        bits -= 5;
        out.write(_base32[value >> bits & 31]);
      }
    }
    if (bits > 0) {
      out.write(_base32[value << (5 - bits) & 31]);
    }
    return '$out';
  }
}
