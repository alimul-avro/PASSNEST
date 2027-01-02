import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/application/auto_type_service.dart';
import 'package:passnest/core/errors/app_exception.dart';
import 'package:passnest/core/platform/system_bridge.dart';
import 'package:passnest/core/services/breach_check.dart';
import 'package:passnest/core/utils/qr_codes.dart';
import 'package:passnest/domain/models/record_type.dart';
import 'package:passnest/domain/models/vault_record.dart';
import 'package:passnest/domain/otp/otp_setup.dart';
import 'package:passnest/domain/vault/vault_health.dart';
import 'package:passnest/features/vault/history_page.dart';
import 'package:passnest/features/vault/record_detail_pane.dart';
import 'package:passnest/kdbx/field_references.dart';

import '../helpers/test_support.dart';

void main() {
  const window = (handle: 1, title: 'Sign in to GitHub - Firefox');

  List<String> typed(String sequence, VaultRecord record,
          [List<VaultRecord> all = const <VaultRecord>[]]) =>
      AutoTypeSequence(sequence)
          .steps(record, all)
          .map((s) => s.text.isNotEmpty
              ? s.text
              : s.key == 0
                  ? 'wait ${s.pause}'
                  : 'key ${s.key}+${s.modifiers}')
          .toList();

  test('auto-type understands KeePass sequences', () {
    final record = sampleLogin(username: 'me', password: 'a+b{c}%');
    expect(typed(AutoTypeSequence.standard, record),
        <String>['me', 'key 9+0', 'a+b{c}%', 'key 13+0']);
    expect(typed('^a{DEL}{TAB 2}{DELAY 300}x{}}{+}{S:URL}', record), <String>[
      'key 65+2',
      'key 46+0',
      'key 9+0',
      'key 9+0',
      'wait 300',
      'x',
      '}',
      '+',
      'https://github.com',
    ]);
    // A line end in a value must not press Enter in the middle of a text.
    expect(typed('{NOTES}', sampleLogin(notes: 'a\nb')),
        <String>['a', 'key 13+0', 'b']);
    final waits = const AutoTypeSequence('{DELAY=50}{USERNAME}{TAB}')
        .steps(record, const <VaultRecord>[]);
    expect(waits.map((s) => s.pause), <int>[50, 50]);
  });

  test('auto-type finds items, and follows the settings of KeePassXC', () {
    final record = sampleLogin();
    expect(AutoTypeSequence.fits(record, window.title), isTrue);
    expect(AutoTypeSequence.fits(record, 'Notepad'), isFalse);
    expect(
        AutoTypeSequence.fits(sampleLogin(title: 'x'), 'github.com'), isTrue);
    VaultRecord withSettings(String xml) =>
        record.copyWith(extra: '<Extra><AutoType>$xml</AutoType></Extra>');
    expect(
        AutoTypeSequence.fits(
            withSettings('<Enabled>False</Enabled>'), window.title),
        isFalse);
    final own = withSettings('<Enabled>True</Enabled>'
        '<DefaultSequence>{PASSWORD}</DefaultSequence>'
        '<Association><Window>*Note*</Window>'
        '<KeystrokeSequence>{USERNAME}</KeystrokeSequence></Association>');
    expect(AutoTypeSequence.fits(own, 'My Notepad'), isTrue);
    expect(AutoTypeSequence.of(own, (handle: 1, title: 'My Notepad')).text,
        '{USERNAME}');
    expect(AutoTypeSequence.of(own, window).text, '{PASSWORD}');
  });

  test('references point to other items, and loops end', () {
    final target = sampleLogin(title: 'Main', password: 'secret');
    final id = target.id.toUpperCase();
    final user = sampleLogin(title: 'Other', password: '{REF:P@I:$id}');
    final all = <VaultRecord>[target, user];
    expect(FieldReferences.resolve('{REF:P@I:$id}', all), 'secret');
    expect(FieldReferences.resolve('{REF:P@T:Other}!', all), 'secret!');
    expect(
        FieldReferences.resolve('{REF:P@T:Nothing}', all), '{REF:P@T:Nothing}');
    final loop = sampleLogin(title: 'Loop', password: '{REF:P@T:Loop}');
    expect(FieldReferences.resolve('{REF:P@T:Loop}', <VaultRecord>[loop]),
        '{REF:P@T:Loop}');
  });

  test('password health finds what to change', () {
    final now = DateTime.utc(2026, 1, 10);
    final good = sampleLogin(title: 'Good', password: 'xK9#mQ2vL!7pRz4T');
    final again = sampleLogin(title: 'Again', password: 'hV3@nW8sJ!6yBc1D');
    final twin = sampleLogin(title: 'Twin', password: 'hV3@nW8sJ!6yBc1D');
    final weak = sampleLogin(title: 'Weak', password: '123456')
        .copyWith(expiresAt: DateTime.utc(2026, 1, 1));
    final health = VaultHealth.of(<VaultRecord>[good, again, twin, weak],
        leaked: <String>{weak.id}, now: now);
    expect(health.problems.keys.first.title, 'Weak');
    expect(health.problems[weak], <HealthProblem>{
      HealthProblem.leaked,
      HealthProblem.weak,
      HealthProblem.expired,
    });
    expect(health.count(HealthProblem.reused), 2);
    expect(health.problems.containsKey(good), isFalse);
    expect(
        VaultHealth.of(<VaultRecord>[good], now: DateTime.utc(2029))
            .count(HealthProblem.old),
        1);
  });

  test('the breach check sends five characters, and only when allowed',
      () async {
    final asked = <String>[];
    final hash = '${sha1.convert(utf8.encode('password'))}'.toUpperCase();
    final check = BreachCheck(fetch: (prefix) async {
      asked.add(prefix);
      return '0000000000000000000000000000000000A:5\r\n'
          '${hash.substring(5)}:${prefix == hash.substring(0, 5) ? 99 : 0}';
    });
    final passwords = <String, String>{'a': 'password', 'b': 'rare one'};
    await expectLater(check.check(passwords, online: false),
        throwsA(isA<ValidationException>()));
    expect(asked, isEmpty);
    expect(await check.check(passwords, online: true), <String>{'a'});
    expect(asked, everyElement(hasLength(5)));
  });

  testWidgets(
      'QR codes that the app makes can be read from a screen and a file',
      (tester) async {
    await tester.runAsync(() async {
      const text =
          'otpauth://totp/Big%20Corp:me?secret=JBSWY3DPEHPK3PXP&issuer=Big%20Corp';
      final rows = QrCodes.make(text);
      const unit = 5;
      const border = 30;
      final size = rows.length * unit + border * 2;
      final pixels = Uint8List(size * size * 4)
        ..fillRange(0, size * size * 4, 255);
      for (var y = 0; y < rows.length * unit; y++) {
        for (var x = 0; x < rows.length * unit; x++) {
          if (rows[y ~/ unit][x ~/ unit]) {
            final at = ((y + border) * size + x + border) * 4;
            pixels.fillRange(at, at + 3, 0);
          }
        }
      }
      final ScreenPicture picture = (width: size, height: size, pixels: pixels);
      expect(OtpSetup.parse((await QrCodes.readScreen(picture))!), isNotNull);

      final buffer = await ui.ImmutableBuffer.fromUint8List(pixels);
      final codec = await ui.ImageDescriptor.raw(buffer,
              width: size, height: size, pixelFormat: ui.PixelFormat.rgba8888)
          .instantiateCodec();
      final image = (await codec.getNextFrame()).image;
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      expect(await QrCodes.readImage(png!.buffer.asUint8List()), text);
      expect(await QrCodes.readImage(Uint8List(20)), isNull);
    });
  });

  test('Wi-Fi codes escape special characters', () {
    final record = VaultRecord.create(type: RecordType.wifi)
        .withFieldValue('ssid', 'My;Net')
        .withFieldValue('password', r'a\b:c');
    expect(
        RecordDetailPane.wifiCode(record), r'WIFI:T:WPA;S:My\;Net;P:a\\b\:c;;');
  });

  test('the history shows what was different', () {
    final before = sampleLogin(password: 'old');
    final after = before.withFieldValue('password', 'new');
    final changes = HistoryPage.differences(before, after);
    expect(changes.single.value, 'old');
    expect(changes.single.secret, isTrue);
  });
}
