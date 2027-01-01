import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/domain/models/record_type.dart';
import 'package:passnest/domain/models/vault_field.dart';
import 'package:passnest/domain/models/vault_record.dart';
import 'package:passnest/domain/otp/otp_setup.dart';

void main() {
  DateTime at(int seconds) =>
      DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);

  test('codes match the examples of RFC 6238', () {
    String secret(int length) => OtpSetup.encodeBase32(
        utf8.encode(('1234567890' * 7).substring(0, length)));
    final sha1 = OtpSetup.parse(
        'otpauth://totp/x?secret=${secret(20)}&digits=8&algorithm=SHA1')!;
    final sha256 = OtpSetup.parse(
        'otpauth://totp/x?secret=${secret(32)}&digits=8&algorithm=SHA256')!;
    final sha512 = OtpSetup.parse(
        'otpauth://totp/x?secret=${secret(64)}&digits=8&algorithm=SHA512')!;
    expect(sha1.codeAt(at(59)), '94287082');
    expect(sha256.codeAt(at(59)), '46119246');
    expect(sha512.codeAt(at(59)), '90693936');
    expect(sha1.codeAt(at(1111111109)), '07081804');
    expect(sha1.codeAt(at(20000000000)), '65353130');
    expect(sha1.secondsLeft(at(59)), 1);
  });

  test('counter codes match the examples of RFC 4226', () {
    var setup = OtpSetup(
        secret: utf8.encode('12345678901234567890'), type: OtpType.hotp);
    final codes = <String>[];
    for (var i = 0; i < 4; i++) {
      codes.add(setup.codeAt(at(0)));
      setup = setup.next();
    }
    expect(codes, <String>['755224', '287082', '359152', '969429']);
  });

  test('addresses survive a round trip, and bad ones are refused', () {
    final setup = OtpSetup.parse('otpauth://totp/Big%20Corp:me%40example.com?'
        'secret=JBSWY3DPEHPK3PXP&issuer=Big%20Corp&period=60&digits=7')!;
    expect(setup.issuer, 'Big Corp');
    expect(setup.account, 'me@example.com');
    final again = OtpSetup.parse(setup.toUri())!;
    expect(again.toUri(), setup.toUri());
    expect(again.period, 60);
    expect(again.digits, 7);

    final steam = OtpSetup.parse(
        'otpauth://totp/Steam:me?secret=JBSWY3DPEHPK3PXP&encoder=steam')!;
    expect(steam.type, OtpType.steam);
    expect(steam.codeAt(at(0)), matches(r'^[2-9B-Y]{5}$'));
    expect(OtpSetup.parse(steam.toUri())!.type, OtpType.steam);

    expect(OtpSetup.parse('jbsw y3dp ehpk 3pxp')!.secret,
        utf8.encode('Hello!') + <int>[0xde, 0xad, 0xbe, 0xef]);
    for (final bad in <String>[
      '',
      'not base32!',
      'otpauth://totp/x?secret=',
      'otpauth://totp/x?secret=JBSWY3DPEHPK3PXP&digits=99',
      'otpauth://totp/x?secret=JBSWY3DPEHPK3PXP&algorithm=MD5',
    ]) {
      expect(OtpSetup.parse(bad), isNull, reason: bad);
    }
  });

  test('setups of older KeePass plugins are found', () {
    VaultRecord withFields(Map<String, String> values) {
      final record = VaultRecord.create(type: RecordType.login);
      return record.copyWith(fields: <VaultField>[
        ...record.fields,
        for (final e in values.entries)
          VaultField(
            key: 'custom:${e.key}',
            label: e.key,
            value: e.value,
            kind: FieldKind.text,
            isCustom: true,
          ),
      ]);
    }

    final old = OtpSetup.of(withFields(<String, String>{
      'TOTP Seed': 'JBSWY3DPEHPK3PXP',
      'TOTP Settings': '60;8',
    }))!;
    expect(old.period, 60);
    expect(old.digits, 8);
    final steam = OtpSetup.of(withFields(<String, String>{
      'TOTP Seed': 'JBSWY3DPEHPK3PXP',
      'TOTP Settings': '30;S',
    }))!;
    expect(steam.type, OtpType.steam);
    final keepass = OtpSetup.of(withFields(<String, String>{
      'TimeOtp-Secret-Base32': 'JBSWY3DPEHPK3PXP',
      'TimeOtp-Algorithm': 'HMAC-SHA-256',
    }))!;
    expect(keepass.algorithm, 'SHA256');
    expect(OtpSetup.of(withFields(<String, String>{})), isNull);
  });
}
